import Foundation

public struct UserLibrarySnapshot: Codable, Sendable, Equatable {
    public var favorites: [Song]
    public var recent: [Song]
    public var playCounts: [String: Int]
    public var lastPlayedAt: Date?

    public init(
        favorites: [Song] = [],
        recent: [Song] = [],
        playCounts: [String: Int] = [:],
        lastPlayedAt: Date? = nil
    ) {
        self.favorites = favorites
        self.recent = recent
        self.playCounts = playCounts
        self.lastPlayedAt = lastPlayedAt
    }

    public var favoriteIDs: Set<String> { Set(favorites.map(\.id)) }
}

/// Local "我喜欢" + recently played persistence. Kept independent from the NAS
/// so likes survive a server change and work immediately after launch.
public actor LibraryStore {
    private let fileURL: URL
    private var snapshot: UserLibrarySnapshot
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    public init(directory: URL? = nil) {
        let directory = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SynoMusic", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("user-library.json")
        snapshot = Self.loadSnapshot(from: fileURL)
    }

    public func currentSnapshot() -> UserLibrarySnapshot { snapshot }

    public func isFavorite(_ song: Song) -> Bool {
        snapshot.favorites.contains { $0.id == song.id }
    }

    public func favorites() -> [Song] { snapshot.favorites }

    @discardableResult
    public func toggleFavorite(_ song: Song) -> Bool {
        if let index = snapshot.favorites.firstIndex(where: { $0.id == song.id }) {
            snapshot.favorites.remove(at: index)
            persist()
            return false
        }
        snapshot.favorites.insert(song, at: 0)
        persist()
        return true
    }

    public func removeFavorite(id: String) {
        snapshot.favorites.removeAll { $0.id == id }
        persist()
    }

    public func recordPlay(_ song: Song) {
        snapshot.recent.removeAll { $0.id == song.id }
        snapshot.recent.insert(song, at: 0)
        if snapshot.recent.count > 200 {
            snapshot.recent = Array(snapshot.recent.prefix(200))
        }
        snapshot.playCounts[song.id, default: 0] += 1
        snapshot.lastPlayedAt = Date()
        persist()
    }

    public func recent(limit: Int = 30) -> [Song] {
        Array(snapshot.recent.prefix(limit))
    }

    public func clearRecent() {
        snapshot.recent = []
        persist()
    }

    public func reset() {
        snapshot = UserLibrarySnapshot()
        persist()
    }

    public func replaceSongs(_ songs: [Song]) {
        // Keep likes/recent metadata fresh when a NAS sync returns new titles.
        let byID = Dictionary(uniqueKeysWithValues: songs.map { ($0.id, $0) })
        snapshot.favorites = snapshot.favorites.compactMap { byID[$0.id] ?? $0 }
        snapshot.recent = snapshot.recent.compactMap { byID[$0.id] ?? $0 }
        persist()
    }

    private func persist() {
        do {
            let data = try encoder.encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Persistence failures should never crash playback; they are rare
            // (disk full / permissions) and will self-heal on next write.
        }
    }

    private static func loadSnapshot(from url: URL) -> UserLibrarySnapshot {
        guard let data = try? Data(contentsOf: url) else { return UserLibrarySnapshot() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let snapshot = try? decoder.decode(UserLibrarySnapshot.self, from: data) {
            return snapshot
        }
        // Keep the corrupted file for diagnostics and start fresh.
        let backup = url.deletingPathExtension().appendingPathExtension("corrupt.json")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.copyItem(at: url, to: backup)
        return UserLibrarySnapshot()
    }
}

/// A disk cache of the last synced music library so cold launches are instant.
public actor LibraryCache {
    private let fileURL: URL
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    public init(directory: URL? = nil) {
        let directory = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SynoMusic", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("library-cache.json")
    }

    public func load() -> MusicLibrary? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? decoder.decode(MusicLibrary.self, from: data)
    }

    public func save(_ library: MusicLibrary) {
        guard let data = try? encoder.encode(library) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
