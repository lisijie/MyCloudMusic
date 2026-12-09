import Foundation

/// Abstraction over a real Synology Audio Station and the offline demo library.
public protocol MusicService: Sendable {
    var isDemo: Bool { get }

    func fetchSongsPage(offset: Int, limit: Int) async throws -> SongPage
    func fetchPlaylists() async throws -> [Playlist]
    func fetchPlaylistSongs(id: String) async throws -> [Song]
    func createPlaylist(named name: String, songIDs: [String]) async throws -> String
    func updatePlaylistSongs(id: String, songIDs: [String]) async throws
    func replacePlaylist(id: String, named name: String, songIDs: [String]) async throws
    func deletePlaylist(id: String) async throws
    func fetchLyrics(for song: Song) async throws -> Lyrics?
    func coverURL(for song: Song) async -> URL?
    /// Artwork URLs in display-priority order.
    func artworkURLs(for song: Song) async -> [URL]
    func artistCoverURL(for artist: Artist) async -> URL?
    func streamSource(for song: Song) async throws -> StreamSource
    /// A short server description shown in settings, e.g. "DS920+ · DSM 7.2".
    func serverDescription() async -> String?
}

public extension MusicService {
    func serverDescription() async -> String? { nil }

    func artworkURLs(for song: Song) async -> [URL] {
        guard let url = await coverURL(for: song) else { return [] }
        return [url]
    }

    func artistCoverURL(for artist: Artist) async -> URL? { nil }

    func createPlaylist(named name: String, songIDs: [String]) async throws -> String {
        throw SynologyError.audioStationUnavailable
    }

    func replacePlaylist(id: String, named name: String, songIDs: [String]) async throws {
        throw SynologyError.audioStationUnavailable
    }

    func updatePlaylistSongs(id: String, songIDs: [String]) async throws {
        throw SynologyError.audioStationUnavailable
    }

    func deletePlaylist(id: String) async throws {
        throw SynologyError.audioStationUnavailable
    }
}

public actor LiveMusicService: MusicService {
    private let client: SynologyClient

    public init(client: SynologyClient) {
        self.client = client
    }

    public nonisolated var isDemo: Bool { false }

    public func fetchSongsPage(offset: Int, limit: Int) async throws -> SongPage {
        let data = try await client.fetchSongs(offset: offset, limit: limit)
        return SynologyParser.parseSongPage(data)
    }

    public func fetchPlaylists() async throws -> [Playlist] {
        let data = try await client.fetchPlaylists()
        return SynologyParser.parsePlaylists(data)
    }

    public func fetchPlaylistSongs(id: String) async throws -> [Song] {
        let data = try await client.fetchPlaylistSongs(id: id)
        return SynologyParser.parsePlaylistSongs(data)
    }

    public func createPlaylist(named name: String, songIDs: [String]) async throws -> String {
        try await client.createPlaylist(named: name, songIDs: songIDs)
    }

    public func replacePlaylist(id: String, named name: String, songIDs: [String]) async throws {
        try await client.replacePlaylist(id: id, named: name, songIDs: songIDs)
    }

    public func updatePlaylistSongs(id: String, songIDs: [String]) async throws {
        try await client.updatePlaylistSongs(id: id, songIDs: songIDs)
    }

    public func deletePlaylist(id: String) async throws {
        try await client.deletePlaylist(id: id)
    }

    public func fetchLyrics(for song: Song) async throws -> Lyrics? {
        guard let text = try await client.fetchLyrics(songID: song.id), !text.isEmpty else { return nil }
        let parsed = LRCParser.parse(text)
        return parsed.isEmpty ? nil : parsed
    }

    public func coverURL(for song: Song) async -> URL? {
        try? await client.coverURL(for: song.coverID ?? song.id)
    }

    public func artworkURLs(for song: Song) async -> [URL] {
        var urls: [URL] = []
        for source in song.artworkSources {
            let url: URL?
            switch source {
            case .song(let id):
                url = try? await client.coverURL(for: id)
            case .album(let name, let artist):
                url = try? await client.albumCoverURL(for: name, artist: artist)
            case .artist(let name):
                url = try? await client.artistCoverURL(for: name)
            }
            if let url, !urls.contains(url) {
                urls.append(url)
            }
        }
        return urls
    }

    public func artistCoverURL(for artist: Artist) async -> URL? {
        try? await client.artistCoverURL(for: artist.name)
    }

    public func streamSource(for song: Song) async throws -> StreamSource {
        try await client.streamURL(for: song)
    }

    public func serverDescription() async -> String? {
        guard let info = try? await client.audioStationInfo() else { return nil }
        let version = info.firstNonEmptyString("version_string", "version")
        let model = info.firstNonEmptyString("model")
        let parts = [model, version.map { "Audio Station \($0)" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
