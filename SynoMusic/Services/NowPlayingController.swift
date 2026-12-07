import Foundation
import SynoMusicCore
import MediaPlayer
import UIKit

/// Bridges PlayerEngine to the lock screen / Control Center / AirPods remote
/// buttons. Kept out of the core package because MediaPlayer is an app concern.
@MainActor
final class NowPlayingController {
    private unowned let player: PlayerEngine
    private let artworkProvider: (Song) async -> UIImage?
    private var artworkCache: [String: MPMediaItemArtwork] = [:]
    private var isConfigured = false
    private var artworkTask: Task<Void, Never>?
    private var artworkTaskSongID: String?

    init(player: PlayerEngine, artworkProvider: @escaping (Song) async -> UIImage?) {
        self.player = player
        self.artworkProvider = artworkProvider
    }

    func activate() {
        guard !isConfigured else { return }
        isConfigured = true
        configureCommands()
    }

    func refresh() {
        guard let song = player.currentSong else {
            clear()
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.unknownSafeArtist,
            MPMediaItemPropertyAlbumTitle: song.unknownSafeAlbum,
            MPMediaItemPropertyPlaybackDuration: max(player.duration, song.duration),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: player.isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyIsLiveStream: false,
            MPNowPlayingInfoPropertyExternalContentIdentifier: song.id
        ]
        if let index = player.queue.currentPosition {
            info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = index - 1
            info[MPNowPlayingInfoPropertyPlaybackQueueCount] = player.queue.count
        }
        if let artwork = artworkCache[song.id] {
            info[MPMediaItemPropertyArtwork] = artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = player.isPlaying ? .playing : .paused

        if artworkCache[song.id] == nil, artworkTaskSongID != song.id {
            loadArtwork(for: song)
        }
    }

    func clear() {
        artworkTask?.cancel()
        artworkTask = nil
        artworkTaskSongID = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    private func loadArtwork(for song: Song) {
        artworkTask?.cancel()
        artworkTaskSongID = song.id
        artworkTask = Task { [weak self] in
            guard let self else { return }
            let image = await self.artworkProvider(song)
            guard !Task.isCancelled, let image else { return }
            let bounds = image.size
            let artwork = MPMediaItemArtwork(boundsSize: bounds) { _ in image }
            self.artworkCache[song.id] = artwork
            if self.artworkCache.count > 40 {
                self.artworkCache.removeValue(forKey: self.artworkCache.keys.first ?? "")
            }
            if self.player.currentSong?.id == song.id {
                self.refresh()
            }
        }
    }

    private func configureCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.player.resume()
                self?.refresh()
            }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.player.pause()
                self?.refresh()
            }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.player.togglePlayPause()
                self?.refresh()
            }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.player.next()
                self?.refresh()
            }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.player.previous()
                self?.refresh()
            }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let position = event.positionTime
            Task { @MainActor in
                self?.player.seek(to: position)
                self?.refresh()
            }
            return .success
        }

        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [15]
        center.skipForwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15
            Task { @MainActor in
                guard let self else { return }
                self.player.seek(to: self.player.currentTime + interval)
                self.refresh()
            }
            return .success
        }

        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15
            Task { @MainActor in
                guard let self else { return }
                self.player.seek(to: self.player.currentTime - interval)
                self.refresh()
            }
            return .success
        }
    }
}
