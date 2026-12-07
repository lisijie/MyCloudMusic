import XCTest
@testable import SynoMusicCore

final class MusicDatabaseTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SynoMusicDBTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func song(_ id: String, title: String? = nil, artist: String = "Artist") -> Song {
        Song(id: id, title: title ?? "Song \(id)", artist: artist, album: "Album", duration: 60)
    }

    private func makeDatabase() throws -> MusicDatabase {
        try MusicDatabase(directory: directory)
    }

    func testFavoritesPersistAndCanBeToggledOff() async throws {
        let database = try makeDatabase()
        let liked = try await database.toggleFavorite(song("1"), scope: .live)
        XCTAssertTrue(liked)

        let reloaded = try makeDatabase()
        let favorites = try await reloaded.favorites(scope: .live)
        XCTAssertEqual(favorites.map(\.id), ["1"])

        let unliked = try await reloaded.toggleFavorite(song("1"), scope: .live)
        XCTAssertFalse(unliked)
        let emptyFavorites = try await reloaded.favorites(scope: .live)
        XCTAssertTrue(emptyFavorites.isEmpty)
    }

    func testFavoriteAndDemoScopesAreIsolated() async throws {
        let database = try makeDatabase()
        try await database.toggleFavorite(song("live"), scope: .live)
        try await database.toggleFavorite(song("demo"), scope: .demo)

        let liveFavorites = try await database.favorites(scope: .live)
        let demoFavorites = try await database.favorites(scope: .demo)
        XCTAssertEqual(liveFavorites.map(\.id), ["live"])
        XCTAssertEqual(demoFavorites.map(\.id), ["demo"])
    }

    func testRecentPlaysAreDedupedAndOrdered() async throws {
        let database = try makeDatabase()
        try await database.recordPlay(song("1"), scope: .live)
        try await database.recordPlay(song("2"), scope: .live)
        try await database.recordPlay(song("1"), scope: .live)

        let recent = try await database.recent(limit: 30, scope: .live)
        XCTAssertEqual(recent.map(\.id), ["1", "2"])
    }

    func testLibraryRoundTripAndPlaylistSongsCache() async throws {
        let database = try makeDatabase()
        let emptyLibrary = try await database.loadLibrary()
        XCTAssertNil(emptyLibrary)

        let songs = [song("1", title: "夜航"), song("2", title: "Midnight Drive")]
        let playlist = Playlist(id: "p1", name: "深夜驾驶", songCount: 2)
        let library = MusicLibrary(songs: songs, playlists: [playlist])
        try await database.saveLibrary(library)
        try await database.savePlaylistSongs(playlistID: "p1", songs: songs)

        let reloaded = try makeDatabase()
        let loadedOptional = try await reloaded.loadLibrary()
        let loaded = try XCTUnwrap(loadedOptional)
        XCTAssertEqual(loaded.songs.map(\.id), ["1", "2"])
        XCTAssertEqual(loaded.playlists.map(\.id), ["p1"])
        let cachedSongs = try await reloaded.playlistSongs(playlistID: "p1")
        XCTAssertEqual(cachedSongs.map(\.id), ["1", "2"])

        // A normal library refresh must not throw away cached playlist songs.
        try await reloaded.saveLibrary(library)
        let cachedAfterResync = try await reloaded.playlistSongs(playlistID: "p1")
        XCTAssertEqual(cachedAfterResync.map(\.id), ["1", "2"])
    }

    func testDevicePlaylistsAreEditableOrderedAndScoped() async throws {
        let database = try makeDatabase()
        let livePlaylist = try await database.createLocalPlaylist(named: "夜跑", scope: .live)
        let demoPlaylist = try await database.createLocalPlaylist(named: "演示收藏", scope: .demo)

        XCTAssertTrue(livePlaylist.isLocal)
        let insertedSecond = try await database.addSong(
            song("2"),
            toLocalPlaylist: livePlaylist.id,
            scope: .live
        )
        let insertedFirst = try await database.addSong(
            song("1"),
            toLocalPlaylist: livePlaylist.id,
            scope: .live
        )
        let duplicate = try await database.addSong(
            song("1"),
            toLocalPlaylist: livePlaylist.id,
            scope: .live
        )
        XCTAssertTrue(insertedSecond)
        XCTAssertTrue(insertedFirst)
        XCTAssertFalse(duplicate)

        let liveSongs = try await database.localPlaylistSongs(playlistID: livePlaylist.id, scope: .live)
        XCTAssertEqual(liveSongs.map(\.id), ["2", "1"])

        let livePlaylists = try await database.localPlaylists(scope: .live)
        let demoPlaylists = try await database.localPlaylists(scope: .demo)
        XCTAssertEqual(livePlaylists.map(\.id), [livePlaylist.id])
        XCTAssertEqual(livePlaylists.first?.songCount, 2)
        XCTAssertEqual(livePlaylists.first?.coverSongID, "2")
        XCTAssertEqual(demoPlaylists.map(\.id), [demoPlaylist.id])

        try await database.renameLocalPlaylist(id: livePlaylist.id, name: "晨跑", scope: .live)
        let renamed = try await database.localPlaylists(scope: .live).first
        XCTAssertEqual(renamed?.name, "晨跑")

        let reloaded = try makeDatabase()
        let persistedSongs = try await reloaded.localPlaylistSongs(playlistID: livePlaylist.id, scope: .live)
        XCTAssertEqual(persistedSongs.map(\.id), ["2", "1"])

        let removed = try await reloaded.removeSong(
            song("2"),
            fromLocalPlaylist: livePlaylist.id,
            scope: .live
        )
        XCTAssertTrue(removed)
        let remainingSongs = try await reloaded.localPlaylistSongs(playlistID: livePlaylist.id, scope: .live)
        XCTAssertEqual(remainingSongs.map(\.id), ["1"])

        try await reloaded.deleteLocalPlaylist(id: livePlaylist.id, scope: .live)
        let remainingPlaylists = try await reloaded.localPlaylists(scope: .live)
        XCTAssertTrue(remainingPlaylists.isEmpty)
    }

    func testDemoSeedMarker() async throws {
        let database = try makeDatabase()
        let initiallySeeded = await database.demoSeedCompleted()
        XCTAssertFalse(initiallySeeded)
        try await database.markDemoSeedCompleted()
        let markedSeeded = await database.demoSeedCompleted()
        XCTAssertTrue(markedSeeded)
        try await database.reset()
        let resetSeeded = await database.demoSeedCompleted()
        XCTAssertFalse(resetSeeded)
    }

    func testFavoritesSurviveLibrarySyncAndPickUpUpdatedMetadata() async throws {
        let database = try makeDatabase()
        let oldSong = song("1", title: "旧标题")
        try await database.toggleFavorite(oldSong, scope: .live)

        let updatedLibrary = MusicLibrary(
            songs: [song("1", title: "新标题")],
            playlists: []
        )
        try await database.saveLibrary(updatedLibrary)
        let favorites = try await database.favorites(scope: .live)
        XCTAssertEqual(favorites.first?.title, "新标题")
    }

    func testClearLibraryKeepsFavoritesAndRecent() async throws {
        let database = try makeDatabase()
        try await database.saveLibrary(MusicLibrary(songs: [song("1"), song("2")], playlists: []))
        try await database.toggleFavorite(song("1"), scope: .live)
        try await database.recordPlay(song("2"), scope: .live)

        try await database.clearLibraryCache()
        let libraryAfterClear = try await database.loadLibrary()
        XCTAssertNil(libraryAfterClear)
        let favoritesAfterClear = try await database.favorites(scope: .live)
        let recentAfterClear = try await database.recent(limit: 10, scope: .live)
        XCTAssertEqual(favoritesAfterClear.map(\.id), ["1"])
        XCTAssertEqual(recentAfterClear.map(\.id), ["2"])
    }

    func testUnknownArtistFallback() {
        let unknown = Song(id: "x", title: "Untagged", artist: "", album: "A", albumArtist: "")
        XCTAssertEqual(unknown.unknownSafeArtist, "未知歌手")
        XCTAssertTrue(unknown.matchesArtist(named: "未知歌手"))

        let library = MusicLibrary(songs: [unknown], playlists: [])
        XCTAssertEqual(library.artists.first?.name, "未知歌手")
    }

    func testMigratesLegacyJSONDataOnce() async throws {
        let favorites = [song("1", title: "Legacy favorite"), song("demo-1", title: "Old demo like")]
        let library = MusicLibrary(songs: [song("1", title: "Legacy favorite"), song("2")], playlists: [])
        let legacy = LegacySnapshot(favorites: favorites, recent: [song("2")], playCounts: ["2": 3, "demo-1": 1], lastPlayedAt: Date())

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(legacy).write(to: directory.appendingPathComponent("user-library.json"))
        try encoder.encode(library).write(to: directory.appendingPathComponent("library-cache.json"))

        let database = try makeDatabase()
        try await database.migrateLegacyJSONIfNeeded()

        let migratedFavorites = try await database.favorites(scope: .live)
        let migratedRecent = try await database.recent(limit: 10, scope: .live)
        XCTAssertEqual(migratedFavorites.map(\.id), ["1"])
        XCTAssertEqual(migratedRecent.map(\.id), ["2"])
        let loadedOptional = try await database.loadLibrary()
        let loaded = try XCTUnwrap(loadedOptional)
        XCTAssertEqual(loaded.songs.count, 2)

        // Migration is idempotent and archives the old files.
        try await database.migrateLegacyJSONIfNeeded()
        let favoritesAfterSecondMigration = try await database.favorites(scope: .live)
        XCTAssertEqual(favoritesAfterSecondMigration.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("user-library.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("user-library.json.migrated").path))
    }

    func testResetClearsEverything() async throws {
        let database = try makeDatabase()
        try await database.saveLibrary(MusicLibrary(songs: [song("1")], playlists: []))
        try await database.toggleFavorite(song("1"), scope: .live)
        try await database.recordPlay(song("1"), scope: .live)
        try await database.reset()

        let clearedLibrary = try await database.loadLibrary()
        let clearedFavorites = try await database.favorites(scope: .live)
        let clearedRecent = try await database.recent(limit: 10, scope: .live)
        XCTAssertNil(clearedLibrary)
        XCTAssertTrue(clearedFavorites.isEmpty)
        XCTAssertTrue(clearedRecent.isEmpty)
    }
}

private struct LegacySnapshot: Codable {
    var favorites: [Song]
    var recent: [Song]
    var playCounts: [String: Int]
    var lastPlayedAt: Date?
}
