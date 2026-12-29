import XCTest
import SQLite3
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

    func testListeningProfilePeriodsRankingsAndLocalDays() async throws {
        let db = try makeDatabase()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 8 * 3600))
        let day = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 3)))
        let a = song("a")
        let b = song("b")
        let removed = song("removed", artist: "Other")
        func record(_ track: Song, _ offset: Double, _ seconds: Double, scope: LibraryScope = .live) async throws {
            var event = PlayEvent(song: track, origin: .init(.library), startedAt: day.addingTimeInterval(offset),
                                  isRepeat: false, duration: 60)
            event.finished = true
            event.playedSeconds = seconds
            try await db.savePlay(event, scope: scope)
        }
        try await record(a, 0, 20)
        try await record(b, 60, 30)
        try await record(a, -1, 15)
        try await record(removed, -6 * 86400, 5)
        try await record(b, -6 * 86400 - 1, 10)
        try await record(a, -31 * 86400, 60)
        try await record(a, 30, 40, scope: .demo)
        func profile(_ period: ListeningPeriod) async throws -> ListeningProfile {
            try await db.listeningProfile(scope: .live, period: period, songs: [a, b, song("never")],
                                          now: day.addingTimeInterval(120), calendar: calendar)
        }
        let week = try await profile(.week)
        XCTAssertEqual(week.plays, 4)
        XCTAssertEqual(week.seconds, 70)
        XCTAssertEqual(week.tracks.first?.id, "a")
        XCTAssertEqual(week.artists.first?.plays, 3)
        XCTAssertEqual(week.albums.first?.plays, 4)
        XCTAssertEqual(week.explored, 2)
        XCTAssertEqual(week.librarySize, 3)
        XCTAssertEqual(week.days[day], 50)
        let year = try await profile(.year)
        let month = try await profile(.month)
        let all = try await profile(.lifetime)
        XCTAssertEqual(year.plays, 3)
        XCTAssertEqual(month.plays, 5)
        XCTAssertEqual(all.plays, 6)
        XCTAssertEqual(all.seconds, 140)
        let events = try await db.listeningDay(scope: .live, date: day, calendar: calendar)
        XCTAssertEqual(events.map(\.seconds), [30, 20])
    }

    func testPlaybackCheckpointsAndScope() async throws {
        let db = try makeDatabase()
        let track = song("1")
        var event = PlayEvent(song: track, origin: .init(.playlist, id: "mix"), startedAt: Date(),
                              isRepeat: true, duration: 60)
        try await db.savePlay(event, scope: .live)
        event.playedSeconds = 10
        try await db.savePlay(event, scope: .live)
        try await db.savePlay(event, scope: .live)
        event.playedSeconds = 25
        event.finished = true
        event.skipped = true
        try await db.savePlay(event, scope: .live)
        try await db.savePlay(event, scope: .live)
        try await db.recordPlay(track, scope: .demo)
        try assertRows("""
            SELECT 1 FROM play_events e JOIN recent_plays r USING (song_id, scope)
            WHERE e.scope='live' AND source_id='mix' AND source_type='playlist' AND is_repeat=1
            AND is_skipped=1 AND finished=1 AND played_seconds=25 AND total_seconds=25
            AND play_count=1 AND skip_count=1 AND first_played_at=started_at AND score=1
        """, count: 1)
        try await db.clearRecent(scope: .live)
        try assertRows("SELECT 1 FROM play_events WHERE scope='live'", count: 0)
        try assertRows("SELECT 1 FROM play_events WHERE scope='demo'", count: 1)
        try await db.reset()
        try assertRows("SELECT 1 FROM play_events", count: 0)
    }

    func testLegacyPlayCountDecaysWithoutReactivatingOldPlays() async throws {
        let now = Date(timeIntervalSince1970: 1800000000)
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(directory.appendingPathComponent("music.sqlite3").path, &handle), SQLITE_OK)
        let sql = """
            CREATE TABLE recent_plays(song_id TEXT, scope TEXT, played_at REAL, play_count INTEGER,
                                      PRIMARY KEY(song_id, scope));
            INSERT INTO recent_plays VALUES ('old', 'live', 1800000000 - 30 * 86400, 8);
        """
        XCTAssertEqual(sqlite3_exec(handle, sql, nil, nil, nil), SQLITE_OK)
        sqlite3_close(handle)
        let db = try makeDatabase()
        let event = PlayEvent(song: song("old"), origin: .init(.search), startedAt: now,
                              isRepeat: false, duration: 60)
        try await db.savePlay(event, scope: .live)
        try assertRows("SELECT 1 FROM recent_plays WHERE play_count=9 AND score=5 AND first_played_at IS NULL", count: 1)
        try assertRows("SELECT 1 FROM play_events", count: 1)
    }

    private func assertRows(_ sql: String, count: Int, line: UInt = #line) throws {
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(directory.appendingPathComponent("music.sqlite3").path, &handle), SQLITE_OK)
        defer { sqlite3_close(handle) }
        var statement: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(handle, "SELECT COUNT(*) FROM (" + sql + ")", -1, &statement, nil), SQLITE_OK)
        defer { sqlite3_finalize(statement) }
        XCTAssertEqual(sqlite3_step(statement), SQLITE_ROW)
        XCTAssertEqual(Int(sqlite3_column_int(statement, 0)), count, line: line)
    }

    func testClockExcludesPauseAndSnapshotsDoNotRestartIt() {
        var clock = ListeningClock(event: PlayEvent(song: song("1"), origin: .init(.library),
                                                  startedAt: Date(), isRepeat: false, duration: 60))
        clock.resume(at: 1)
        clock.resume(at: 2)
        XCTAssertEqual(clock.snapshot(at: 5, duration: 60).playedSeconds, 4)
        clock.pause(at: 11)
        clock.resume(at: 51)
        XCTAssertEqual(clock.snapshot(at: 55, duration: 60).playedSeconds, 14)
    }

    func testHomeRankingDecaysCountsAndFallsBackToSize() {
        let now = Date()
        let old = Song(id: "old", title: "", artist: "Old", album: "Old")
        let fresh = Song(id: "new", title: "", artist: "New", album: "New")
        let tracks = [old, fresh, Song(id: "extra", title: "", artist: "Old", album: "Old")]
        let albums = LibraryIndex.albums(from: tracks)
        let artists = LibraryIndex.artists(from: tracks)
        var listening = HomeListening()
        XCTAssertEqual(listening.rankedAlbums(albums).first?.name, "Old")
        XCTAssertEqual(listening.rankedArtists(artists).first?.name, "Old")
        listening.add(old, count: 4, lastPlayed: now.addingTimeInterval(-30 * 86400), now: now)
        listening.add(fresh, count: 3, lastPlayed: now, now: now)
        XCTAssertEqual(listening.rankedAlbums(albums).first?.name, "New")
        XCTAssertEqual(listening.rankedArtists(artists).first?.name, "New")
    }

    func testHomeListeningIncludesPersistedPlaylistsAndRespectsScope() async throws {
        let db = try makeDatabase()
        let track = song("played")
        let local = try await db.createLocalPlaylist(named: "Local", songs: [track], scope: .live)
        let remote = Playlist(id: "remote", name: "Remote", songCount: 1)
        let large = Playlist(id: "large", name: "Large", songCount: 99)
        let items = [large, remote, local]
        try await db.savePlaylistSongs(playlistID: remote.id, songs: [track])
        try await db.recordPlay(track, scope: .live)
        let live = try await db.homeListening(scope: .live)
        let demo = try await db.homeListening(scope: .demo)
        XCTAssertEqual(live.rankedPlaylists(items).map(\.id), [local.id, remote.id, large.id])
        XCTAssertEqual(live.rankedPlaylists(items, cached: [local.id: []]).first?.id, remote.id)
        XCTAssertEqual(demo.rankedPlaylists(items).first?.id, large.id)
    }

    func testLibrarySyncRepairsOnlyUniqueLocalPlaylistReferencesInOrder() async throws {
        let database = try makeDatabase()
        let moved = song("old", title: "Moved")
        let unchanged = song("same")
        let ambiguous = song("ambiguous", title: "Duplicate")
        let playlist = try await database.createLocalPlaylist(
            named: "Mix", songs: [moved, unchanged, ambiguous], scope: .live, namespace: "server"
        )
        let other = try await database.createLocalPlaylist(
            named: "Other server", songs: [moved], scope: .live, namespace: "other"
        )
        let freshSongs = [
            song("new", title: "Moved"), unchanged,
            song("copy-a", title: "Duplicate"), song("copy-b", title: "Duplicate")
        ]
        try await database.saveLibrary(
            MusicLibrary(songs: freshSongs, playlists: [], syncedAt: Date()),
            playlistRepairSource: ("server", freshSongs)
        )

        let repaired = try await database.localPlaylistSongs(playlistID: playlist.id, scope: .live)
        let untouched = try await database.localPlaylistSongs(playlistID: other.id, scope: .live)
        XCTAssertEqual(repaired.map(\.id), ["new", "same", "ambiguous"])
        XCTAssertEqual(untouched.map(\.id), ["old"])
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

    func testLastPlayedAtIsScopedAndClearedWithRecent() async throws {
        let database = try makeDatabase()
        let emptyLivePlayedAt = try await database.lastPlayedAt(scope: .live)
        XCTAssertNil(emptyLivePlayedAt)

        try await database.recordPlay(song("1"), scope: .live)
        try await database.recordPlay(song("1"), scope: .demo)
        let livePlayedAt = try await database.lastPlayedAt(scope: .live)
        XCTAssertNotNil(livePlayedAt)

        try await database.clearRecent(scope: .live)
        let clearedLivePlayedAt = try await database.lastPlayedAt(scope: .live)
        let demoPlayedAt = try await database.lastPlayedAt(scope: .demo)
        XCTAssertNil(clearedLivePlayedAt)
        XCTAssertNotNil(demoPlayedAt)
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

    func testBulkPlaylistCreationPreservesSongOrderAndDeduplicates() async throws {
        let database = try makeDatabase()
        let playlist = try await database.createLocalPlaylist(
            named: "整张专辑",
            songs: [song("2"), song("1"), song("2")],
            scope: .live,
            namespace: "nas-a"
        )

        XCTAssertEqual(playlist.songCount, 2)
        XCTAssertEqual(playlist.coverSongID, "2")
        let songs = try await database.localPlaylistSongs(playlistID: playlist.id, scope: .live)
        XCTAssertEqual(songs.map(\.id), ["2", "1"])
    }

    func testLocalPlaylistSyncCreatesOnceAndStaysOnOwningServer() async throws {
        let database = try makeDatabase()
        _ = try await database.createLocalPlaylist(
            named: "夜跑",
            songs: [song("2"), song("1")],
            scope: .live,
            namespace: "nas-a"
        )
        let first = PlaylistSyncService()

        let ids = try await database.synchronizeLocalPlaylists(
            using: first, scope: .live, namespace: "nas-a"
        )
        _ = try await database.synchronizeLocalPlaylists(
            using: first, scope: .live, namespace: "nas-a"
        )
        XCTAssertEqual(ids, ["remote-1"])
        let firstCreateCount = await first.createCount()
        let firstSongIDs = await first.lastSongIDs()
        XCTAssertEqual(firstCreateCount, 1)
        XCTAssertEqual(firstSongIDs, ["2", "1"])

        let other = PlaylistSyncService()
        let otherIDs = try await database.synchronizeLocalPlaylists(
            using: other, scope: .live, namespace: "nas-b"
        )
        XCTAssertTrue(otherIDs.isEmpty)
        let otherCreateCount = await other.createCount()
        XCTAssertEqual(otherCreateCount, 0)
    }

    func testPlaylistUpdateFailureRetriesWithoutCreatingDuplicate() async throws {
        let database = try makeDatabase()
        let playlist = try await database.createLocalPlaylist(
            named: "夜跑", songs: [song("1")], scope: .live, namespace: "nas-a"
        )
        let service = PlaylistSyncService()
        _ = try await database.synchronizeLocalPlaylists(
            using: service, scope: .live, namespace: "nas-a"
        )
        _ = try await database.addSong(song("2"), toLocalPlaylist: playlist.id, scope: .live)
        await service.failNextReplace()

        do {
            _ = try await database.synchronizeLocalPlaylists(
                using: service, scope: .live, namespace: "nas-a"
            )
            XCTFail("Expected a transient update failure")
        } catch PlaylistSyncTestError.transient {}

        _ = try await database.synchronizeLocalPlaylists(
            using: service, scope: .live, namespace: "nas-a"
        )
        let createCount = await service.createCount()
        let songIDs = await service.lastSongIDs()
        let replaceCount = await service.replaceCount()
        XCTAssertEqual(createCount, 1)
        XCTAssertEqual(songIDs, ["1", "2"])
        XCTAssertGreaterThanOrEqual(replaceCount, 3)
    }

    func testPlaylistDeleteFailureRetainsTombstoneAndRetries() async throws {
        let database = try makeDatabase()
        let playlist = try await database.createLocalPlaylist(
            named: "临时歌单", songs: [song("1")], scope: .live, namespace: "nas-a"
        )
        let service = PlaylistSyncService()
        _ = try await database.synchronizeLocalPlaylists(
            using: service, scope: .live, namespace: "nas-a"
        )
        try await database.deleteLocalPlaylist(id: playlist.id, scope: .live)
        await service.failNextDelete()

        do {
            _ = try await database.synchronizeLocalPlaylists(
                using: service, scope: .live, namespace: "nas-a"
            )
            XCTFail("Expected a transient delete failure")
        } catch PlaylistSyncTestError.transient {}
        let remoteIDs = try await database.localPlaylistRemoteIDs(scope: .live, namespace: "nas-a")
        XCTAssertEqual(remoteIDs, ["remote-1"])

        _ = try await database.synchronizeLocalPlaylists(
            using: service, scope: .live, namespace: "nas-a"
        )
        let deleteCount = await service.deleteCount()
        XCTAssertEqual(deleteCount, 2)
    }

    func testPermissionDenialKeepsLocalSongsAndCanRetryAfterPermissionGranted() async throws {
        let database = try makeDatabase()
        let playlist = try await database.createLocalPlaylist(
            named: "仅本机", songs: [song("1"), song("2")], scope: .live, namespace: "nas-a"
        )
        let service = PlaylistSyncService()
        await service.setPermissionDenied(true)
        do {
            _ = try await database.synchronizeLocalPlaylists(using: service, scope: .live, namespace: "nas-a")
            XCTFail("Expected permission denial")
        } catch SynologyError.playlistWritePermissionDenied {}
        let reopened = try makeDatabase()
        let localSongs = try await reopened.localPlaylistSongs(playlistID: playlist.id, scope: .live)
        XCTAssertEqual(localSongs.map(\.id), ["1", "2"])
        let remoteIDs = try await reopened.localPlaylistRemoteIDs(scope: .live, namespace: "nas-a")
        XCTAssertTrue(remoteIDs.isEmpty)
        await service.setPermissionDenied(false)
        _ = try await reopened.synchronizeLocalPlaylists(using: service, scope: .live, namespace: "nas-a")
        let uploaded = await service.lastSongIDs()
        XCTAssertEqual(uploaded, ["1", "2"])
    }

    func testInitialSongUploadFailurePersistsRemoteIdentityForRetry() async throws {
        let database = try makeDatabase()
        _ = try await database.createLocalPlaylist(
            named: "重试", songs: [song("1")], scope: .live, namespace: "nas-a"
        )
        let service = PlaylistSyncService()
        await service.failNextReplace()
        do {
            _ = try await database.synchronizeLocalPlaylists(using: service, scope: .live, namespace: "nas-a")
            XCTFail("Expected upload failure")
        } catch PlaylistSyncTestError.transient {}
        let reopened = try makeDatabase()
        _ = try await reopened.synchronizeLocalPlaylists(using: service, scope: .live, namespace: "nas-a")
        let creates = await service.createCount()
        let renames = await service.renameCount()
        let uploaded = await service.lastSongIDs()
        XCTAssertEqual(creates, 1)
        XCTAssertEqual(renames, 0)
        XCTAssertEqual(uploaded, ["1"])
    }

    func testDemoPlaylistsNeverSync() async throws {
        let database = try makeDatabase()
        _ = try await database.createLocalPlaylist(named: "演示", songs: [song("1")], scope: .demo)
        let service = PlaylistSyncService()
        let ids = try await database.synchronizeLocalPlaylists(
            using: service, scope: .demo, namespace: "nas-a"
        )
        XCTAssertTrue(ids.isEmpty)
        let createCount = await service.createCount()
        XCTAssertEqual(createCount, 0)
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
        XCTAssertEqual(unknown.unknownSafeArtist, Song.unknownArtistName)
        XCTAssertTrue(unknown.matchesArtist(named: Song.unknownArtistName))
        XCTAssertEqual(unknown.artistKey, Song.unknownArtistKey)

        let library = MusicLibrary(songs: [unknown], playlists: [])
        XCTAssertEqual(library.artists.first?.name, Song.unknownArtistName)
        XCTAssertEqual(library.artists.first?.id, Song.unknownArtistKey)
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

private enum PlaylistSyncTestError: Error {
    case transient
}

private actor PlaylistSyncService: MusicService {
    nonisolated let isDemo = false
    private var creations = 0
    private var permissionDenied = false
    private var renames = 0
    private var replacements = 0
    private var deletions = 0
    private var failReplace = false
    private var failDelete = false
    private var songsByID: [String: [String]] = [:]

    func fetchSongsPage(offset: Int, limit: Int) async throws -> SongPage {
        SongPage(songs: [], offset: offset, total: 0)
    }
    func fetchPlaylists() async throws -> [Playlist] { [] }
    func fetchPlaylistSongs(id: String) async throws -> [Song] { [] }
    func fetchLyrics(for song: Song) async throws -> Lyrics? { nil }
    func coverURL(for song: Song) async -> URL? { nil }
    func streamSource(for song: Song) async throws -> StreamSource {
        StreamSource(url: URL(fileURLWithPath: "/tmp/unused"))
    }

    func createPlaylist(named name: String, songIDs: [String]) async throws -> String {
        if permissionDenied { throw SynologyError.playlistWritePermissionDenied }
        creations += 1
        let id = "remote-\(creations)"
        songsByID[id] = songIDs
        return id
    }

    func updatePlaylistSongs(id: String, songIDs: [String]) async throws {
        replacements += 1
        if failReplace {
            failReplace = false
            throw PlaylistSyncTestError.transient
        }
        songsByID[id] = songIDs
    }

    func replacePlaylist(id: String, named name: String, songIDs: [String]) async throws {
        renames += 1
        replacements += 1
        if failReplace {
            failReplace = false
            throw PlaylistSyncTestError.transient
        }
        songsByID[id] = songIDs
    }

    func deletePlaylist(id: String) async throws {
        deletions += 1
        if failDelete {
            failDelete = false
            throw PlaylistSyncTestError.transient
        }
        songsByID.removeValue(forKey: id)
    }

    func setPermissionDenied(_ denied: Bool) { permissionDenied = denied }
    func renameCount() -> Int { renames }
    func failNextReplace() { failReplace = true }
    func failNextDelete() { failDelete = true }
    func createCount() -> Int { creations }
    func replaceCount() -> Int { replacements }
    func deleteCount() -> Int { deletions }
    func lastSongIDs() -> [String] { songsByID["remote-1"] ?? [] }
}

private struct LegacySnapshot: Codable {
    var favorites: [Song]
    var recent: [Song]
    var playCounts: [String: Int]
    var lastPlayedAt: Date?
}
