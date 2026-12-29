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
    public static func songs(from songs: [Song], date: Date = Date(), limit: Int = 30,
                             history: HomeListening = .init(), favorites: Set<String> = []) -> [Song] {
        guard !songs.isEmpty, limit > 0 else { return [] }
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        let cutoff = calendar.date(byAdding: .day, value: -90, to: day) ?? day
        var rng = SeededGenerator(seed: UInt64(bitPattern: Int64(day.timeIntervalSince1970)))
        let pool = songs.shuffled(using: &rng)
        let size = min(limit, songs.count)
        var selected = Set<String>()
        var picks = [Song]()
        func take(_ candidates: [Song], _ quota: Int) {
            let target = min(size, picks.count + quota)
            for song in candidates {
                if picks.count == target { break }
                if selected.insert(song.id).inserted { picks.append(song) }
            }
        }
        // Reserve new releases first because many are also unplayed.
        let recent = pool.filter { $0.addedAt != nil }.sorted {
            ($0.addedAt ?? .distantPast) > ($1.addedAt ?? .distantPast)
        }.prefix(30)
        let familiar = pool.filter { (history.lastPlayedAt[$0.id] ?? .distantPast) >= cutoff }
        let forgotten = pool.filter {
            guard let last = history.lastPlayedAt[$0.id], last < cutoff else { return false }
            return history.playCounts[$0.id, default: 0] > 1 || favorites.contains($0.id)
        }
        let newCount = (size * 15 + 50) / 100
        let familiarCount = (size * 40 + 50) / 100
        let unheardCount = (size * 20 + 50) / 100
        take(recent.shuffled(using: &rng), newCount)
        func preference(_ song: Song) -> Double {
            history.score(for: song.id) + (favorites.contains(song.id) ? 1 : 0)
        }
        take(familiar.sorted { preference($0) > preference($1) }, familiarCount)
        take(forgotten.sorted { history.playCounts[$0.id, default: 0] > history.playCounts[$1.id, default: 0] },
             max(0, size - newCount - familiarCount - unheardCount))
        let newIDs = Set(recent.map(\.id))
        let unheard = pool.filter { history.lastPlayedAt[$0.id] == nil }
        take(unheard.filter { !newIDs.contains($0.id) } + unheard.filter { newIDs.contains($0.id) }, unheardCount)
        take(pool, size)
        return picks.shuffled(using: &rng)
    }

    public static func roam(from songs: [Song], recent: [Song]) -> [Song] {
        var seen = Set<String>()
        let pool = songs.filter { seen.insert($0.id).inserted }.shuffled()
        let deferred = Set(recent.prefix(min(30, pool.count / 2)).map(\.id))
        var result = pool.filter { !deferred.contains($0.id) } + pool.filter { deferred.contains($0.id) }
        var previous = recent.first?.artistKey
        // Bound lookahead so even an entire library by one artist stays linear.
        let boundary = pool.count - deferred.intersection(seen).count
        for i in result.indices {
            let end = min(i + 32, i < boundary ? boundary : result.count)
            if result[i].artistKey == previous,
               let next = ((i + 1)..<end).first(where: { result[$0].artistKey != previous }) {
                result.swapAt(i, next)
            }
            previous = result[i].artistKey
        }
        return result
    }
}
