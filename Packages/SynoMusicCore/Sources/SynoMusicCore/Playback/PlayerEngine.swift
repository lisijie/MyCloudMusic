import Foundation
import Observation
#if canImport(AVFoundation)
import AVFoundation
#endif
#if os(iOS)
import AVFAudio
#endif

/// Owns the AVPlayer, the queue and all transport state. UI observes it
/// directly through Observation.
@MainActor
@Observable
public final class PlayerEngine {
    public enum Status: Equatable, Sendable {
        case idle
        case loading
        case playing
        case paused
        case failed(String)

        public var isPlaying: Bool { self == .playing }
        public var isLoading: Bool { self == .loading }
        public var errorMessage: String? {
            if case .failed(let message) = self { return message }
            return nil
        }
    }

    public private(set) var status: Status = .idle
    public private(set) var queue = PlaybackQueue()
    public private(set) var currentTime: TimeInterval = 0
    public private(set) var duration: TimeInterval = 0
    public private(set) var isBuffering = false
    public private(set) var showsBufferingIndicator = false
    public private(set) var currentSourceURL: URL?
    public var isScrubbing = false
    public var volume: Double = 1.0 {
        didSet { player.volume = Float(volume) }
    }

    public var onTrackChanged: ((Song) -> Void)?
    public var onPlaybackRecorded: ((PlayEvent) -> Void)?
    /// Called after a playable source is resolved. Local cache sources are
    /// included so callers can distinguish them by `source.url.isFileURL`.
    public var onSourceResolved: ((Song, StreamSource) -> Void)?
    public var onPrefetchRequested: ((Song?) -> Void)?
    private var prefetchID: String?
    public var onSnapshotChanged: ((PlaybackSnapshot?) -> Void)?

    public var currentSong: Song? { queue.current }
    public var isPlaying: Bool { status == .playing }
    public var hasNext: Bool { queue.repeatMode != .off || (queue.cursor ?? 0) + 1 < queue.order.count }
    public var hasPrevious: Bool { queue.repeatMode != .off || (queue.cursor ?? 0) > 0 }

    private let player = AVPlayer()
    private let resolveSource: @Sendable (Song) async throws -> StreamSource
    private let recoverLocalSource: (@Sendable (Song, StreamSource) async throws -> StreamSource)?
    private var activeSource: StreamSource?
    private var retriedLocalSource = false
    private var loadTask: Task<Void, Never>?
    private var bufferingIndicatorTask: Task<Void, Never>?
    private var pendingRestorePosition: TimeInterval?
    private var pendingSeekID: UUID?
    private var lastSnapshotSecond = -1
    private var timeObserver: Any?
    private var itemStatusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    @ObservationIgnored private var listening: ListeningClock?
    private var origin = PlayOrigin(.queue)

    public init(
        resolveSource: @escaping @Sendable (Song) async throws -> StreamSource,
        recoverLocalSource: (@Sendable (Song, StreamSource) async throws -> StreamSource)? = nil
    ) {
        self.resolveSource = resolveSource
        self.recoverLocalSource = recoverLocalSource
        player.volume = Float(volume)
        player.automaticallyWaitsToMinimizeStalling = true
        // The engine lives for the lifetime of the app; the AVPlayer owns the
        // periodic time observer and releases it together with the player.
        installTimeObserver()
        installAudioSessionObservers()
    }

    // MARK: - Public transport

    /// Replaces the queue and starts playing at `index`.
    public func play(songs: [Song], startingAt index: Int, shuffle: Bool? = nil, origin: PlayOrigin = .init(.library)) {
        guard songs.indices.contains(index) else { return }
        self.origin = origin
        queue.setQueue(songs, startingAt: index, shuffle: shuffle)
        loadCurrent(autoPlay: true)
        publishSnapshot()
    }

    public func play(song: Song, context: [Song] = []) {
        if let index = context.firstIndex(where: { $0.id == song.id }) {
            play(songs: context, startingAt: index)
        } else {
            play(songs: [song], startingAt: 0)
        }
    }

    /// Replaces the queue with a shuffled order and starts at a random track,
    /// so a "shuffle all" action never introduces the first song by default.
    public func playShuffled(_ songs: [Song], origin: PlayOrigin = .init(.library)) {
        guard let startIndex = songs.indices.randomElement() else { return }
        self.origin = origin
        queue.setQueue(songs, startingAt: startIndex, shuffle: true)
        loadCurrent(autoPlay: true)
    }

    public func togglePlayPause() {
        switch status {
        case .playing:
            pause()
        case .paused, .idle:
            if player.currentItem == nil, let song = currentSong {
                load(song, autoPlay: true)
            } else {
                resume()
            }
        case .failed, .loading:
            if let song = currentSong {
                load(song, autoPlay: true)
            }
        }
    }

