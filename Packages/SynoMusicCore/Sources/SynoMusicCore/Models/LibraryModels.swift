import Foundation

public struct Album: Identifiable, Codable, Hashable, Sendable {
    /// Stable identity for albums without album metadata. It must not depend
    /// on the localized display fallback.
    static let unknownKey = "\u{0}unknown-album"

    static func key(forName name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public var id: String
    public var name: String
    public var artist: String
    public var songCount: Int
    public var coverSongID: String?
    public var year: Int?

    public init(id: String, name: String, artist: String, songCount: Int, coverSongID: String? = nil, year: Int? = nil) {
        self.id = id
        self.name = name
        self.artist = artist
        self.songCount = songCount
        self.coverSongID = coverSongID
        self.year = year
    }

    public var displayName: String { name.isEmpty ? String(localized: "Unknown Album", bundle: .module, locale: AppLocalization.locale(for: .module)) : name }
    public var displayArtist: String { artist.isEmpty ? String(localized: "Unknown Artist", bundle: .module, locale: AppLocalization.locale(for: .module)) : artist }
}

public struct Artist: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var songCount: Int
    public var albumCount: Int
    public var coverSongID: String?

    public init(id: String, name: String, songCount: Int, albumCount: Int, coverSongID: String? = nil) {
        self.id = id
        self.name = name
        self.songCount = songCount
        self.albumCount = albumCount
        self.coverSongID = coverSongID
    }

    public var displayName: String { name.isEmpty ? String(localized: "Unknown Artist", bundle: .module, locale: AppLocalization.locale(for: .module)) : name }
    /// Sort key that groups names under their first Latin letter. Chinese names
    /// are transliterated to pinyin so they do not all collapse into "#".
    public var sectionKey: String {
        guard let first = displayName.first else { return "#" }
        if first.isLetter, first.isASCII {
            return String(first).uppercased()
        }
        let latin = displayName.applyingTransform(.toLatin, reverse: false) ?? displayName
        guard let latinFirst = latin.first, latinFirst.isLetter else { return "#" }
        return String(latinFirst).uppercased()
    }
}

public struct Playlist: Identifiable, Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case normal
        case smart
        case favorites
        case local
        case demo
    }

    public var id: String
    public var name: String
    public var songCount: Int
    public var kind: Kind
    public var coverSongID: String?
    public var updatedAt: Date?

    public init(
        id: String,
        name: String,
        songCount: Int,
        kind: Kind = .normal,
        coverSongID: String? = nil,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.songCount = songCount
        self.kind = kind
        self.coverSongID = coverSongID
        self.updatedAt = updatedAt
    }

    public var isFavorites: Bool { kind == .favorites }
    public var isLocal: Bool { kind == .local }
    /// 是否支持在 App 内编辑（添加/移除歌曲、重命名、删除）。
    /// 本地歌单与普通的 Audio Station 歌单可编辑；智能歌单、收藏和演示歌单仍只读。
    public var isEditable: Bool { isLocal || kind == .normal }
    public var displayName: String { name.isEmpty ? String(localized: "Untitled Playlist", bundle: .module, locale: AppLocalization.locale(for: .module)) : name }
}

public struct SongPage: Sendable {
    public var songs: [Song]
    public var offset: Int
    public var total: Int

    public init(songs: [Song], offset: Int, total: Int) {
        self.songs = songs
        self.offset = offset
        self.total = total
    }
}

public struct SearchResults: Sendable {
    public var songs: [Song]
    public var artists: [Artist]
    public var albums: [Album]
    public var playlists: [Playlist]

    public init(songs: [Song] = [], artists: [Artist] = [], albums: [Album] = [], playlists: [Playlist] = []) {
        self.songs = songs
        self.artists = artists
        self.albums = albums
        self.playlists = playlists
    }

    public var isEmpty: Bool {
        songs.isEmpty && artists.isEmpty && albums.isEmpty && playlists.isEmpty
    }
}

/// Everything needed to draw the library without hitting the network again.
public struct MusicLibrary: Codable, Sendable, Equatable {
    public var songs: [Song]
    public var playlists: [Playlist]
    public var syncedAt: Date

    public init(songs: [Song], playlists: [Playlist], syncedAt: Date = Date()) {
        self.songs = songs.deduplicatedSongs
        self.playlists = playlists
        self.syncedAt = syncedAt
    }

    public static let empty = MusicLibrary(songs: [], playlists: [], syncedAt: .distantPast)

