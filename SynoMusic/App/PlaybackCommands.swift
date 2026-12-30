import AppIntents
import Foundation
import UIKit

enum PlaybackCommand: String, CaseIterable, Sendable {
    case dailyMix
    case favorites
    case roam
}

enum PlaybackCommandParameter: String, AppEnum, Sendable {
    case dailyMix
    case favorites
    case roam
    case playlist

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Playback command")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .dailyMix: "Daily recommendation",
        .favorites: "Liked songs",
        .roam: "Smart shuffle",
        .playlist: "Playlist"
    ]
}

struct PlaybackCommandIntent: AppIntent {
    static let title: LocalizedStringResource = "Play NanoMusic"
    static let description = IntentDescription("Starts playback from your private music library.")
    static let openAppWhenRun = true

    @Parameter(title: "Command")
    var command: PlaybackCommandParameter

    @Parameter(title: "Playlist name", default: "")
    var playlistName: String

    init() {}

    init(command: PlaybackCommandParameter, playlistName: String = "") {
        self.command = command
        self.playlistName = playlistName
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        var components = URLComponents()
        components.scheme = "nanomusic"
        components.host = "play"
        components.queryItems = [
            URLQueryItem(name: "command", value: command.rawValue),
            URLQueryItem(name: "playlist", value: playlistName)
        ]
        if let url = components.url {
            await UIApplication.shared.open(url)
        }
        return .result()
    }
}

struct MyCloudMusicShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        return [
            AppShortcut(intent: PlaybackCommandIntent(command: .dailyMix),
                        phrases: ["Play my daily recommendation in \(.applicationName)"],
                        shortTitle: "Daily recommendation", systemImageName: "calendar"),
            AppShortcut(intent: PlaybackCommandIntent(command: .favorites),
                        phrases: ["Play my liked songs in \(.applicationName)"],
                        shortTitle: "Liked songs", systemImageName: "heart.fill"),
            AppShortcut(intent: PlaybackCommandIntent(command: .roam),
                        phrases: ["Start smart shuffle in \(.applicationName)"],
                        shortTitle: "Smart shuffle", systemImageName: "shuffle")
        ]
    }
}