    public func retryCurrent() {
        guard let song = currentSong else { return }
        load(song, autoPlay: true)
    }

    public func resume() {
        guard player.currentItem != nil else {
            if let song = currentSong { load(song, autoPlay: true) }
            return
        }
        if duration > 0, currentTime >= duration - 0.5 {
            seek(to: 0)
        }
        activateAudioSession()
        player.play()
        status = .playing
    }

    public func pause() {
        listening?.pause(at: ProcessInfo.processInfo.systemUptime)
        checkpointPlayback()
        player.pause()
        if status == .playing { status = .paused }
        publishSnapshot()
    }

    public func next() {
        finishPlayback(skipped: true)
        if queue.advance(userInitiated: true) != nil {
            loadCurrent(autoPlay: status.isPlaying || status == .loading)
        } else {
            pause()
            seek(to: 0)
        }
        publishSnapshot()
    }

    public func previous() {
        if currentTime > 3.0 {
            seek(to: 0)
            return
        }
        skipToPrevious()
    }

    /// Always moves to the previous queue item, regardless of playback time.
    public func skipToPrevious() {
        if queue.previous() != nil {
            loadCurrent(autoPlay: status.isPlaying || status == .loading)
        } else {
            seek(to: 0)
        }
    }

    public func seek(to time: TimeInterval) {
        let clamped = max(0, min(time, duration > 0 ? duration : time))
        if pendingRestorePosition != nil { pendingRestorePosition = clamped }
        currentTime = clamped
        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        let seekID = UUID()
        pendingSeekID = seekID
        player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.pendingSeekID == seekID else { return }
                self.pendingSeekID = nil
            }
        }
        publishSnapshot()
    }

    public func setShuffle(_ enabled: Bool) {
        guard queue.shuffleEnabled != enabled else { return }
        queue.toggleShuffle()
        publishSnapshot()
    }

    public func toggleShuffle() {
        queue.toggleShuffle()
        publishSnapshot()
    }

    public func setRepeatMode(_ mode: RepeatMode) {
        while queue.repeatMode != mode {
            queue.cycleRepeatMode()
        }
        publishSnapshot()
    }

    public func cycleRepeatMode() {
        queue.cycleRepeatMode()
        publishSnapshot()
    }

    public func jump(to songID: String) {
        guard queue.jump(toSongID: songID) else { return }
        loadCurrent(autoPlay: status.isPlaying || status == .loading)
        publishSnapshot()
    }

    public func removeFromQueue(songID: String) {
        let wasCurrent = queue.currentSongID == songID
        let wasPlaying = status.isPlaying
        queue.removeSong(id: songID)
        guard wasCurrent else { return }
        if queue.current == nil {
            stopAndClear()
        } else {
            loadCurrent(autoPlay: wasPlaying)
        }
        publishSnapshot()
    }

    public func addToQueue(_ songs: [Song], playNext: Bool = false) {
        if playNext, let song = songs.first {
            if queue.currentSongID != song.id {
                queue.insertNext(song)
            }
        } else {
            queue.append(playNext ? Array(songs.dropFirst()) : songs)
        }
        publishSnapshot()
    }

    public func moveQueueItem(songID: String, before beforeSongID: String?) {
        guard queue.move(songID: songID, before: beforeSongID) else { return }
        publishSnapshot()
    }

    public func snapshot() -> PlaybackSnapshot {
        var result = PlaybackSnapshot(queue: queue, position: currentTime)
        result.origin = origin
        return result
    }

    /// Restores transport state without starting audio unexpectedly.
    public func restore(_ snapshot: PlaybackSnapshot) {
        guard snapshot.queue.current != nil else { return }
        finishPlayback()
        origin = snapshot.origin ?? PlayOrigin(.queue)
        queue = snapshot.queue
        loadTask?.cancel()
        detachItem()
        player.pause()
        currentTime = snapshot.position
        pendingRestorePosition = snapshot.position
        duration = queue.current?.duration ?? 0
        status = .paused
        setBuffering(false)
    }

    public func stopAndClear(discardSnapshot: Bool = true) {
        finishPlayback()
        loadTask?.cancel()
        pendingRestorePosition = nil
        updatePrefetch(nil)
        player.pause()
        player.replaceCurrentItem(with: nil)
        status = .idle
        currentTime = 0
        duration = 0
        currentSourceURL = nil
        setBuffering(false)
        queue.clear()
        itemStatusObservation = nil
        timeControlObservation = nil
        if discardSnapshot {
            onSnapshotChanged?(nil)
        }
    }

    // MARK: - Loading

    private func loadCurrent(autoPlay: Bool) {
        finishPlayback(skipped: true)
        guard let song = currentSong else {
            stopAndClear()
            return
        }
        pendingRestorePosition = nil
        load(song, autoPlay: autoPlay)
    }

    private func load(_ song: Song, autoPlay: Bool) {
        finishPlayback()
        loadTask?.cancel()
        detachItem()
        updatePrefetch(nil)
        activeSource = nil
        retriedLocalSource = false
        status = .loading
        currentTime = pendingRestorePosition ?? 0
        duration = song.duration
        setBuffering(true)
        currentSourceURL = nil
        onTrackChanged?(song)
        publishSnapshot()

        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let source = try await self.resolveWithRetry(song)
                try Task.checkCancellation()
                let asset = Self.makeAsset(for: source)
                self.onSourceResolved?(song, source)
                self.install(source: source, song: song, asset: asset)
                if autoPlay {
                    self.resume()
                } else {
                    self.status = .paused
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.setBuffering(false)
                self.status = .failed(error.localizedDescription)
            }
        }
    }

    private func resolveWithRetry(_ song: Song) async throws -> StreamSource {
        var retry = 0
        while true {
            do {
                return try await resolveSource(song)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                guard retry < 2, Self.isTransient(error) else { throw error }
                retry += 1
                try await Task.sleep(nanoseconds: UInt64(retry) * 300_000_000)
            }
        }
    }

    private static func isTransient(_ error: Error) -> Bool {
        if let error = error as? URLError {
            switch error.code {
            case .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost,
                 .dnsLookupFailed, .notConnectedToInternet, .resourceUnavailable:
                return true
            default:
                return false
            }
        }
        if let error = error as? SynologyError {
            switch error {
            case .transport:
                return true
            case .http(let status):
                return status == 408 || status == 429 || status >= 500
            default:
                return false
            }
        }
        return false
    }

    private static func makeAsset(for source: StreamSource) -> AVURLAsset {
        let asset: AVURLAsset
        if source.headers.isEmpty {
            asset = AVURLAsset(url: source.url)
        } else {
            asset = AVURLAsset(url: source.url, options: ["AVURLAssetHTTPHeaderFieldsKey": source.headers])
        }
        return asset
    }

    private func install(source: StreamSource, song: Song, asset: AVURLAsset) {
        activeSource = source
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .spectral
        player.replaceCurrentItem(with: item)
        currentSourceURL = source.url
        observe(item: item)
        observePlayerTimeControl()
        duration = song.duration
    }

    private func retryLocalSource(
        song: Song,
        source: StreamSource,
        recover: @escaping @Sendable (Song, StreamSource) async throws -> StreamSource
    ) {
        retriedLocalSource = true
        let autoPlay = status == .playing || status == .loading
        status = .loading
        setBuffering(true)
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let replacement = try await recover(song, source)
                try Task.checkCancellation()
                let asset = Self.makeAsset(for: replacement)
                self.onSourceResolved?(song, replacement)
                self.install(source: replacement, song: song, asset: asset)
                if autoPlay { self.resume() } else { self.status = .paused }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.setBuffering(false)
                self.status = .failed(error.localizedDescription)
            }
        }
    }

    private func observe(item: AVPlayerItem) {
        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                guard let self, self.player.currentItem === item else { return }
                switch item.status {
                case .readyToPlay:
                    self.setBuffering(false)
                    if item.duration.isNumeric, item.duration.seconds.isFinite, item.duration.seconds > 0 {
                        self.duration = item.duration.seconds
                    }
                    if let position = self.pendingRestorePosition {
                        self.pendingRestorePosition = nil
                        self.seek(to: position)
                    }
                    self.schedulePrefetch()
                case .failed:
                    if let source = self.activeSource, source.url.isFileURL,
                       source.cacheNamespace != nil, !self.retriedLocalSource,
                       let recover = self.recoverLocalSource, let song = self.currentSong {
                        self.retryLocalSource(song: song, source: source, recover: recover)
                    } else {
                        self.setBuffering(false)
                        self.status = .failed(item.error?.localizedDescription ?? String(localized: "Unable to play this song", bundle: .module, locale: AppLocalization.locale(for: .module)))
                    }
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }

        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self, weak item] _ in
            Task { @MainActor [weak self] in
                guard let self, let item, self.player.currentItem === item else { return }
                self.trackDidFinish()
            }
        }
    }

    private func installTimeObserver() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isScrubbing else { return }
                // A queued tick can predate a seek. Read the live position after it settles.
                let seconds = self.player.currentTime().seconds
                if seconds.isFinite, self.pendingSeekID == nil,
                   self.pendingRestorePosition == nil, self.player.currentItem != nil {
                    self.currentTime = max(0, seconds)
                }
                if self.duration <= 0, let item = self.player.currentItem,
                   item.duration.isNumeric, item.duration.seconds.isFinite {
                    self.duration = max(0, item.duration.seconds)
                }
                let control = self.player.timeControlStatus
                if control == .waitingToPlayAtSpecifiedRate {
                    self.setBuffering(true)
                } else if control == .playing {
                    self.setBuffering(false)
                }
                let snapshotSecond = Int(self.currentTime) / 10
                if snapshotSecond != self.lastSnapshotSecond {
                    self.lastSnapshotSecond = snapshotSecond
                    self.publishSnapshot()
                }
            }
        }
    }

    private func observePlayerTimeControl() {
        guard let item = player.currentItem else { return }
        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self, weak item] player, _ in
            Task { @MainActor [weak self] in
                guard let self, let item, player.currentItem === item else { return }
                if player.timeControlStatus != .playing {
                    self.listening?.pause(at: ProcessInfo.processInfo.systemUptime)
                }
                switch player.timeControlStatus {
                case .playing:
                    self.status = .playing
                    self.setBuffering(false)
                    self.recordPlaybackIfNeeded()
                case .paused:
                    if self.status.errorMessage == nil {
                        self.status = self.player.currentItem == nil ? .idle : .paused
                    }
                case .waitingToPlayAtSpecifiedRate:
                    self.setBuffering(true)
                @unknown default:
                    break
                }
            }
        }
    }

    private func setBuffering(_ buffering: Bool) {
        isBuffering = buffering
        bufferingIndicatorTask?.cancel()
        if buffering {
            bufferingIndicatorTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                self?.showsBufferingIndicator = true
            }
        } else {
            showsBufferingIndicator = false
            bufferingIndicatorTask = nil
        }
    }

    private func updatePrefetch(_ song: Song?) {
        guard prefetchID != song?.id else { return }
        prefetchID = song?.id
        onPrefetchRequested?(song)
    }

    private func schedulePrefetch() {
        guard player.currentItem?.status == .readyToPlay else { return }
        var copy = queue
        let next = copy.advance()
        updatePrefetch(next?.id == currentSong?.id ? nil : next)
    }

    private func publishSnapshot() {
        guard currentSong != nil else { return }
        schedulePrefetch()
        onSnapshotChanged?(snapshot())
    }

    private func detachItem() {
        itemStatusObservation = nil
        timeControlObservation = nil
        if let token = endObserver {
            NotificationCenter.default.removeObserver(token)
            endObserver = nil
        }
        player.replaceCurrentItem(with: nil)
    }

    private func trackDidFinish() {
        finishPlayback()
        if queue.repeatMode == .one {
            seek(to: 0)
            resume()
            return
        }
        currentTime = duration
        if queue.advance(userInitiated: false) != nil {
            loadCurrent(autoPlay: true)
        } else {
            status = .paused
            player.pause()
            currentTime = duration
        }
    }

    private func recordPlaybackIfNeeded() {
        guard let song = currentSong else { return }
        if listening == nil {
            let event = PlayEvent(song: song, origin: origin, startedAt: Date(),
                                  isRepeat: queue.repeatMode == .one, duration: duration)
            listening = ListeningClock(event: event)
            onPlaybackRecorded?(event)
        }
        listening?.resume(at: ProcessInfo.processInfo.systemUptime)
    }

    public var currentPlayEvent: PlayEvent? {
        listening?.snapshot(at: ProcessInfo.processInfo.systemUptime, duration: duration)
    }

    public func checkpointPlayback() {
        guard let event = currentPlayEvent else { return }
        onPlaybackRecorded?(event)
    }

    private func finishPlayback(skipped: Bool = false) {
        guard var event = listening?.snapshot(at: ProcessInfo.processInfo.systemUptime, duration: duration) else { return }
        listening = nil
        event.skipped = skipped
        event.finished = true
        onPlaybackRecorded?(event)
    }

    // MARK: - Audio session

    private func activateAudioSession() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            // Playback may still work; do not block the UI.
        }
        #endif
    }

    private func installAudioSessionObservers() {
        #if os(iOS)
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch type {
                case .began:
                    self.pause()
                case .ended:
                    let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
                    if options.contains(.shouldResume) {
                        self.resume()
                    }
                @unknown default:
                    break
                }
            }
        }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
            Task { @MainActor [weak self] in
                switch reason {
                case .oldDeviceUnavailable:
                    self?.pause()
                default:
                    break
                }
            }
        }
        #endif
    }
}
