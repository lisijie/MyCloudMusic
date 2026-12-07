import Foundation
import SQLite3

public enum LibraryScope: String, Codable, Sendable {
    case live
    case demo
}

public enum MusicDatabaseError: LocalizedError {
    case open(String)
    case statement(String)
    case step(String)
    case filesystem(String)
    case notFound(String)

    public var errorDescription: String? {
        switch self {
        case .open(let message): return "无法打开本地 SQLite 数据库：\(message)"
        case .statement(let message): return "SQLite 语句错误：\(message)"
        case .step(let message): return "SQLite 执行错误：\(message)"
        case .filesystem(let message): return "本地存储错误：\(message)"
        case .notFound(let message): return message
        }
    }
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private final class SQLiteConnection {
    let handle: OpaquePointer

    init(path: String) throws {
        var database: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let result = sqlite3_open_v2(path, &database, flags, nil)
        guard result == SQLITE_OK, let database else {
            let message = database.map { String(cString: sqlite3_errmsg($0)) } ?? "SQLite 初始化失败"
            sqlite3_close_v2(database)
            throw MusicDatabaseError.open(message)
        }
        handle = database
        sqlite3_busy_timeout(database, 3_000)
    }

    deinit {
        sqlite3_close_v2(handle)
    }
}

private final class SQLiteStatement {
    private let database: OpaquePointer
    private let handle: OpaquePointer

    init(database: OpaquePointer, sql: String) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw MusicDatabaseError.statement(String(cString: sqlite3_errmsg(database)))
        }
        self.database = database
        self.handle = statement
    }

    deinit {
        sqlite3_finalize(handle)
    }

    func bind(_ index: Int32, _ value: String?) {
        if let value {
            sqlite3_bind_text(handle, index, value, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(handle, index)
        }
    }

    func bind(_ index: Int32, _ value: Int) {
        sqlite3_bind_int64(handle, index, sqlite3_int64(value))
    }

    func bind(_ index: Int32, _ value: Double) {
        sqlite3_bind_double(handle, index, value)
    }

    func bind(_ index: Int32, _ value: Date?) {
        if let value {
            bind(index, value.timeIntervalSince1970)
        } else {
            sqlite3_bind_null(handle, index)
        }
    }

    func bindNull(_ index: Int32) {
        sqlite3_bind_null(handle, index)
    }

    @discardableResult
    func step() throws -> Bool {
        let result = sqlite3_step(handle)
        if result == SQLITE_ROW { return true }
        if result == SQLITE_DONE { return false }
        throw MusicDatabaseError.step(String(cString: sqlite3_errmsg(database)))
    }

    func reset() {
        sqlite3_reset(handle)
        sqlite3_clear_bindings(handle)
    }

    func text(_ index: Int32) -> String {
        guard let pointer = sqlite3_column_text(handle, index) else { return "" }
        return String(cString: UnsafeRawPointer(pointer).assumingMemoryBound(to: CChar.self))
    }

    func textOrNil(_ index: Int32) -> String? {
        guard sqlite3_column_type(handle, index) != SQLITE_NULL else { return nil }
        let value = text(index)
        return value.isEmpty ? nil : value
    }

    func int(_ index: Int32) -> Int {
        Int(sqlite3_column_int64(handle, index))
    }

    func intOrNil(_ index: Int32) -> Int? {
        sqlite3_column_type(handle, index) == SQLITE_NULL ? nil : int(index)
    }

    func double(_ index: Int32) -> Double {
        sqlite3_column_double(handle, index)
    }

    func date(_ index: Int32) -> Date? {
        guard sqlite3_column_type(handle, index) != SQLITE_NULL else { return nil }
        return Date(timeIntervalSince1970: double(index))
    }
}

