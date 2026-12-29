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
        case .open(let message): return String(localized: "Unable to open the local SQLite database: \(message)", bundle: .module, locale: AppLocalization.locale(for: .module))
        case .statement(let message): return String(localized: "SQLite statement error: \(message)", bundle: .module, locale: AppLocalization.locale(for: .module))
        case .step(let message): return String(localized: "SQLite execution error: \(message)", bundle: .module, locale: AppLocalization.locale(for: .module))
        case .filesystem(let message): return String(localized: "Local storage error: \(message)", bundle: .module, locale: AppLocalization.locale(for: .module))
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
            let message = database.map { String(cString: sqlite3_errmsg($0)) } ?? String(localized: "SQLite initialization failed", bundle: .module, locale: AppLocalization.locale(for: .module))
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
    private var playlistSyncTask: Task<Set<String>, Error>?
    private var playlistSyncGeneration: UInt = 0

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
            fatalError(String(localized: "SQLite unavailable: \(error.localizedDescription)", bundle: .module, locale: AppLocalization.locale(for: .module)))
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
            owner_namespace TEXT,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        )
        """, on: connection)
        try addColumnIfNeeded(
            "owner_namespace", definition: "owner_namespace TEXT",
            to: "local_playlists", on: connection
        )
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
        CREATE TABLE IF NOT EXISTS local_playlist_sync (
            local_playlist_id TEXT NOT NULL,
            namespace TEXT NOT NULL,
            scope TEXT NOT NULL DEFAULT 'live',
            remote_playlist_id TEXT NOT NULL,
            synced_name TEXT,
            synced_at REAL,
            deletion_state INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (local_playlist_id, namespace)
        )
        """, on: connection)
        try execute("CREATE INDEX IF NOT EXISTS idx_local_playlist_sync_namespace ON local_playlist_sync(namespace, remote_playlist_id)", on: connection)
        try addColumnIfNeeded(
            "scope", definition: "scope TEXT NOT NULL DEFAULT 'live'",
            to: "local_playlist_sync", on: connection
        )
        try addColumnIfNeeded(
            "synced_name", definition: "synced_name TEXT",
            to: "local_playlist_sync", on: connection
        )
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
        for definition in ["first_played_at REAL", "total_seconds REAL NOT NULL DEFAULT 0",
                           "skip_count INTEGER NOT NULL DEFAULT 0", "score REAL"] {
            try addColumnIfNeeded(String(definition.prefix { $0 != " " }), definition: definition,
                                  to: "recent_plays", on: connection)
        }
        try execute("""
        CREATE TABLE IF NOT EXISTS play_events (
            id TEXT PRIMARY KEY, scope TEXT NOT NULL, song_id TEXT NOT NULL,
            started_at REAL NOT NULL, played_seconds REAL NOT NULL, duration REAL NOT NULL,
            source_type TEXT NOT NULL, source_id TEXT, is_repeat INTEGER NOT NULL,
            is_skipped INTEGER NOT NULL, finished INTEGER NOT NULL
        )
        """, on: connection)
        try execute("CREATE INDEX IF NOT EXISTS idx_events_time ON play_events(scope, started_at DESC)", on: connection)
        try execute("CREATE INDEX IF NOT EXISTS idx_events_song ON play_events(scope, song_id, started_at DESC)", on: connection)
        try execute("""
        CREATE TABLE IF NOT EXISTS app_meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        )
        """, on: connection)
        try execute("PRAGMA user_version = 3", on: connection)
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

    public func saveLibrary(
        _ library: MusicLibrary,
        playlistRepairSource: (namespace: String, indexedSongs: [Song])? = nil
    ) throws {
        try transaction {
            try execute("UPDATE songs SET in_library = 0 WHERE in_library = 1")
            try execute("UPDATE playlists SET in_library = 0 WHERE in_library = 1")

            let songStatement = try makeSongUpsertStatement()
            for (index, song) in library.songs.enumerated() {
                bindSong(song, to: songStatement, inLibrary: 1, sortOrder: index)
                try songStatement.step()
                songStatement.reset()
            }

            if let playlistRepairSource {
                try repairLocalPlaylistReferences(
                    using: playlistRepairSource.indexedSongs, namespace: playlistRepairSource.namespace
                )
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

    private struct TrackMetadata: Hashable {
        let title: String
        let artist: String
        let album: String
        let albumArtist: String
        let duration: TimeInterval
        let track: Int
        let disc: Int
        let year: Int?
        let fileExtension: String

        init?(_ song: Song) {
            guard !song.title.isEmpty, !song.artist.isEmpty, !song.album.isEmpty,
                  song.duration.isFinite, song.duration > 0 else { return nil }
            title = song.title
            artist = song.artist
            album = song.album
            albumArtist = song.albumArtist
            duration = song.duration
            track = song.trackNumber
            disc = song.discNumber
            year = song.year
            fileExtension = song.fileExtension
        }
    }

    private func repairLocalPlaylistReferences(using songs: [Song], namespace: String) throws {
        let libraryIDs = Set(songs.map(\.id))
        let candidates = Dictionary(grouping: songs.compactMap { song in
            TrackMetadata(song).map { (metadata: $0, song: song) }
        }, by: \.metadata)
        let playlists = try localPlaylistSyncSnapshots(scope: .live, namespace: namespace)
        for playlist in playlists {
            let tracks = try localPlaylistSongs(playlistID: playlist.localID, scope: .live)
            let existingIDs = Set(playlist.songIDs)
            let replacements = tracks.compactMap { track -> (old: String, new: Song)? in
                guard !libraryIDs.contains(track.id), let metadata = TrackMetadata(track),
                      let matches = candidates[metadata], matches.count == 1,
                      let match = matches.first, !existingIDs.contains(match.song.id) else { return nil }
                return (track.id, match.song)
            }
            let byTarget = Dictionary(grouping: replacements, by: \.new.id)
            var changed = false
            for replacement in replacements where byTarget[replacement.new.id]?.count == 1 {
                try upsertSong(replacement.new, inLibrary: nil, sortOrder: nil)
                try execute("""
                    UPDATE local_playlist_songs SET song_id = ?
                    WHERE playlist_id = ? AND song_id = ?
                    """, parameters: [replacement.new.id, playlist.localID, replacement.old])
                changed = true
            }
            if changed { try touchLocalPlaylist(playlist.localID) }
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

    public func listeningDay(scope: LibraryScope, date: Date, calendar: Calendar = .current) throws -> [ListeningProfile.Play] {
        guard let day = calendar.dateInterval(of: .day, for: date) else { return [] }
        let query = try SQLiteStatement(database: connection.handle, sql: """
            SELECT e.id, e.started_at, s.title, s.artist, s.album_artist, e.played_seconds
            FROM play_events e JOIN songs s ON s.id = e.song_id
            WHERE e.scope = ? AND e.started_at >= ? AND e.started_at < ?
            ORDER BY e.started_at DESC
        """)
        query.bind(1, scope.rawValue)
        query.bind(2, day.start)
        query.bind(3, day.end)
        var result = [ListeningProfile.Play]()
        while try query.step() {
            guard let date = query.date(1) else { continue }
            let artist = query.text(3)
            result.append(.init(id: query.text(0), date: date, title: query.text(2),
                                artist: artist.isEmpty ? query.text(4) : artist, seconds: query.double(5)))
        }
        return result
    }

    public func listeningProfile(scope: LibraryScope, period: ListeningPeriod, songs: [Song],
                                 now: Date = Date(), calendar: Calendar = .current) throws -> ListeningProfile {
        let start = period.start(at: now, calendar: calendar)
        let totals = start == nil ? """
            SELECT song_id, play_count, total_seconds FROM recent_plays WHERE scope = ?
            """ : """
            SELECT song_id, COUNT(*), SUM(played_seconds) FROM play_events
            WHERE scope = ? AND started_at >= ? AND started_at <= ? GROUP BY song_id
            """
        let query = try SQLiteStatement(database: connection.handle, sql: """
            WITH totals(song_id, plays, seconds) AS (\(totals))
            SELECT s.id, s.title, s.artist, s.album, s.album_artist, t.plays, t.seconds
            FROM totals t JOIN songs s ON s.id = t.song_id
        """)
        query.bind(1, scope.rawValue)
        if let start {
            query.bind(2, start)
            query.bind(3, now)
        }
        var rows = [(Song, Int, Double)]()
        while try query.step() {
            let song = Song(id: query.text(0), title: query.text(1), artist: query.text(2),
                            album: query.text(3), albumArtist: query.text(4))
            rows.append((song, query.int(5), query.double(6)))
        }
        var result = ListeningProfile(rows: rows, library: Set(songs.map(\.id)))
        let events = try SQLiteStatement(database: connection.handle, sql: """
            SELECT started_at, played_seconds FROM play_events
            WHERE scope = ? AND started_at >= ? AND started_at <= ?
        """)
        events.bind(1, scope.rawValue)
        let first = calendar.date(byAdding: .day, value: -34, to: calendar.startOfDay(for: now)) ?? now
        events.bind(2, first)
        events.bind(3, now)
        while try events.step() {
            if let date = events.date(0) {
                result.days[calendar.startOfDay(for: date), default: 0] += events.double(1)
            }
        }
        return result
    }

    public func homeListening(scope: LibraryScope) throws -> HomeListening {
        var result = HomeListening()
        let now = Date()
        let plays = try SQLiteStatement(database: connection.handle, sql: """
            SELECT s.id, s.artist, s.album, s.album_artist, COALESCE(r.score, r.play_count), r.played_at, r.play_count
            FROM recent_plays r JOIN songs s ON s.id = r.song_id
            WHERE r.scope = ?
        """)
        plays.bind(1, scope.rawValue)
        while try plays.step() {
            guard let date = plays.date(5) else { continue }
            let song = Song(id: plays.text(0), title: "", artist: plays.text(1),
                            album: plays.text(2), albumArtist: plays.text(3))
            result.add(song, count: plays.double(4), lastPlayed: date, now: now, plays: plays.int(6))
        }
        let members = try SQLiteStatement(database: connection.handle, sql: """
            SELECT ps.playlist_id, ps.song_id FROM local_playlist_songs ps
            JOIN local_playlists p ON p.id = ps.playlist_id
            JOIN recent_plays r ON r.song_id = ps.song_id AND r.scope = p.scope
            WHERE p.scope = ?
            UNION
            SELECT ps.playlist_id, ps.song_id FROM playlist_songs ps
            JOIN recent_plays r ON r.song_id = ps.song_id
            WHERE r.scope = ? AND r.scope = 'live'
        """)
        members.bind(1, scope.rawValue)
        members.bind(2, scope.rawValue)
        while try members.step() {
            result.include(songID: members.text(1), inPlaylist: members.text(0))
        }
        return result
    }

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

    /// The instant of the most recent play in a scope, or nil when nothing has
    /// been played there yet.
    public func lastPlayedAt(scope: LibraryScope) throws -> Date? {
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            SELECT MAX(played_at) FROM recent_plays WHERE scope = ?
        """)
        statement.bind(1, scope.rawValue)
        guard try statement.step() else { return nil }
        return statement.date(0)
    }

    public func recordPlay(_ song: Song, scope: LibraryScope) throws {
        var event = PlayEvent(song: song, origin: PlayOrigin(.library), startedAt: Date(),
                              isRepeat: false, duration: song.duration)
        event.finished = true
        try savePlay(event, scope: scope)
    }

    // A checkpoint contains cumulative listening time for one play. Only credit the delta.
    @discardableResult
    public func savePlay(_ event: PlayEvent, scope: LibraryScope) throws -> Bool {
        let song = event.song
        var inserted = false
        try transaction {
            let previous = try SQLiteStatement(database: connection.handle, sql: """
                SELECT played_seconds, finished FROM play_events WHERE id = ? AND scope = ? AND song_id = ?
            """)
            previous.bind(1, event.id.uuidString)
            previous.bind(2, scope.rawValue)
            previous.bind(3, song.id)
            inserted = try !previous.step()
            let prior = inserted ? 0 : previous.double(0)
            guard inserted || (previous.int(1) == 0 && event.playedSeconds >= prior) else { return }
            if inserted { try upsertSong(song, inLibrary: nil, sortOrder: nil) }
            let skipped = event.finished && event.skipped ? 1 : 0
            let detail = try SQLiteStatement(database: connection.handle, sql: """
                INSERT INTO play_events (id, scope, song_id, started_at, played_seconds, duration,
                    source_type, source_id, is_repeat, is_skipped, finished)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET played_seconds = excluded.played_seconds,
                    duration = excluded.duration, is_skipped = excluded.is_skipped, finished = excluded.finished
                WHERE scope = excluded.scope AND song_id = excluded.song_id
            """)
            detail.bind(1, event.id.uuidString)
            detail.bind(2, scope.rawValue)
            detail.bind(3, song.id)
            detail.bind(4, event.startedAt)
            detail.bind(5, event.playedSeconds)
            detail.bind(6, event.duration)
            detail.bind(7, event.origin.kind.rawValue)
            detail.bind(8, event.origin.id)
            detail.bind(9, event.isRepeat ? 1 : 0)
            detail.bind(10, skipped)
            detail.bind(11, event.finished ? 1 : 0)
            try detail.step()
            guard sqlite3_changes(connection.handle) == 1 else { return }
            if !inserted {
                let update = try SQLiteStatement(database: connection.handle, sql: """
                    UPDATE recent_plays SET total_seconds = total_seconds + ?, skip_count = skip_count + ?
                    WHERE song_id = ? AND scope = ?
                """)
                update.bind(1, event.playedSeconds - prior)
                update.bind(2, skipped)
                update.bind(3, song.id)
                update.bind(4, scope.rawValue)
                try update.step()
                return
            }
            let stats = try SQLiteStatement(database: connection.handle, sql: """
                SELECT played_at, COALESCE(score, play_count) FROM recent_plays WHERE song_id = ? AND scope = ?
            """)
            stats.bind(1, song.id)
            stats.bind(2, scope.rawValue)
            var score = 1.0
            if try stats.step(), let last = stats.date(0) {
                let latest = max(last, event.startedAt)
                score = HomeListening.decay(stats.double(1), from: last, to: latest)
                    + HomeListening.decay(1, from: event.startedAt, to: latest)
            }
            let statement = try SQLiteStatement(database: connection.handle, sql: """
                INSERT INTO recent_plays (song_id, scope, played_at, play_count, first_played_at,
                                          total_seconds, skip_count, score)
                VALUES (?, ?, ?, 1, ?, ?, ?, ?)
                ON CONFLICT(song_id, scope) DO UPDATE SET
                    played_at = MAX(played_at, excluded.played_at),
                    first_played_at = MIN(first_played_at, excluded.first_played_at),
                    total_seconds = total_seconds + excluded.total_seconds,
                    skip_count = skip_count + excluded.skip_count, score = excluded.score,
                    play_count = recent_plays.play_count + 1
            """)
            statement.bind(1, song.id)
            statement.bind(2, scope.rawValue)
            statement.bind(3, event.startedAt)
            statement.bind(4, event.startedAt)
            statement.bind(5, event.playedSeconds)
            statement.bind(6, skipped)
            statement.bind(7, score)
            try statement.step()
        }
        return inserted
    }

    public func clearRecent(scope: LibraryScope) throws {
        try transaction {
            try execute("DELETE FROM play_events WHERE scope = ?", parameters: [scope.rawValue])
            try execute("DELETE FROM recent_plays WHERE scope = ?", parameters: [scope.rawValue])
        }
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

    public func createLocalPlaylist(
        named name: String,
        songs: [Song] = [],
        scope: LibraryScope,
        namespace: String? = nil
    ) throws -> Playlist {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            throw MusicDatabaseError.notFound(String(localized: "Playlist name cannot be empty", bundle: .module, locale: AppLocalization.locale(for: .module)))
        }

        let now = Date()
        let playlist = Playlist(
            id: "local-\(UUID().uuidString.lowercased())",
            name: cleanName,
            songCount: Set(songs.map(\.id)).count,
            kind: .local,
            coverSongID: songs.first?.id,
            updatedAt: now
        )
        try transaction {
            let statement = try SQLiteStatement(database: connection.handle, sql: """
                INSERT INTO local_playlists (id, name, scope, owner_namespace, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?)
            """)
            statement.bind(1, playlist.id)
            statement.bind(2, cleanName)
            statement.bind(3, scope.rawValue)
            statement.bind(4, namespace?.isEmpty == false ? namespace : nil)
            statement.bind(5, now)
            statement.bind(6, now)
            try statement.step()

            let insert = try SQLiteStatement(database: connection.handle, sql: """
                INSERT OR IGNORE INTO local_playlist_songs (playlist_id, song_id, position)
                VALUES (?, ?, ?)
            """)
            var position = 0
            for song in songs {
                try upsertSong(song, inLibrary: nil, sortOrder: nil)
                insert.bind(1, playlist.id)
                insert.bind(2, song.id)
                insert.bind(3, position)
                try insert.step()
                if sqlite3_changes(connection.handle) > 0 { position += 1 }
                insert.reset()
            }
        }
        return playlist
    }

    public func renameLocalPlaylist(id: String, name: String, scope: LibraryScope) throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            throw MusicDatabaseError.notFound(String(localized: "Playlist name cannot be empty", bundle: .module, locale: AppLocalization.locale(for: .module)))
        }
        guard try localPlaylistExists(id: id, scope: scope) else {
            throw MusicDatabaseError.notFound(String(localized: "The playlist does not exist or has been deleted.", bundle: .module, locale: AppLocalization.locale(for: .module)))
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
            throw MusicDatabaseError.notFound(String(localized: "The playlist does not exist or has been deleted.", bundle: .module, locale: AppLocalization.locale(for: .module)))
        }

        try transaction {
            let tombstone = try SQLiteStatement(database: connection.handle, sql: """
                UPDATE local_playlist_sync
                SET deletion_state = 1
                WHERE local_playlist_id = ? AND deletion_state = 0
            """)
            tombstone.bind(1, id)
            try tombstone.step()

            let statement = try SQLiteStatement(database: connection.handle, sql: """
                DELETE FROM local_playlists
                WHERE id = ? AND scope = ?
            """)
            statement.bind(1, id)
            statement.bind(2, scope.rawValue)
            try statement.step()
        }
        try pruneOrphanSongs()
    }

    @discardableResult
    public func addSong(
        _ song: Song,
        toLocalPlaylist playlistID: String,
        scope: LibraryScope
    ) throws -> Bool {
        guard try localPlaylistExists(id: playlistID, scope: scope) else {
            throw MusicDatabaseError.notFound(String(localized: "The playlist does not exist or has been deleted.", bundle: .module, locale: AppLocalization.locale(for: .module)))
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
            throw MusicDatabaseError.notFound(String(localized: "The playlist does not exist or has been deleted.", bundle: .module, locale: AppLocalization.locale(for: .module)))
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
            throw MusicDatabaseError.notFound(String(localized: "The playlist does not exist or has been deleted.", bundle: .module, locale: AppLocalization.locale(for: .module)))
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
        try transaction {
            let tombstone = try SQLiteStatement(database: connection.handle, sql: """
                UPDATE local_playlist_sync
                SET deletion_state = 1
                WHERE deletion_state = 0
                  AND local_playlist_id IN (SELECT id FROM local_playlists WHERE scope = ?)
            """)
            tombstone.bind(1, scope.rawValue)
            try tombstone.step()
            let statement = try SQLiteStatement(database: connection.handle, sql: """
                DELETE FROM local_playlists WHERE scope = ?
            """)
            statement.bind(1, scope.rawValue)
            try statement.step()
        }
        try pruneOrphanSongs()
    }

    // MARK: - Local playlist synchronization

    public func localPlaylistRemoteIDs(scope: LibraryScope, namespace: String) throws -> Set<String> {
        guard scope != .demo, !namespace.isEmpty else { return [] }
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            SELECT remote_playlist_id
            FROM local_playlist_sync
            WHERE namespace = ? AND scope = ?
        """)
        statement.bind(1, namespace)
        statement.bind(2, scope.rawValue)
        var ids = Set<String>()
        while try statement.step() { ids.insert(statement.text(0)) }
        return ids
    }

    public func synchronizeLocalPlaylists(
        using service: any MusicService,
        scope: LibraryScope,
        namespace: String
    ) async throws -> Set<String> {
        guard scope != .demo, !service.isDemo, !namespace.isEmpty else { return [] }
        if let playlistSyncTask {
            let generation = playlistSyncGeneration
            _ = try await playlistSyncTask.value
            if playlistSyncGeneration == generation { self.playlistSyncTask = nil }
            return try await synchronizeLocalPlaylists(using: service, scope: scope, namespace: namespace)
        }

        playlistSyncGeneration &+= 1
        let generation = playlistSyncGeneration
        let task = Task { try await self.performLocalPlaylistSync(using: service, scope: scope, namespace: namespace) }
        playlistSyncTask = task
        do {
            let ids = try await task.value
            if playlistSyncGeneration == generation { playlistSyncTask = nil }
            return ids
        } catch {
            if playlistSyncGeneration == generation { playlistSyncTask = nil }
            throw error
        }
    }

    private func performLocalPlaylistSync(
        using service: any MusicService,
        scope: LibraryScope,
        namespace: String
    ) async throws -> Set<String> {
        let snapshots = try localPlaylistSyncSnapshots(scope: scope, namespace: namespace)
        let deletions = try pendingLocalPlaylistDeletions(scope: scope, namespace: namespace)
        var firstError: Error?

        for deletion in deletions {
            do {
                try await service.deletePlaylist(id: deletion.remoteID)
                try completeLocalPlaylistDeletion(localID: deletion.localID, namespace: namespace)
            } catch {
                if isPlaylistWritePermissionDenied(error) { throw error }
                if firstError == nil { firstError = error }
            }
        }

        for snapshot in snapshots {
            do {
                if let remoteID = snapshot.remoteID {
                    guard snapshot.updatedAt > (snapshot.syncedAt ?? .distantPast) else { continue }
                    if snapshot.syncedName == snapshot.name {
                        try await service.updatePlaylistSongs(id: remoteID, songIDs: snapshot.songIDs)
                    } else {
                        try await service.replacePlaylist(
                            id: remoteID,
                            named: snapshot.name,
                            songIDs: snapshot.songIDs
                        )
                    }
                    try markLocalPlaylistSynced(
                        localID: snapshot.localID,
                        namespace: namespace,
                        remoteID: remoteID,
                        snapshotName: snapshot.name,
                        snapshotDate: snapshot.updatedAt
                    )
                } else {
                    try claimLocalPlaylistOwner(localID: snapshot.localID, namespace: namespace)
                    // Audio Station 会拒绝用同名歌单再次创建（错误 406）。
                    // 如果远端已经有同名且未被其他本地歌单占用的普通歌单
                    // （例如上次创建成功但本地还没记下绑定），直接认领它继续同步，
                    // 并把歌曲列表以本地为准写回去。
                    let linkedRemoteIDs = try localPlaylistRemoteIDs(scope: scope, namespace: namespace)
                    let existingRemote = try? await service.fetchPlaylists()
                    if let existing = existingRemote?.first(where: {
                        $0.kind == .normal
                            && $0.name == snapshot.name
                            && !linkedRemoteIDs.contains($0.id)
                    }) {
                        let remoteID = existing.id
                        try bindLocalPlaylist(
                            localID: snapshot.localID,
                            scope: scope,
                            namespace: namespace,
                            remoteID: remoteID,
                            name: snapshot.name
                        )
                        try await service.updatePlaylistSongs(id: remoteID, songIDs: snapshot.songIDs)
                        try markLocalPlaylistSynced(
                            localID: snapshot.localID,
                            namespace: namespace,
                            remoteID: remoteID,
                            snapshotName: snapshot.name,
                            snapshotDate: snapshot.updatedAt
                        )
                    } else {
                        let remoteID = try await service.createPlaylist(
                            named: snapshot.name,
                            songIDs: []
                        )
                        try bindLocalPlaylist(
                            localID: snapshot.localID,
                            scope: scope,
                            namespace: namespace,
                            remoteID: remoteID,
                            name: snapshot.name
                        )
                        try await service.updatePlaylistSongs(id: remoteID, songIDs: snapshot.songIDs)
                        try markLocalPlaylistSynced(
                            localID: snapshot.localID,
                            namespace: namespace,
                            remoteID: remoteID,
                            snapshotName: snapshot.name,
                            snapshotDate: snapshot.updatedAt
                        )
                    }
                }
            } catch {
                if isPlaylistWritePermissionDenied(error) { throw error }
                if firstError == nil { firstError = error }
            }
        }

        if let firstError { throw firstError }
        return try localPlaylistRemoteIDs(scope: scope, namespace: namespace)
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
            try execute("DELETE FROM play_events")
            try execute("DELETE FROM local_playlist_songs")
            try execute("DELETE FROM local_playlist_sync")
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

    private struct LocalPlaylistSyncSnapshot {
        var localID: String
        var name: String
        var updatedAt: Date
        var songIDs: [String]
        var remoteID: String?
        var syncedName: String?
        var syncedAt: Date?
    }

    private struct LocalPlaylistDeletion {
        var localID: String
        var remoteID: String
    }

    private func localPlaylistSyncSnapshots(
        scope: LibraryScope,
        namespace: String
    ) throws -> [LocalPlaylistSyncSnapshot] {
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            SELECT p.id, p.name, p.updated_at, current.remote_playlist_id,
                   current.synced_name, current.synced_at
            FROM local_playlists p
            LEFT JOIN local_playlist_sync current
              ON current.local_playlist_id = p.id
             AND current.namespace = ?
             AND current.deletion_state = 0
            WHERE p.scope = ?
              AND (p.owner_namespace IS NULL OR p.owner_namespace = ?)
              AND NOT EXISTS (
                  SELECT 1 FROM local_playlist_sync claimed
                  WHERE claimed.local_playlist_id = p.id
                    AND claimed.namespace <> ?
              )
            ORDER BY p.created_at ASC
        """)
        statement.bind(1, namespace)
        statement.bind(2, scope.rawValue)
        statement.bind(3, namespace)
        statement.bind(4, namespace)

        var snapshots: [LocalPlaylistSyncSnapshot] = []
        while try statement.step() {
            let localID = statement.text(0)
            let songs = try localPlaylistSongs(playlistID: localID, scope: scope)
            snapshots.append(LocalPlaylistSyncSnapshot(
                localID: localID,
                name: statement.text(1),
                updatedAt: statement.date(2) ?? .distantPast,
                songIDs: songs.map(\.id),
                remoteID: statement.textOrNil(3),
                syncedName: statement.textOrNil(4),
                syncedAt: statement.date(5)
            ))
        }
        return snapshots
    }

    private func pendingLocalPlaylistDeletions(
        scope: LibraryScope,
        namespace: String
    ) throws -> [LocalPlaylistDeletion] {
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            SELECT local_playlist_id, remote_playlist_id
            FROM local_playlist_sync
            WHERE namespace = ? AND scope = ? AND deletion_state = 1
        """)
        statement.bind(1, namespace)
        statement.bind(2, scope.rawValue)
        var deletions: [LocalPlaylistDeletion] = []
        while try statement.step() {
            deletions.append(LocalPlaylistDeletion(
                localID: statement.text(0),
                remoteID: statement.text(1)
            ))
        }
        return deletions
    }

    private func bindLocalPlaylist(
        localID: String,
        scope: LibraryScope,
        namespace: String,
        remoteID: String,
        name: String
    ) throws {
        let stillExists = try localPlaylistExists(id: localID, scope: scope)
        try transaction {
            let statement = try SQLiteStatement(database: connection.handle, sql: """
                INSERT INTO local_playlist_sync (
                    local_playlist_id, namespace, scope, remote_playlist_id, synced_at, deletion_state, synced_name
                ) VALUES (?, ?, ?, ?, NULL, ?, ?)
                ON CONFLICT(local_playlist_id, namespace) DO UPDATE SET
                    scope = excluded.scope,
                    remote_playlist_id = excluded.remote_playlist_id,
                    synced_name = excluded.synced_name,
                    deletion_state = excluded.deletion_state
            """)
            statement.bind(1, localID)
            statement.bind(2, namespace)
            statement.bind(3, scope.rawValue)
            statement.bind(4, remoteID)
            statement.bind(5, stillExists ? 0 : 1)
            statement.bind(6, name)
            try statement.step()
            if stillExists {
                let claim = try SQLiteStatement(database: connection.handle, sql: """
                    UPDATE local_playlists
                    SET owner_namespace = COALESCE(owner_namespace, ?)
                    WHERE id = ?
                """)
                claim.bind(1, namespace)
                claim.bind(2, localID)
                try claim.step()
            }
        }
    }

    private func claimLocalPlaylistOwner(localID: String, namespace: String) throws {
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            UPDATE local_playlists
            SET owner_namespace = COALESCE(owner_namespace, ?)
            WHERE id = ?
        """)
        statement.bind(1, namespace)
        statement.bind(2, localID)
        try statement.step()
    }

    private func isPlaylistWritePermissionDenied(_ error: Error) -> Bool {
        guard let error = error as? SynologyError else { return false }
        return error == .playlistWritePermissionDenied
    }

    private func markLocalPlaylistSynced(
        localID: String,
        namespace: String,
        remoteID: String,
        snapshotName: String,
        snapshotDate: Date
    ) throws {
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            UPDATE local_playlist_sync
            SET synced_at = ?,
                synced_name = ?
            WHERE local_playlist_id = ?
              AND namespace = ?
              AND remote_playlist_id = ?
              AND deletion_state = 0
        """)
        statement.bind(1, snapshotDate)
        statement.bind(2, snapshotName)
        statement.bind(3, localID)
        statement.bind(4, namespace)
        statement.bind(5, remoteID)
        try statement.step()
    }

    private func completeLocalPlaylistDeletion(localID: String, namespace: String) throws {
        let statement = try SQLiteStatement(database: connection.handle, sql: """
            UPDATE local_playlist_sync
            SET deletion_state = 2
            WHERE local_playlist_id = ? AND namespace = ? AND deletion_state = 1
        """)
        statement.bind(1, localID)
        statement.bind(2, namespace)
        try statement.step()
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

    private static func addColumnIfNeeded(
        _ column: String,
        definition: String,
        to table: String,
        on connection: SQLiteConnection
    ) throws {
        let info = try SQLiteStatement(database: connection.handle, sql: "PRAGMA table_info(\(table))")
        while try info.step() {
            if info.text(1) == column { return }
        }
        try execute("ALTER TABLE \(table) ADD COLUMN \(definition)", on: connection)
    }
}

private struct LegacyUserLibrary: Codable {
    var favorites: [Song]
    var recent: [Song]
    var playCounts: [String: Int]
    var lastPlayedAt: Date?
}
