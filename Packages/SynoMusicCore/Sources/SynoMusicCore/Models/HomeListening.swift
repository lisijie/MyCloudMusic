import Foundation

public struct HomeListening: Sendable {
    private var songs: [String: Double] = [:]
    var lastPlayedAt: [String: Date] = [:]
    var playCounts: [String: Int] = [:]
    func score(for id: String) -> Double { songs[id, default: 0] }
    private var albums: [String: Double] = [:]
    private var artists: [String: Double] = [:]
    private var playlists: [String: Double] = [:]

    public init() {}

    static func decay(_ score: Double, from date: Date, to now: Date) -> Double {
        score * exp2(-max(0, now.timeIntervalSince(date)) / (30 * 86_400))
    }

    mutating func add(_ song: Song, count: Double, lastPlayed: Date, now: Date, plays: Int = 1) {
        lastPlayedAt[song.id] = lastPlayed
        playCounts[song.id] = plays
        let score = Self.decay(count, from: lastPlayed, to: now)
        songs[song.id] = score
        albums[song.albumKey, default: 0] += score
        artists[song.artistKey, default: 0] += score
    }

    mutating func include(songID: String, inPlaylist id: String) {
        playlists[id, default: 0] += songs[songID, default: 0]
    }

    public func rankedAlbums(_ items: [Album]) -> [Album] {
        ranked(items, scores: albums, count: \.songCount, name: \.name)
    }

    public func rankedArtists(_ items: [Artist]) -> [Artist] {
        ranked(items, scores: artists, count: \.songCount, name: \.name, key: { $0.id.lowercased() })
    }

    public func rankedPlaylists(_ items: [Playlist], cached: [String: [Song]] = [:]) -> [Playlist] {
        var scores = playlists
        for (id, tracks) in cached {
            scores[id] = Set(tracks.map(\.id)).reduce(0) { $0 + songs[$1, default: 0] }
        }
        return ranked(items, scores: scores, count: \.songCount, name: \.displayName)
    }

    private func ranked<T: Identifiable>(
        _ items: [T], scores: [String: Double], count: (T) -> Int, name: (T) -> String,
        key: (T) -> String = { $0.id }
    ) -> [T] where T.ID == String {
        items.sorted {
            let lhs = scores[key($0), default: 0]
            let rhs = scores[key($1), default: 0]
            if lhs != rhs { return lhs > rhs }
            if count($0) != count($1) { return count($0) > count($1) }
            return name($0).localizedStandardCompare(name($1)) == .orderedAscending
        }
    }
}
