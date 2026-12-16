import Foundation

/// An immutable, reusable search index for a library snapshot.
public struct MusicSearchIndex: Sendable {
    private struct Entry<Value: Sendable>: Sendable {
        let value: Value
        let text: SearchableText
    }

    private struct SearchableText: Sendable {
        let original: String
        let latin: String
        let initials: String
        let compact: String

        init(_ values: [String]) {
            let source = values.joined(separator: " ")
            original = Self.fold(source)
            latin = Self.latinize(source)
            compact = latin.filter { $0.isLetter || $0.isNumber }
            initials = latin
                .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                .compactMap(\.first)
                .map(String.init)
                .joined()
        }

        func contains(_ query: SearchableText) -> Bool {
            original.contains(query.original)
                || latin.contains(query.latin)
                || (!query.compact.isEmpty && (compact.contains(query.compact) || initials.contains(query.compact)))
        }

        private static func fold(_ value: String) -> String {
            value.trimmingCharacters(in: .whitespacesAndNewlines)
                .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
                .lowercased()
        }

        private static func latinize(_ value: String) -> String {
            let latin = value.applyingTransform(.toLatin, reverse: false) ?? value
            return fold(latin)
        }
    }

    private let songs: [Entry<Song>]
    private let artists: [Entry<Artist>]
    private let albums: [Entry<Album>]
    private let playlists: [Entry<Playlist>]

    public init(library: MusicLibrary, playlists: [Playlist]? = nil) {
        songs = library.songs.map { song in
            Entry(
                value: song,
                text: SearchableText([
                    song.title, song.artist, song.album, song.albumArtist,
                    song.effectiveArtist, song.genre
                ])
            )
        }
        artists = library.artists.map { Entry(value: $0, text: SearchableText([$0.displayName])) }
        albums = library.albums.map {
            Entry(value: $0, text: SearchableText([$0.displayName, $0.displayArtist]))
        }
        self.playlists = (playlists ?? library.playlists).map {
            Entry(value: $0, text: SearchableText([$0.displayName]))
        }
    }

    public func search(_ query: String) throws -> SearchResults {
        let needle = SearchableText([query])
        guard !needle.original.isEmpty else { return SearchResults() }

        return SearchResults(
            songs: try matches(songs, query: needle),
            artists: try matches(artists, query: needle),
            albums: try matches(albums, query: needle),
            playlists: try matches(playlists, query: needle)
        )
    }

    public func searchSongs(_ query: String) throws -> [Song] {
        let needle = SearchableText([query])
        guard !needle.original.isEmpty else { return songs.map(\.value) }
        return try matches(songs, query: needle)
    }

    private func matches<Value: Sendable>(
        _ entries: [Entry<Value>],
        query: SearchableText
    ) throws -> [Value] {
        var result: [Value] = []
        result.reserveCapacity(min(entries.count, 64))
        for (offset, entry) in entries.enumerated() {
            if offset.isMultiple(of: 256) { try Task.checkCancellation() }
            if entry.text.contains(query) { result.append(entry.value) }
        }
        return result
    }
}
