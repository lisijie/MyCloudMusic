import Foundation

public enum ListeningPeriod: CaseIterable, Sendable {
    case week, month, year, lifetime

    func start(at now: Date, calendar: Calendar) -> Date? {
        switch self {
        case .week, .month:
            return calendar.date(byAdding: .day, value: self == .week ? -6 : -29,
                                 to: calendar.startOfDay(for: now))
        case .year: return calendar.dateInterval(of: .year, for: now)?.start
        case .lifetime: return nil
        }
    }
}

public struct ListeningProfile: Sendable {
    public struct Play: Identifiable, Sendable {
        public let id: String
        public let date: Date
        public let title: String
        public let artist: String
        public let seconds: Double
    }

    public struct Entry: Identifiable, Sendable {
        public let id: String
        public let name: String
        public let artist: String
        public var plays: Int
        public var seconds: Double
    }

    public private(set) var plays = 0
    public private(set) var seconds = 0.0
    public private(set) var explored = 0
    public let librarySize: Int
    public internal(set) var days: [Date: Double] = [:]
    public private(set) var tracks: [Entry] = []
    public private(set) var artists: [Entry] = []
    public private(set) var albums: [Entry] = []

    init(rows: [(song: Song, count: Int, duration: Double)], library: Set<String>) {
        librarySize = library.count
        var byArtist = [String: Entry]()
        var byAlbum = [String: Entry]()
        for (song, count, duration) in rows {
            plays += count
            seconds += duration
            if library.contains(song.id) { explored += 1 }
            tracks.append(Entry(id: song.id, name: song.title, artist: song.unknownSafeArtist,
                                plays: count, seconds: duration))
            func aggregate(_ group: inout [String: Entry], id: String, name: String) {
                var item = group[id] ?? Entry(id: id, name: name, artist: "", plays: 0, seconds: 0)
                item.plays += count
                item.seconds += duration
                group[id] = item
            }
            aggregate(&byArtist, id: song.artistKey, name: song.unknownSafeArtist)
            aggregate(&byAlbum, id: song.albumKey, name: song.unknownSafeAlbum)
        }
        func ranked(_ a: Entry, _ b: Entry) -> Bool {
            if a.plays != b.plays { return a.plays > b.plays }
            if a.seconds != b.seconds { return a.seconds > b.seconds }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        tracks.sort(by: ranked)
        artists = byArtist.values.sorted(by: ranked)
        albums = byAlbum.values.sorted(by: ranked)
    }
}
