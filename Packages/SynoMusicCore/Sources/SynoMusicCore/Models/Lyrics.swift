import Foundation

public struct LyricLine: Identifiable, Codable, Hashable, Sendable {
    public var id: Int
    public var time: TimeInterval
    public var text: String

    public init(id: Int, time: TimeInterval, text: String) {
        self.id = id
        self.time = time
        self.text = text
    }
}

public struct Lyrics: Codable, Hashable, Sendable {
    public var lines: [LyricLine]
    public var title: String?
    public var artist: String?
    /// Plain text used when the file has no timestamps.
    public var plainText: String?

    public init(lines: [LyricLine], title: String? = nil, artist: String? = nil, plainText: String? = nil) {
        self.lines = lines
        self.title = title
        self.artist = artist
        self.plainText = plainText
    }

    public var isSynced: Bool { lines.count > 1 }
    public var isEmpty: Bool { lines.isEmpty && (plainText ?? "").isEmpty }

    /// Index of the line that should be highlighted at the given playback time.
    public func index(at time: TimeInterval) -> Int? {
        guard isSynced else { return nil }
        var low = 0
        var high = lines.count - 1
        var result: Int?
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].time <= time + 0.05 {
                result = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return result
    }
}

public enum LRCParser {
    /// Parses standard LRC, including multiple timestamps per line and
    /// `[offset:+/-ms]` tags.
    public static func parse(_ raw: String) -> Lyrics {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var offset: TimeInterval = 0
        var title: String?
        var artist: String?
        var entries: [(TimeInterval, String)] = []
        var plainLines: [String] = []

        let timestampPattern = try? NSRegularExpression(pattern: "\\[(\\d{1,3}):(\\d{1,2})(?:[.:](\\d{1,3}))?\\]")
        let metadataPattern = try? NSRegularExpression(pattern: "^\\[([a-zA-Z]+):(.*)\\]$")

        for rawLine in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }

            if let metadata = metadataPattern?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
               metadata.numberOfRanges == 3,
               let keyRange = Range(metadata.range(at: 1), in: line),
               let valueRange = Range(metadata.range(at: 2), in: line) {
                let key = String(line[keyRange]).lowercased()
                let value = String(line[valueRange]).trimmingCharacters(in: .whitespaces)
                switch key {
                case "ti": title = value
                case "ar": artist = value
                case "offset":
                    if let ms = Double(value) { offset = ms / 1000.0 }
                default: break
                }
                // Metadata lines are not displayed as lyrics.
                continue
            }

            guard let regex = timestampPattern else { continue }
            let nsRange = NSRange(line.startIndex..<line.endIndex, in: line)
            let matches = regex.matches(in: line, range: nsRange)
            if matches.isEmpty {
                // Timestamp-less lyric files still deserve to be shown.
                if !line.hasPrefix("[") {
                    plainLines.append(line)
                }
                continue
            }

            var content = line
            for match in matches.reversed() {
                if let range = Range(match.range, in: content) {
                    content.removeSubrange(range)
                }
            }
            let text = content.trimmingCharacters(in: .whitespaces)
            for match in matches {
                guard match.numberOfRanges >= 3,
                      let minuteRange = Range(match.range(at: 1), in: line),
                      let secondRange = Range(match.range(at: 2), in: line),
                      let minutes = Double(line[minuteRange]),
                      let seconds = Double(line[secondRange]) else { continue }
                var fraction: Double = 0
                if match.numberOfRanges >= 4, let fractionRange = Range(match.range(at: 3), in: line) {
                    let digits = String(line[fractionRange])
                    fraction = (Double(digits) ?? 0) / pow(10, Double(digits.count))
                }
                entries.append((minutes * 60 + seconds + fraction + offset, text))
            }
        }

        entries.sort { $0.0 < $1.0 }
        var lines: [LyricLine] = []
        var index = 0
        for entry in entries {
            // Skip empty lyric lines that only carry a timestamp.
            if entry.1.isEmpty && !lines.isEmpty { continue }
            lines.append(LyricLine(id: index, time: max(0, entry.0), text: entry.1))
            index += 1
        }

        let plain = plainLines.isEmpty ? nil : plainLines.joined(separator: "\n")
        return Lyrics(
            lines: lines,
            title: title?.isEmpty == false ? title : nil,
            artist: artist?.isEmpty == false ? artist : nil,
            plainText: plain
        )
    }
}
