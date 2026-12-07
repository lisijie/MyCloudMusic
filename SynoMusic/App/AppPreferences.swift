import SwiftUI
import SynoMusicCore

enum Appearance: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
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

struct AppPreferences: Codable, Equatable {
    var config: ServerConfiguration?
    var demoEnabled = false
    var demoSeeded = false
    var appearance: Appearance = .system
    var rememberPassword = true
    var hasCompletedOnboarding = false
    var searchHistory: [String] = []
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

    func set(_ service: (any MusicService)?) {
        self.service = service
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
