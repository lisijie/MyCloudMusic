import Foundation

public enum TimeFormatting {
    /// `3:07` or `1:02:07`.
    public static func duration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    public static func totalDuration(
        _ seconds: TimeInterval,
        locale: Locale? = nil
    ) -> String {
        let locale = locale ?? AppLocalization.locale(for: .module)
        guard seconds.isFinite, seconds > 0 else {
            var style = Duration.UnitsFormatStyle(
                allowedUnits: [.minutes],
                width: .wide,
                maximumUnitCount: 1,
                zeroValueUnits: .show(length: 1),
                fractionalPart: .hide(rounded: .down)
            )
            style.locale = locale
            return Duration.seconds(0).formatted(style)
        }

        let minutes = max(1, Int(seconds / 60))
        var style = Duration.UnitsFormatStyle(
            allowedUnits: minutes >= 60 ? [.hours, .minutes] : [.minutes],
            width: .wide,
            maximumUnitCount: 2,
            zeroValueUnits: .hide,
            fractionalPart: .hide(rounded: .down)
        )
        style.locale = locale
        return Duration.seconds(minutes * 60).formatted(style)
    }
}

public enum ByteFormatting {
    public static func fileSize(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0 MB" }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    public static func fileSize(_ bytes: Int) -> String {
        fileSize(Int64(bytes))
    }
}

public enum DateFormatting {
    private static let calendar = Calendar(identifier: .gregorian)

    public static func relativeDay(
        _ date: Date,
        now: Date = Date(),
        locale: Locale? = nil
    ) -> String {
        let locale = locale ?? AppLocalization.locale(for: .module)
        if calendar.isDateInToday(date) {
            return String(localized: "Today", bundle: .module, locale: locale)
        }
        if calendar.isDateInYesterday(date) {
            return String(localized: "Yesterday", bundle: .module, locale: locale)
        }
        return date.formatted(Date.FormatStyle(locale: locale).month(.abbreviated).day())
    }

    public static func greeting(
        now: Date = Date(),
        locale: Locale? = nil
    ) -> String {
        let locale = locale ?? AppLocalization.locale(for: .module)
        let hour = calendar.component(.hour, from: now)
        switch hour {
        case 5..<12:
            return String(localized: "Good morning", bundle: .module, locale: locale)
        case 12..<18:
            return String(localized: "Good afternoon", bundle: .module, locale: locale)
        case 18..<23:
            return String(localized: "Good evening", bundle: .module, locale: locale)
        default:
            return String(localized: "It's late", bundle: .module, locale: locale)
        }
    }
}

public extension Array where Element == Song {
    var totalDuration: TimeInterval { reduce(0) { $0 + $1.duration } }

    func sortedByTitle() -> [Song] {
        sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    func shuffled(seed: UInt64) -> [Song] {
        var generator = SeededGenerator(seed: seed)
        return shuffled(using: &generator)
    }
}

/// Deterministic RNG so "每日推荐" stays stable for the whole day.
public struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

public enum DailyMix {
    /// A stable daily shuffle of the library, used by the "每日推荐" card.
    public static func songs(from songs: [Song], date: Date = Date(), limit: Int = 30) -> [Song] {
        guard !songs.isEmpty else { return [] }
        let day = Calendar(identifier: .gregorian).ordinality(of: .day, in: .era, for: date) ?? 0
        let year = Calendar(identifier: .gregorian).component(.year, from: date)
        let seed = UInt64(year * 1000 + day)
        return Array(songs.shuffled(seed: seed).prefix(limit))
    }
}
