import SwiftUI
import SynoMusicCore

enum Appearance: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return String(localized: "System")
        case .light: return String(localized: "Light")
        case .dark: return String(localized: "Dark")
        }
    }

    var icon: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum ArtistLayout: String, Codable, CaseIterable, Sendable {
    case grid
    case list
}

struct AppPreferences: Codable, Equatable {
    var config: ServerConfiguration?
    var demoEnabled = false
    var appearance: Appearance = .system
    var rememberPassword = true
    var hasCompletedOnboarding = false
    var searchHistory: [String] = []
    var onlineLyricsEnabled = true
    var audioCacheLimitBytes: Int64 = AudioCache.defaultLimitBytes
    var artistLayout: ArtistLayout = .grid

    init() {}

    private enum CodingKeys: String, CodingKey {
        case config
        case demoEnabled
        case appearance
        case rememberPassword
        case hasCompletedOnboarding
        case searchHistory
        case onlineLyricsEnabled
        case audioCacheLimitBytes
        case artistLayout
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        config = try container.decodeIfPresent(ServerConfiguration.self, forKey: .config)
        demoEnabled = try container.decodeIfPresent(Bool.self, forKey: .demoEnabled) ?? false
        appearance = try container.decodeIfPresent(Appearance.self, forKey: .appearance) ?? .system
        rememberPassword = try container.decodeIfPresent(Bool.self, forKey: .rememberPassword) ?? true
        hasCompletedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        searchHistory = try container.decodeIfPresent([String].self, forKey: .searchHistory) ?? []
        onlineLyricsEnabled = try container.decodeIfPresent(Bool.self, forKey: .onlineLyricsEnabled) ?? true
        audioCacheLimitBytes = try container.decodeIfPresent(Int64.self, forKey: .audioCacheLimitBytes)
            ?? AudioCache.defaultLimitBytes
        artistLayout = try container.decodeIfPresent(ArtistLayout.self, forKey: .artistLayout) ?? .grid
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(config, forKey: .config)
        try container.encode(demoEnabled, forKey: .demoEnabled)
        try container.encode(appearance, forKey: .appearance)
        try container.encode(rememberPassword, forKey: .rememberPassword)
        try container.encode(hasCompletedOnboarding, forKey: .hasCompletedOnboarding)
        try container.encode(searchHistory, forKey: .searchHistory)
        try container.encode(onlineLyricsEnabled, forKey: .onlineLyricsEnabled)
        try container.encode(audioCacheLimitBytes, forKey: .audioCacheLimitBytes)
        try container.encode(artistLayout, forKey: .artistLayout)
    }
}

@MainActor
final class PreferencesStore {
    static let key = "synomusic.preferences.v1"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> AppPreferences {
        guard let data = defaults.data(forKey: Self.key),
              let preferences = try? JSONDecoder().decode(AppPreferences.self, from: data) else {
            return AppPreferences()
        }
        return preferences
    }

    func save(_ preferences: AppPreferences) {
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        defaults.set(data, forKey: Self.key)
    }

    func clear() {
        defaults.removeObject(forKey: Self.key)
    }
}

actor ServiceRouter {
    private var service: (any MusicService)?
    private var namespace: String?
    private var connector: (@Sendable (String) async throws -> Void)?

    func setConnector(_ connector: @escaping @Sendable (String) async throws -> Void) {
        self.connector = connector
    }

    func connectedService(namespace: String) async throws -> any MusicService {
        if let service = current(namespace: namespace) { return service }
        guard let connector else { throw CancellationError() }
        try await connector(namespace)
        try Task.checkCancellation()
        guard let service = current(namespace: namespace) else { throw CancellationError() }
        return service
    }

    func set(_ service: (any MusicService)?, namespace: String? = nil) {
        self.service = service
        self.namespace = namespace
    }

    func current(namespace: String) -> (any MusicService)? {
        self.namespace == namespace ? service : nil
    }

    func current() -> (any MusicService)? {
        service
    }
}

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    var icon: String = "checkmark.circle.fill"
}