/// Local SQLite store for the music library, playlists, favourites and recent
/// plays. All metadata comes from Audio Station's song tags; if no artist tag
/// is available the UI falls back to "未知歌手".
public actor MusicDatabase {
    private let connection: SQLiteConnection
    private let databaseURL: URL?

    private static let songColumns = """
    s.id, s.title, s.artist, s.album, s.album_artist, s.duration, s.track_number,
    s.disc_number, s.year, s.genre, s.file_extension, s.bitrate, s.codec,
    s.rating, s.cover_id, s.local_asset_name, s.added_at, s.in_library,
    s.sort_order, s.updated_at
    """

    public init(directory: URL? = nil) throws {
        let directory = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SynoMusic", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw MusicDatabaseError.filesystem(error.localizedDescription)
        }
        try self.init(path: directory.appendingPathComponent("music.sqlite3").path, databaseURL: directory.appendingPathComponent("music.sqlite3"))
    }

    private init(path: String, databaseURL: URL?) throws {
        let connection: SQLiteConnection
        do {
            connection = try SQLiteConnection(path: path)
        } catch {
            // A corrupted database should not make the app unusable. Move it
            // aside and start with a fresh store.
            if path != ":memory:" {
                let backup = path + ".corrupt-\(Int(Date().timeIntervalSince1970))"
                try? FileManager.default.moveItem(atPath: path, toPath: backup)
            }
            connection = try SQLiteConnection(path: path)
        }
        self.connection = connection
        self.databaseURL = databaseURL
        try Self.setupSchema(on: connection)
    }

    public static func inMemory() -> MusicDatabase {
        do {
            return try MusicDatabase(path: ":memory:", databaseURL: nil)
        } catch {
            fatalError("SQLite 不可用：\(error.localizedDescription)")
        }
    }

    private static func setupSchema(on connection: SQLiteConnection) throws {
        try execute("PRAGMA foreign_keys = ON", on: connection)
        try execute("PRAGMA journal_mode = WAL", on: connection)
        try execute("PRAGMA synchronous = NORMAL", on: connection)
        try execute("""
        CREATE TABLE IF NOT EXISTS songs (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            album TEXT NOT NULL,
            album_artist TEXT NOT NULL,
            duration REAL NOT NULL,
            track_number INTEGER NOT NULL,
            disc_number INTEGER NOT NULL,
            year INTEGER,
            genre TEXT NOT NULL,
            file_extension TEXT NOT NULL,
            bitrate INTEGER NOT NULL,
            codec TEXT NOT NULL,
            rating INTEGER NOT NULL,
            cover_id TEXT,
            local_asset_name TEXT,
            added_at REAL,
            in_library INTEGER NOT NULL DEFAULT 0,
            sort_order INTEGER NOT NULL DEFAULT 0,
            updated_at REAL NOT NULL
        )
        """, on: connection)
        try execute("CREATE INDEX IF NOT EXISTS idx_songs_library ON songs(in_library, sort_order)", on: connection)
        try execute("CREATE INDEX IF NOT EXISTS idx_songs_artist ON songs(artist COLLATE NOCASE)", on: connection)
        try execute("""
        CREATE TABLE IF NOT EXISTS playlists (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            song_count INTEGER NOT NULL DEFAULT 0,
            kind TEXT NOT NULL,
            cover_song_id TEXT,
            updated_at REAL,
            in_library INTEGER NOT NULL DEFAULT 1
        )
        """, on: connection)
        try execute("""
        CREATE TABLE IF NOT EXISTS playlist_songs (
            playlist_id TEXT NOT NULL,
            song_id TEXT NOT NULL,
            position INTEGER NOT NULL,
            PRIMARY KEY (playlist_id, song_id)
        )
        """, on: connection)
        try execute("CREATE INDEX IF NOT EXISTS idx_playlist_songs ON playlist_songs(playlist_id, position)", on: connection)
        try execute("""
        CREATE TABLE IF NOT EXISTS local_playlists (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            scope TEXT NOT NULL,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        )
        """, on: connection)
        try execute("CREATE INDEX IF NOT EXISTS idx_local_playlists_scope ON local_playlists(scope, created_at DESC)", on: connection)
        try execute("""
        CREATE TABLE IF NOT EXISTS local_playlist_songs (
            playlist_id TEXT NOT NULL REFERENCES local_playlists(id) ON DELETE CASCADE,
            song_id TEXT NOT NULL,
            position INTEGER NOT NULL,
            PRIMARY KEY (playlist_id, song_id)
        )
        """, on: connection)
        try execute("CREATE INDEX IF NOT EXISTS idx_local_playlist_songs ON local_playlist_songs(playlist_id, position)", on: connection)
        try execute("""
        CREATE TABLE IF NOT EXISTS favorites (
            song_id TEXT NOT NULL,
            scope TEXT NOT NULL DEFAULT 'live',
            added_at REAL NOT NULL,
            PRIMARY KEY (song_id, scope)
        )
        """, on: connection)
        try execute("""
        CREATE TABLE IF NOT EXISTS recent_plays (
            song_id TEXT NOT NULL,
            scope TEXT NOT NULL DEFAULT 'live',
            played_at REAL NOT NULL,
            play_count INTEGER NOT NULL DEFAULT 1,
            PRIMARY KEY (song_id, scope)
        )
        """, on: connection)
        try execute("CREATE INDEX IF NOT EXISTS idx_recent_plays ON recent_plays(scope, played_at DESC)", on: connection)
        try execute("""
        CREATE TABLE IF NOT EXISTS app_meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        )
        """, on: connection)
        try execute("PRAGMA user_version = 2", on: connection)
    }

    // MARK: - Library

    public func loadLibrary() throws -> MusicLibrary? {
        let songs = try loadSongs(where: "s.in_library = 1", orderBy: "s.sort_order ASC, s.title COLLATE NOCASE ASC", parameters: [])
        let playlists = try loadPlaylists()
        guard !songs.isEmpty || !playlists.isEmpty || metaValue("library_synced_at") != nil else {
            return nil
        }
        let syncedAt = metaValue("library_synced_at").flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) ?? Date()
        return MusicLibrary(songs: songs, playlists: playlists, syncedAt: syncedAt)
    }

    public func saveLibrary(_ library: MusicLibrary) throws {
        try transaction {
            try execute("UPDATE songs SET in_library = 0 WHERE in_library = 1")
            try execute("UPDATE playlists SET in_library = 0 WHERE in_library = 1")

            let songStatement = try makeSongUpsertStatement()
            for (index, song) in library.songs.enumerated() {
                bindSong(song, to: songStatement, inLibrary: 1, sortOrder: index)
                try songStatement.step()
                songStatement.reset()
            }

            let playlistStatement = try makePlaylistUpsertStatement()
            for (index, playlist) in library.playlists.enumerated() {
                bindPlaylist(playlist, to: playlistStatement, inLibrary: 1)
                try playlistStatement.step()
                playlistStatement.reset()
                _ = index
            }

            try execute("DELETE FROM playlist_songs WHERE playlist_id NOT IN (SELECT id FROM playlists WHERE in_library = 1)")
            try setMeta("library_synced_at", String(library.syncedAt.timeIntervalSince1970))
        }
    }

    public func clearLibraryCache() throws {
        try transaction {
            try execute("UPDATE songs SET in_library = 0 WHERE in_library = 1")
            try execute("UPDATE playlists SET in_library = 0 WHERE in_library = 1")
            try execute("DELETE FROM playlist_songs")
            try execute("DELETE FROM app_meta WHERE key = 'library_synced_at'")
            try execute("""
                DELETE FROM songs
                WHERE in_library = 0
                  AND id NOT IN (SELECT song_id FROM favorites)
                  AND id NOT IN (SELECT song_id FROM recent_plays)
            """)
        }
    }

    // MARK: - Favourites

    public func favorites(scope: LibraryScope) throws -> [Song] {
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            SELECT \(Self.songColumns)
            FROM songs s
            JOIN favorites f ON f.song_id = s.id
            WHERE f.scope = ?
            ORDER BY f.added_at DESC
        """)
        statement.bind(1, scope.rawValue)
        return try readSongs(from: statement)
    }

    @discardableResult
    public func toggleFavorite(_ song: Song, scope: LibraryScope) throws -> Bool {
        var liked = false
        try transaction {
            let existing = try SQLiteStatement(database: connection.handle, sql: "SELECT 1 FROM favorites WHERE song_id = ? AND scope = ? LIMIT 1")
            existing.bind(1, song.id)
            existing.bind(2, scope.rawValue)
            let isFavorite = try existing.step()
            existing.reset()

            if isFavorite {
                let delete = try SQLiteStatement(database: connection.handle, sql: "DELETE FROM favorites WHERE song_id = ? AND scope = ?")
                delete.bind(1, song.id)
                delete.bind(2, scope.rawValue)
                try delete.step()
                liked = false
            } else {
                try upsertSong(song, inLibrary: nil, sortOrder: nil)
                let insert = try SQLiteStatement(database: connection.handle, sql: "INSERT INTO favorites (song_id, scope, added_at) VALUES (?, ?, ?)")
                insert.bind(1, song.id)
                insert.bind(2, scope.rawValue)
                insert.bind(3, Date())
                try insert.step()
                liked = true
            }
        }
        try pruneOrphanSongs()
        return liked
    }

    // MARK: - Recent plays

    public func recent(limit: Int = 30, scope: LibraryScope) throws -> [Song] {
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            SELECT \(Self.songColumns)
            FROM songs s
            JOIN recent_plays r ON r.song_id = s.id
            WHERE r.scope = ?
            ORDER BY r.played_at DESC
            LIMIT ?
        """)
        statement.bind(1, scope.rawValue)
        statement.bind(2, max(1, limit))
        return try readSongs(from: statement)
    }

    public func recordPlay(_ song: Song, scope: LibraryScope) throws {
        try transaction {
            try upsertSong(song, inLibrary: nil, sortOrder: nil)
            let statement = try SQLiteStatement(database: connection.handle, sql: """
                INSERT INTO recent_plays (song_id, scope, played_at, play_count)
                VALUES (?, ?, ?, 1)
                ON CONFLICT(song_id, scope) DO UPDATE SET
                    played_at = excluded.played_at,
                    play_count = recent_plays.play_count + 1
            """)
            statement.bind(1, song.id)
            statement.bind(2, scope.rawValue)
            statement.bind(3, Date())
            try statement.step()
        }
    }

    public func clearRecent(scope: LibraryScope) throws {
        let statement = try SQLiteStatement(database: connection.handle, sql: "DELETE FROM recent_plays WHERE scope = ?")
        statement.bind(1, scope.rawValue)
        try statement.step()
        try pruneOrphanSongs()
    }

    // MARK: - Playlist detail cache

    public func savePlaylistSongs(playlistID: String, songs: [Song]) throws {
        try transaction {
            let insert = try SQLiteStatement(database: connection.handle, sql: """
                INSERT INTO playlist_songs (playlist_id, song_id, position)
                VALUES (?, ?, ?)
            """)
            try execute("DELETE FROM playlist_songs WHERE playlist_id = ?", parameters: [playlistID])
            for (index, song) in songs.enumerated() {
                try upsertSong(song, inLibrary: nil, sortOrder: nil)
                insert.bind(1, playlistID)
                insert.bind(2, song.id)
                insert.bind(3, index)
                try insert.step()
                insert.reset()
            }
            let count = try SQLiteStatement(database: connection.handle, sql: "UPDATE playlists SET song_count = ? WHERE id = ?")
            count.bind(1, songs.count)
            count.bind(2, playlistID)
            try count.step()
        }
    }

    public func playlistSongs(playlistID: String) throws -> [Song] {
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            SELECT \(Self.songColumns)
            FROM songs s
            JOIN playlist_songs ps ON ps.song_id = s.id
            WHERE ps.playlist_id = ?
            ORDER BY ps.position ASC
        """)
        statement.bind(1, playlistID)
        return try readSongs(from: statement)
    }

    // MARK: - Device playlists

    public func localPlaylists(scope: LibraryScope) throws -> [Playlist] {
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            SELECT
                p.id,
                p.name,
                p.created_at,
                p.updated_at,
                (
                    SELECT COUNT(*)
                    FROM local_playlist_songs count_songs
                    WHERE count_songs.playlist_id = p.id
                ),
                (
                    SELECT first_song.song_id
                    FROM local_playlist_songs first_song
                    WHERE first_song.playlist_id = p.id
                    ORDER BY first_song.position ASC
                    LIMIT 1
                )
            FROM local_playlists p
            WHERE p.scope = ?
            ORDER BY p.created_at DESC
        """)
        statement.bind(1, scope.rawValue)

        var playlists: [Playlist] = []
        while try statement.step() {
            playlists.append(Playlist(
                id: statement.text(0),
                name: statement.text(1),
                songCount: statement.int(4),
                kind: .local,
                coverSongID: statement.textOrNil(5),
                updatedAt: statement.date(3) ?? statement.date(2)
            ))
        }
        return playlists
    }

    public func createLocalPlaylist(named name: String, scope: LibraryScope) throws -> Playlist {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            throw MusicDatabaseError.notFound("歌单名称不能为空")
        }

        let now = Date()
        let playlist = Playlist(
            id: "local-\(UUID().uuidString.lowercased())",
            name: cleanName,
            songCount: 0,
            kind: .local,
            updatedAt: now
        )
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            INSERT INTO local_playlists (id, name, scope, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?)
        """)
        statement.bind(1, playlist.id)
        statement.bind(2, cleanName)
        statement.bind(3, scope.rawValue)
        statement.bind(4, now)
        statement.bind(5, now)
        try statement.step()
        return playlist
    }

    public func renameLocalPlaylist(id: String, name: String, scope: LibraryScope) throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            throw MusicDatabaseError.notFound("歌单名称不能为空")
        }
        guard try localPlaylistExists(id: id, scope: scope) else {
            throw MusicDatabaseError.notFound("歌单不存在或已被删除")
        }

        let statement = try SQLiteStatement(database: connection.handle, sql: """
            UPDATE local_playlists
            SET name = ?, updated_at = ?
            WHERE id = ? AND scope = ?
        """)
        statement.bind(1, cleanName)
        statement.bind(2, Date())
        statement.bind(3, id)
        statement.bind(4, scope.rawValue)
        try statement.step()
    }

    public func deleteLocalPlaylist(id: String, scope: LibraryScope) throws {
        guard try localPlaylistExists(id: id, scope: scope) else {
            throw MusicDatabaseError.notFound("歌单不存在或已被删除")
        }

        let statement = try SQLiteStatement(database: connection.handle, sql: """
            DELETE FROM local_playlists
            WHERE id = ? AND scope = ?
        """)
        statement.bind(1, id)
        statement.bind(2, scope.rawValue)
        try statement.step()
        try pruneOrphanSongs()
    }

    @discardableResult
    public func addSong(
        _ song: Song,
        toLocalPlaylist playlistID: String,
        scope: LibraryScope
    ) throws -> Bool {
        guard try localPlaylistExists(id: playlistID, scope: scope) else {
            throw MusicDatabaseError.notFound("歌单不存在或已被删除")
        }

        let existing = try SQLiteStatement(database: connection.handle, sql: """
            SELECT 1
            FROM local_playlist_songs
            WHERE playlist_id = ? AND song_id = ?
            LIMIT 1
        """)
        existing.bind(1, playlistID)
        existing.bind(2, song.id)
        guard try !existing.step() else { return false }

        try transaction {
            try upsertSong(song, inLibrary: nil, sortOrder: nil)
            let position = try SQLiteStatement(database: connection.handle, sql: """
                SELECT COALESCE(MAX(position), -1) + 1
                FROM local_playlist_songs
                WHERE playlist_id = ?
            """)
            position.bind(1, playlistID)
            _ = try position.step()
            let nextPosition = position.int(0)

            let insert = try SQLiteStatement(database: connection.handle, sql: """
                INSERT INTO local_playlist_songs (playlist_id, song_id, position)
                VALUES (?, ?, ?)
            """)
            insert.bind(1, playlistID)
            insert.bind(2, song.id)
            insert.bind(3, nextPosition)
            try insert.step()
            try touchLocalPlaylist(playlistID)
        }
        return true
    }

    @discardableResult
    public func removeSong(
        _ song: Song,
        fromLocalPlaylist playlistID: String,
        scope: LibraryScope
    ) throws -> Bool {
        guard try localPlaylistExists(id: playlistID, scope: scope) else {
            throw MusicDatabaseError.notFound("歌单不存在或已被删除")
        }

        let existing = try SQLiteStatement(database: connection.handle, sql: """
            SELECT 1
            FROM local_playlist_songs
            WHERE playlist_id = ? AND song_id = ?
            LIMIT 1
        """)
        existing.bind(1, playlistID)
        existing.bind(2, song.id)
        guard try existing.step() else { return false }

        try transaction {
            let delete = try SQLiteStatement(database: connection.handle, sql: """
                DELETE FROM local_playlist_songs
                WHERE playlist_id = ? AND song_id = ?
            """)
            delete.bind(1, playlistID)
            delete.bind(2, song.id)
            try delete.step()
            try touchLocalPlaylist(playlistID)
        }
        try pruneOrphanSongs()
        return true
    }

    public func localPlaylistSongs(playlistID: String, scope: LibraryScope) throws -> [Song] {
        guard try localPlaylistExists(id: playlistID, scope: scope) else {
            throw MusicDatabaseError.notFound("歌单不存在或已被删除")
        }
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            SELECT \(Self.songColumns)
            FROM songs s
            JOIN local_playlist_songs ps ON ps.song_id = s.id
            JOIN local_playlists p ON p.id = ps.playlist_id
            WHERE ps.playlist_id = ? AND p.scope = ?
            ORDER BY ps.position ASC
        """)
        statement.bind(1, playlistID)
        statement.bind(2, scope.rawValue)
        return try readSongs(from: statement)
    }

    public func clearLocalPlaylists(scope: LibraryScope) throws {
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            DELETE FROM local_playlists WHERE scope = ?
        """)
        statement.bind(1, scope.rawValue)
        try statement.step()
        try pruneOrphanSongs()
    }

    // MARK: - Reset / migration

    public func demoSeedCompleted() -> Bool {
        metaValue("demo_seed_completed") == "1"
    }

    public func markDemoSeedCompleted() throws {
        try setMeta("demo_seed_completed", "1")
    }

    public func reset() throws {
        try transaction {
            try execute("DELETE FROM favorites")
            try execute("DELETE FROM recent_plays")
            try execute("DELETE FROM local_playlist_songs")
            try execute("DELETE FROM local_playlists")
            try execute("DELETE FROM playlist_songs")
            try execute("DELETE FROM playlists")
            try execute("DELETE FROM songs")
            try execute("DELETE FROM app_meta")
        }
        removeLegacyFiles()
    }

    public func migrateLegacyJSONIfNeeded() throws {
        guard metaValue("legacy_json_migrated") == nil else { return }
        guard let directory = databaseURL?.deletingLastPathComponent() else {
            try setMeta("legacy_json_migrated", "1")
            return
        }
        let favoritesURL = directory.appendingPathComponent("user-library.json")
        let libraryURL = directory.appendingPathComponent("library-cache.json")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let data = try? Data(contentsOf: libraryURL),
           let cached = try? decoder.decode(MusicLibrary.self, from: data) {
            try saveLibrary(cached)
        }

        if let data = try? Data(contentsOf: favoritesURL),
           let legacy = try? decoder.decode(LegacyUserLibrary.self, from: data) {
            let now = Date()
            // Demo songs seeded by older builds used the same JSON store as
            // live favourites. Keep them out of the live library during the
            // migration; demo data has its own scope in SQLite.
            let legacyFavorites = legacy.favorites.filter { !$0.id.hasPrefix("demo-") }
            let legacyRecent = legacy.recent.filter { !$0.id.hasPrefix("demo-") }
            for (index, song) in legacyFavorites.enumerated().reversed() {
                try insertLegacyFavorite(song, addedAt: now.addingTimeInterval(-Double(index)))
            }
            let base = legacy.lastPlayedAt ?? now
            for (index, song) in legacyRecent.enumerated() {
                try insertLegacyRecent(
                    song,
                    playedAt: base.addingTimeInterval(-Double(index)),
                    playCount: legacy.playCounts[song.id] ?? 1
                )
            }
        }

        try setMeta("legacy_json_migrated", "1")
        moveToMigrated(favoritesURL)
        moveToMigrated(libraryURL)
    }

    // MARK: - Song helpers

    private func makeSongUpsertStatement() throws -> SQLiteStatement {
        try SQLiteStatement(database: connection.handle, sql: """
            INSERT INTO songs (
                id, title, artist, album, album_artist, duration, track_number,
                disc_number, year, genre, file_extension, bitrate, codec, rating,
                cover_id, local_asset_name, added_at, in_library, sort_order, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                title = excluded.title,
                artist = excluded.artist,
                album = excluded.album,
                album_artist = excluded.album_artist,
                duration = excluded.duration,
                track_number = excluded.track_number,
                disc_number = excluded.disc_number,
                year = excluded.year,
                genre = excluded.genre,
                file_extension = excluded.file_extension,
                bitrate = excluded.bitrate,
                codec = excluded.codec,
                rating = excluded.rating,
                cover_id = excluded.cover_id,
                local_asset_name = excluded.local_asset_name,
                added_at = excluded.added_at,
                sort_order = CASE WHEN excluded.in_library = 1 THEN excluded.sort_order ELSE songs.sort_order END,
                in_library = MAX(songs.in_library, excluded.in_library),
                updated_at = excluded.updated_at
        """)
    }

    private func bindSong(_ song: Song, to statement: SQLiteStatement, inLibrary: Int, sortOrder: Int) {
        statement.bind(1, song.id)
        statement.bind(2, song.title)
        statement.bind(3, song.artist)
        statement.bind(4, song.album)
        statement.bind(5, song.albumArtist)
        statement.bind(6, song.duration)
        statement.bind(7, song.trackNumber)
        statement.bind(8, song.discNumber)
        if let year = song.year { statement.bind(9, year) } else { statement.bindNull(9) }
        statement.bind(10, song.genre)
        statement.bind(11, song.fileExtension)
        statement.bind(12, song.bitrate)
        statement.bind(13, song.codec)
        statement.bind(14, song.rating)
        statement.bind(15, song.coverID)
        statement.bind(16, song.localAssetName)
        statement.bind(17, song.addedAt)
        statement.bind(18, inLibrary)
        statement.bind(19, sortOrder)
        statement.bind(20, Date())
    }

    private func upsertSong(_ song: Song, inLibrary: Int?, sortOrder: Int?) throws {
        let statement = try makeSongUpsertStatement()
        // Keep the existing library flags when this upsert comes from a
        // favourite/recent write rather than a full library sync.
        statement.bind(1, song.id)
        statement.bind(2, song.title)
        statement.bind(3, song.artist)
        statement.bind(4, song.album)
        statement.bind(5, song.albumArtist)
        statement.bind(6, song.duration)
        statement.bind(7, song.trackNumber)
        statement.bind(8, song.discNumber)
        if let year = song.year { statement.bind(9, year) } else { statement.bindNull(9) }
        statement.bind(10, song.genre)
        statement.bind(11, song.fileExtension)
        statement.bind(12, song.bitrate)
        statement.bind(13, song.codec)
        statement.bind(14, song.rating)
        statement.bind(15, song.coverID)
        statement.bind(16, song.localAssetName)
        statement.bind(17, song.addedAt)
        if let inLibrary {
            statement.bind(18, inLibrary)
        } else {
            // MAX(existing, 0) preserves an existing library membership.
            statement.bind(18, 0)
        }
        statement.bind(19, sortOrder ?? 0)
        statement.bind(20, Date())
        try statement.step()
    }

    private func loadSongs(where clause: String, orderBy: String, parameters: [String]) throws -> [Song] {
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            SELECT \(Self.songColumns) FROM songs s
            WHERE \(clause)
            ORDER BY \(orderBy)
        """)
        for (index, value) in parameters.enumerated() {
            statement.bind(Int32(index + 1), value)
        }
        return try readSongs(from: statement)
    }

    private func readSongs(from statement: SQLiteStatement) throws -> [Song] {
        var songs: [Song] = []
        while try statement.step() {
            songs.append(Song(
                id: statement.text(0),
                title: statement.text(1),
                artist: statement.text(2),
                album: statement.text(3),
                albumArtist: statement.text(4),
                duration: statement.double(5),
                trackNumber: statement.int(6),
                discNumber: statement.int(7),
                year: statement.intOrNil(8),
                genre: statement.text(9),
                fileExtension: statement.text(10),
                bitrate: statement.int(11),
                codec: statement.text(12),
                rating: statement.int(13),
                coverID: statement.textOrNil(14),
                localAssetName: statement.textOrNil(15),
                addedAt: statement.date(16)
            ))
        }
        return songs
    }

    private func makePlaylistUpsertStatement() throws -> SQLiteStatement {
        try SQLiteStatement(database: connection.handle, sql: """
            INSERT INTO playlists (id, name, song_count, kind, cover_song_id, updated_at, in_library)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                name = excluded.name,
                song_count = excluded.song_count,
                kind = excluded.kind,
                cover_song_id = excluded.cover_song_id,
                updated_at = excluded.updated_at,
                in_library = excluded.in_library
        """)
    }

    private func bindPlaylist(_ playlist: Playlist, to statement: SQLiteStatement, inLibrary: Int) {
        statement.bind(1, playlist.id)
        statement.bind(2, playlist.name)
        statement.bind(3, playlist.songCount)
        statement.bind(4, playlist.kind.rawValue)
        statement.bind(5, playlist.coverSongID)
        statement.bind(6, playlist.updatedAt)
        statement.bind(7, inLibrary)
    }

    private func loadPlaylists() throws -> [Playlist] {
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            SELECT id, name, song_count, kind, cover_song_id, updated_at
            FROM playlists
            WHERE in_library = 1
            ORDER BY name COLLATE NOCASE ASC
        """)
        var playlists: [Playlist] = []
        while try statement.step() {
            playlists.append(Playlist(
                id: statement.text(0),
                name: statement.text(1),
                songCount: statement.int(2),
                kind: Playlist.Kind(rawValue: statement.text(3)) ?? .normal,
                coverSongID: statement.textOrNil(4),
                updatedAt: statement.date(5)
            ))
        }
        return playlists
    }

    private func localPlaylistExists(id: String, scope: LibraryScope) throws -> Bool {
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            SELECT 1
            FROM local_playlists
            WHERE id = ? AND scope = ?
            LIMIT 1
        """)
        statement.bind(1, id)
        statement.bind(2, scope.rawValue)
        return try statement.step()
    }

    private func touchLocalPlaylist(_ id: String) throws {
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            UPDATE local_playlists SET updated_at = ? WHERE id = ?
        """)
        statement.bind(1, Date())
        statement.bind(2, id)
        try statement.step()
    }

    private func pruneOrphanSongs() throws {
        try execute("""
            DELETE FROM songs
            WHERE in_library = 0
              AND id NOT IN (SELECT song_id FROM favorites)
              AND id NOT IN (SELECT song_id FROM recent_plays)
              AND id NOT IN (SELECT song_id FROM playlist_songs)
              AND id NOT IN (SELECT song_id FROM local_playlist_songs)
        """)
    }

    // MARK: - Legacy import

    private func insertLegacyFavorite(_ song: Song, addedAt: Date) throws {
        try upsertSong(song, inLibrary: nil, sortOrder: nil)
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            INSERT INTO favorites (song_id, scope, added_at) VALUES (?, ?, ?)
            ON CONFLICT(song_id, scope) DO UPDATE SET added_at = excluded.added_at
        """)
        statement.bind(1, song.id)
        statement.bind(2, LibraryScope.live.rawValue)
        statement.bind(3, addedAt)
        try statement.step()
    }

    private func insertLegacyRecent(_ song: Song, playedAt: Date, playCount: Int) throws {
        try upsertSong(song, inLibrary: nil, sortOrder: nil)
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            INSERT INTO recent_plays (song_id, scope, played_at, play_count) VALUES (?, ?, ?, ?)
            ON CONFLICT(song_id, scope) DO UPDATE SET
                played_at = excluded.played_at,
                play_count = MAX(recent_plays.play_count, excluded.play_count)
        """)
        statement.bind(1, song.id)
        statement.bind(2, LibraryScope.live.rawValue)
        statement.bind(3, playedAt)
        statement.bind(4, max(1, playCount))
        try statement.step()
    }

    private func moveToMigrated(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let destination = url.appendingPathExtension("migrated")
        try? FileManager.default.removeItem(at: destination)
        try? FileManager.default.moveItem(at: url, to: destination)
    }

    private func removeLegacyFiles() {
        guard let directory = databaseURL?.deletingLastPathComponent() else { return }
        for name in ["user-library.json", "library-cache.json",
                     "user-library.json.migrated", "library-cache.json.migrated"] {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    // MARK: - Meta

    private func metaValue(_ key: String) -> String? {
        guard let statement = try? SQLiteStatement(database: connection.handle, sql: "SELECT value FROM app_meta WHERE key = ?") else { return nil }
        statement.bind(1, key)
        guard (try? statement.step()) == true else { return nil }
        return statement.text(0)
    }

    private func setMeta(_ key: String, _ value: String) throws {
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            INSERT INTO app_meta (key, value) VALUES (?, ?)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value
        """)
        statement.bind(1, key)
        statement.bind(2, value)
        try statement.step()
    }

    // MARK: - SQL plumbing

    private func execute(_ sql: String, parameters: [String] = []) throws {
        let statement = try SQLiteStatement(database: connection.handle, sql: sql)
        for (index, value) in parameters.enumerated() {
            statement.bind(Int32(index + 1), value)
        }
        try statement.step()
    }

    private func transaction(_ body: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try body()
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    private static func execute(_ sql: String, on connection: SQLiteConnection) throws {
        var errorPointer: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(connection.handle, sql, nil, nil, &errorPointer)
        if result != SQLITE_OK {
            let message = errorPointer.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(connection.handle))
            sqlite3_free(errorPointer)
            throw MusicDatabaseError.step(message)
        }
    }
}

private struct LegacyUserLibrary: Codable {
    var favorites: [Song]
    var recent: [Song]
    var playCounts: [String: Int]
    var lastPlayedAt: Date?
}
