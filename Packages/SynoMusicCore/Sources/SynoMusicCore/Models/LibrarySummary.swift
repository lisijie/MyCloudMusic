import Foundation

public struct LibrarySummary: Sendable {
    public let albums: [Album]
    public let artists: [Artist]
    public let popularArtists: [Artist]
    public let recentlyAdded: [Song]
    public let dailySongs: [Song]
    public let homeArtworkSongs: [Song]
    public let artworkSources: [SongArtworkSource]
    public let songsByID: [String: Song]

    public init(_ library: MusicLibrary) {
        albums = library.albums
        artists = library.artists
        popularArtists = artists.sorted {
            if $0.songCount == $1.songCount {
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            return $0.songCount > $1.songCount
        }
        let dated = library.songs.filter { $0.addedAt != nil }
        recentlyAdded = dated.isEmpty ? Array(library.songs.suffix(6).reversed())
            : Array(dated.sorted { ($0.addedAt ?? .distantPast) > ($1.addedAt ?? .distantPast) }.prefix(6))
        dailySongs = DailyMix.songs(from: library.songs, limit: 30)
        homeArtworkSongs = library.songs.distinctArtworkSongs(limit: 4)
        artworkSources = library.artworkSources(artists: artists, albums: albums)
        songsByID = Dictionary(library.songs.lazy.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func albums(for artist: Artist, in library: MusicLibrary) -> [Album] {
        let keys = Set(library.songs.lazy.filter { $0.matchesArtist(named: artist.name) }.map(\.albumKey))
        return albums.filter {
            $0.artist.compare(artist.name, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) == .orderedSame
                || keys.contains(Album.key(forName: $0.name))
        }
    }
}
