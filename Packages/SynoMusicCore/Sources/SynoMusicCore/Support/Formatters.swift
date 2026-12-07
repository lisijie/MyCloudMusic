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

    public static func totalDuration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0 分钟" }
        let minutes = Int(seconds / 60)
        if minutes >= 60 {
            return "\(minutes / 60) 小时 \(minutes % 60) 分钟"
        }
        return "\(max(minutes, 1)) 分钟"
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

    public static func relativeDay(_ date: Date, now: Date = Date()) -> String {
        if calendar.isDateInToday(date) { return "今天" }
        if calendar.isDateInYesterday(date) { return "昨天" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return formatter.string(from: date)
    }

    public static func greeting(now: Date = Date()) -> String {
        let hour = calendar.component(.hour, from: now)
        switch hour {
        case 5..<9: return "早上好"
        case 9..<12: return "上午好"
        case 12..<14: return "中午好"
        case 14..<18: return "下午好"
        case 18..<23: return "晚上好"
        default: return "夜深了"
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