    public mutating func fillMissingAddedDates(previous: MusicLibrary) {
        let dates = Dictionary(previous.songs.map { ($0.id, $0.addedAt ?? previous.syncedAt) },
                               uniquingKeysWith: min)
        for index in songs.indices where songs[index].addedAt == nil {
            songs[index].addedAt = dates[songs[index].id] ?? syncedAt
        }
    }

    public var albums: [Album] { LibraryIndex.albums(from: songs) }
    public var artists: [Artist] { LibraryIndex.artists(from: songs) }
    public var genres: [String] { LibraryIndex.genres(from: songs) }

    /// Complete, stable-order manifest, including artwork never opened in the UI.
    public var artworkSources: [SongArtworkSource] {
        artworkSources(artists: artists, albums: albums)
    }

    public func artworkSources(artists: [Artist], albums: [Album]) -> [SongArtworkSource] {
        var seen = Set<SongArtworkSource>()
        let candidates = songs.flatMap(\.artworkSources)
            + artists.map { SongArtworkSource.artist(name: $0.name) }
            + albums.map { SongArtworkSource.album(name: $0.name, artist: $0.artist) }
            + playlists.compactMap(\.coverSongID).map { SongArtworkSource.song(id: $0) }
        return candidates.filter { seen.insert($0).inserted }
    }


    public func songs(inAlbum album: Album) -> [Song] {
        let key = Album.key(forName: album.name)
        return songs.filter { $0.albumKey == key }
            .sorted { lhs, rhs in
                if lhs.discNumber != rhs.discNumber { return lhs.discNumber < rhs.discNumber }
                if lhs.trackNumber != rhs.trackNumber { return lhs.trackNumber < rhs.trackNumber }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
    }

    public func songs(byArtist artist: Artist) -> [Song] {
        songs.filter { $0.matchesArtist(named: artist.name) }
            .sorted { $0.album.localizedStandardCompare($1.album) == .orderedAscending }
    }

    public func songs(byArtistName name: String) -> [Song] {
        songs.filter { $0.matchesArtist(named: name) }
    }

    public func playlist(withID id: String) -> Playlist? {
        playlists.first { $0.id == id }
    }
}

extension Array where Element == Song {
    /// Collapses the same file indexed from several library folders. Exact id
    /// duplicates are dropped first; copies with different Audio Station ids
    /// but identical metadata are then collapsed by `duplicateKey`.
    public var deduplicatedSongs: [Song] {
        var seenIDs = Set<String>()
        var seenKeys = Set<String>()
        return filter { song in
            guard seenIDs.insert(song.id).inserted else { return false }
            guard let key = song.duplicateKey else { return true }
            return seenKeys.insert(key).inserted
        }
    }
}

public enum LibraryIndex {
    public static func albums(from songs: [Song]) -> [Album] {
        var order: [String] = []
        var buckets: [String: [Song]] = [:]
        for song in songs {
            let key = song.albumKey
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(song)
        }
        return order.compactMap { key -> Album? in
            guard let bucket = buckets[key], let first = bucket.first else { return nil }
            let sorted = bucket.sorted { $0.trackNumber < $1.trackNumber }
            return Album(
                id: key,
                name: first.unknownSafeAlbum,
                artist: first.albumArtist.isEmpty ? first.artist : first.albumArtist,
                songCount: bucket.count,
                coverSongID: sorted.first?.coverID ?? sorted.first?.id,
                year: bucket.compactMap(\.year).first
            )
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public static func artists(from songs: [Song]) -> [Artist] {
        var order: [String] = []
        var displayNames: [String: String] = [:]
        var buckets: [String: [Song]] = [:]
        for song in songs {
            let display = song.unknownSafeArtist
            let key = song.artistKey
            if buckets[key] == nil {
                order.append(key)
                displayNames[key] = display
            }
            buckets[key, default: []].append(song)
        }
        return order.compactMap { key -> Artist? in
            guard let bucket = buckets[key], let display = displayNames[key] else { return nil }
            let albums = Set(bucket.map(\.albumKey))
            return Artist(
                id: key == Song.unknownArtistKey ? key : display,
                name: display,
                songCount: bucket.count,
                albumCount: albums.count,
                coverSongID: bucket.first?.coverID ?? bucket.first?.id
            )
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public static func genres(from songs: [Song]) -> [String] {
        Array(Set(songs.map(\.genre).filter { !$0.isEmpty }))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
