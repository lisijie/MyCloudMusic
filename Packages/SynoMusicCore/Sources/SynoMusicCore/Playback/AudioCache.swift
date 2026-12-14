import CryptoKit
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Persistent audio cache with an LRU byte limit. Audio is downloaded after a
/// remote source is resolved and reused directly by `PlayerEngine` on later
/// plays.
public actor AudioCache {
    public static let defaultLimitBytes: Int64 = 500 * 1024 * 1024

    public typealias Downloader = @Sendable (URLRequest) async throws -> (URL, URLResponse)

    public struct StoredAudio: Identifiable, Sendable, Equatable {
        public let song: Song
        public let byteCount: Int64
        public let cachedAt: Date
        public let lastAccessedAt: Date
        public let url: URL

        public var id: String { song.id }

        public init(
            song: Song,
            byteCount: Int64,
            cachedAt: Date,
            lastAccessedAt: Date,
            url: URL
        ) {
            self.song = song
            self.byteCount = byteCount
            self.cachedAt = cachedAt
            self.lastAccessedAt = lastAccessedAt
            self.url = url
        }
    }

    public struct Snapshot: Sendable, Equatable {
        public let entries: [StoredAudio]
        public let usedBytes: Int64
        public let limitBytes: Int64

        public init(entries: [StoredAudio], usedBytes: Int64, limitBytes: Int64) {
            self.entries = entries
            self.usedBytes = usedBytes
            self.limitBytes = limitBytes
        }
    }

    private struct Metadata: Codable {
        var song: Song
        var audioFileName: String
        var byteCount: Int64
        var cachedAt: Date
        var lastAccessedAt: Date
    }

    private static let metadataExtension = "json"
    private static let temporaryPrefix = ".download-"

    private let rootDirectory: URL
    private let downloader: Downloader
    private let clock: @Sendable () -> Date
    private var limitBytes: Int64
    private var namespace: String
    private var playbackDownloads: Set<String> = []
    private var generation = 0
    private var downloads: [String: Task<StoredAudio?, Error>] = [:]

    public init(
        directory: URL? = nil,
        maxBytes: Int64 = AudioCache.defaultLimitBytes,
        namespace: String = "default",
        downloader: Downloader? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        let fileManager = FileManager.default
        let cacheDirectory = directory
            ?? fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first?
                .appendingPathComponent("SynoMusic", isDirectory: true)
                .appendingPathComponent("AudioCache", isDirectory: true)
            ?? fileManager.temporaryDirectory.appendingPathComponent("SynoMusicAudioCache", isDirectory: true)

        self.rootDirectory = cacheDirectory
        self.limitBytes = max(0, maxBytes)
        self.namespace = Self.normalizedNamespace(namespace)
        self.clock = now
        self.downloader = downloader ?? { request in
            try await URLSession.shared.download(for: request)
        }
    }

    /// Selects the server/account/library cache partition. Existing downloads
    /// are cancelled so a response from the previous account cannot be stored
    /// in the newly selected partition.
    public func setNamespace(_ namespace: String) {
        let namespace = Self.normalizedNamespace(namespace)
        guard namespace != self.namespace else { return }
        generation += 1
        downloads.values.forEach { $0.cancel() }
        downloads.removeAll()
        self.namespace = namespace
        playbackDownloads.removeAll()
    }

    /// Returns a local AVPlayer source and refreshes this entry's LRU timestamp.
    public func cachedSource(for song: Song) -> StreamSource? {
        cachedSource(for: song, touch: true)
    }

    private func cachedSource(for song: Song, touch: Bool) -> StreamSource? {
        guard let entry = try? cachedEntry(for: song, touch: touch) else { return nil }
        let extensionName = entry.url.pathExtension.lowercased()
        if song.requiresServerTranscoding,
           ["ape", "wma", "wv", "dsf", "dff"].contains(extensionName) {
            try? removeAudio(named: entry.url.lastPathComponent, in: directory)
            try? removeMetadata(key: Self.cacheKey(for: song), in: directory)
            return nil
        }
        return StreamSource(
            url: entry.url,
            suggestedFileExtension: extensionName.isEmpty ? nil : extensionName,
            cacheNamespace: namespace
        )
    }

    public func currentNamespace() -> String { namespace }

    /// A cache hit never evaluates the remote resolver (including authentication).
    public func resolveSource(
        for song: Song,
        expectedNamespace: String? = nil,
        isPrefetch: Bool = false,
        remote: @Sendable (Song) async throws -> StreamSource
    ) async throws -> StreamSource {
        if let expectedNamespace, expectedNamespace != namespace { throw CancellationError() }
        if let source = cachedSource(for: song, touch: !isPrefetch) { return source }
        let expectedGeneration = generation
        let expectedNamespace = namespace
        var source = try await remote(song)
        try Task.checkCancellation()
        guard generation == expectedGeneration, namespace == expectedNamespace else {
            throw CancellationError()
        }
        source.cacheNamespace = expectedNamespace
        return source
    }

    /// A decoder failure invalidates only the exact local file that failed.
    public func invalidate(song: Song, source: StreamSource) throws {
        guard source.cacheNamespace == namespace, source.url.isFileURL,
              source.url.deletingLastPathComponent() == directory else { throw CancellationError() }
        try? FileManager.default.removeItem(at: source.url)
        try? removeMetadata(key: Self.cacheKey(for: song), in: directory)
    }

    /// Downloads and stores a remote audio source. Local sources are ignored.
    /// Concurrent requests for the same song share one download.
    @discardableResult
    public func store(song: Song, source: StreamSource, isPrefetch: Bool = false) async throws -> StoredAudio? {
        try Task.checkCancellation()
        guard !source.url.isFileURL, limitBytes > 0,
              source.cacheNamespace == nil || source.cacheNamespace == namespace else { return nil }

        let key = Self.cacheKey(for: song)
        let downloadKey = "\(namespace):\(key)"
        if let existing = try? cachedEntry(for: song, touch: !isPrefetch) {
            return existing
        }
        if !isPrefetch { playbackDownloads.insert(downloadKey) }
        if let download = downloads[downloadKey] {
            return try await download.value
        }

        let currentGeneration = generation
        let targetDirectory = directory
        let download = Task {
            try await self.downloadAndStore(
                song: song,
                source: source,
                key: key,
                downloadKey: downloadKey,
                directory: targetDirectory,
                generation: currentGeneration
            )
        }
        downloads[downloadKey] = download

        defer {
            if generation == currentGeneration {
                downloads[downloadKey] = nil
                playbackDownloads.remove(downloadKey)
            }
        }
        return try await download.value
    }

    private func downloadAndStore(
        song: Song,
        source: StreamSource,
        key: String,
        downloadKey: String,
        directory: URL,
        generation expectedGeneration: Int
    ) async throws -> StoredAudio? {
        let prepared = try await Self.downloadAndPrepare(
            request: Self.request(for: source),
            downloader: downloader
        )
        defer { try? FileManager.default.removeItem(at: prepared.url) }
        try Task.checkCancellation()
        guard generation == expectedGeneration, directory == self.directory else { return nil }

        let byteCount = Int64((try? prepared.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        guard byteCount > 0, byteCount <= limitBytes else { return nil }

        try ensureDirectory(directory)
        // A changed title/artist/duration produces a new cache key. Remove the
        // previous copy so one song never appears twice in the cache list.
        for previous in try loadEntries(in: directory) where previous.song.id == song.id {
            try? FileManager.default.removeItem(at: previous.url)
            try? removeMetadata(key: Self.cacheKey(for: previous.song), in: directory)
        }
        if let previous = try? readMetadata(key: key, in: directory) {
            try? removeAudio(named: previous.audioFileName, in: directory)
        }

        let extensionName = Self.audioExtension(
            for: source.suggestedFileExtension ?? song.fileExtension
        )
        let audioFileName = "\(key).\(extensionName)"
        let audioURL = directory.appendingPathComponent(audioFileName)
        let accessDate = clock()
        let metadata = Metadata(
            song: song,
            audioFileName: audioFileName,
            byteCount: byteCount,
            cachedAt: accessDate,
            lastAccessedAt: playbackDownloads.contains(downloadKey) ? accessDate : .distantPast
        )

        if FileManager.default.fileExists(atPath: audioURL.path) {
            try FileManager.default.removeItem(at: audioURL)
        }
        try FileManager.default.moveItem(at: prepared.url, to: audioURL)
        do {
            try writeMetadata(metadata, key: key, in: directory)
        } catch {
            try? FileManager.default.removeItem(at: audioURL)
            throw error
        }

        try evictIfNeeded(in: directory)
        return try cachedEntry(for: song, in: directory, touch: false)
    }

    public func setLimit(_ bytes: Int64) throws {
        limitBytes = max(0, bytes)
        try cleanupOrphans()
        try evictIfNeeded(in: directory)
    }

    public func snapshot() throws -> Snapshot {
        try cleanupOrphans()
        let entries = try loadEntries()
        return Snapshot(
            entries: entries,
            usedBytes: entries.reduce(0) { $0 + $1.byteCount },
            limitBytes: limitBytes
        )
    }

    public func clear() throws {
        generation += 1
        downloads.values.forEach { $0.cancel() }
        downloads.removeAll()
        playbackDownloads.removeAll()
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        let contents = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )
        for url in contents {
            try FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Storage

    private func cachedEntry(for song: Song, touch: Bool) throws -> StoredAudio? {
        try cachedEntry(for: song, in: directory, touch: touch)
    }

    private func cachedEntry(for song: Song, in directory: URL, touch: Bool) throws -> StoredAudio? {
        let key = Self.cacheKey(for: song)
        guard var metadata = try? readMetadata(key: key, in: directory) else { return nil }
        let audioURL = directory.appendingPathComponent(metadata.audioFileName)
        let fileSize = try? audioURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard fileSize?.isRegularFile == true,
              let size = fileSize?.fileSize,
              size > 0,
              Int64(size) == metadata.byteCount else {
            try? FileManager.default.removeItem(at: audioURL)
            try? removeMetadata(key: key, in: directory)
            return nil
        }
        if touch {
            metadata.lastAccessedAt = clock()
            try? writeMetadata(metadata, key: key, in: directory)
        }
        return entry(from: metadata, in: directory)
    }

    private func entry(from metadata: Metadata, in directory: URL) -> StoredAudio {
        StoredAudio(
            song: metadata.song,
            byteCount: metadata.byteCount,
            cachedAt: metadata.cachedAt,
            lastAccessedAt: metadata.lastAccessedAt,
            url: directory.appendingPathComponent(metadata.audioFileName)
        )
    }

    private func loadEntries() throws -> [StoredAudio] {
        try loadEntries(in: directory)
    }

    private func loadEntries(in directory: URL) throws -> [StoredAudio] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let keys: Set<URLResourceKey> = [.isRegularFileKey]
        let files = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        )

        let sorted = files
            .filter { $0.pathExtension.lowercased() == Self.metadataExtension }
            .compactMap { url -> StoredAudio? in
                let key = url.deletingPathExtension().lastPathComponent
                guard let metadata = try? readMetadata(key: key, in: directory) else { return nil }
                let audioURL = directory.appendingPathComponent(metadata.audioFileName)
                let fileSize = try? audioURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard fileSize?.isRegularFile == true,
                      let size = fileSize?.fileSize,
                      size > 0,
                      Int64(size) == metadata.byteCount else {
                    try? FileManager.default.removeItem(at: audioURL)
                    try? removeMetadata(key: key, in: directory)
                    return nil
                }
                return entry(from: metadata, in: directory)
            }
            .sorted {
                if $0.lastAccessedAt != $1.lastAccessedAt {
                    return $0.lastAccessedAt > $1.lastAccessedAt
                }
                return $0.id < $1.id
            }
        var seen = Set<String>()
        return sorted.filter { seen.insert($0.id).inserted }
    }

    private func evictIfNeeded(in directory: URL) throws {
        let entries = try loadEntries(in: directory)
        var total = entries.reduce(Int64(0)) { $0 + $1.byteCount }
        guard total > limitBytes else { return }

        let candidates = entries
            .sorted {
                if $0.lastAccessedAt != $1.lastAccessedAt {
                    return $0.lastAccessedAt < $1.lastAccessedAt
                }
                if $0.cachedAt != $1.cachedAt { return $0.cachedAt < $1.cachedAt }
                return $0.id < $1.id
            }

        for entry in candidates where total > limitBytes {
            try? FileManager.default.removeItem(at: entry.url)
            try? removeMetadata(key: Self.cacheKey(for: entry.song), in: directory)
            total -= entry.byteCount
        }
    }

    /// Removes partial metadata/audio files left by an interrupted write.
    private func cleanupOrphans() throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        let files = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )
        var audioNames = Set<String>()

        for file in files {
            switch file.pathExtension.lowercased() {
            case Self.metadataExtension:
                let key = file.deletingPathExtension().lastPathComponent
                guard let metadata = try? readMetadata(key: key, in: directory) else {
                    try? FileManager.default.removeItem(at: file)
                    continue
                }
                audioNames.insert(metadata.audioFileName)
            default:
                if file.lastPathComponent.hasPrefix(Self.temporaryPrefix) {
                    try? FileManager.default.removeItem(at: file)
                }
            }
        }

        for file in files where !audioNames.contains(file.lastPathComponent)
            && file.pathExtension.lowercased() != Self.metadataExtension {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func ensureDirectory(_ directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func metadataURL(key: String, in directory: URL) -> URL {
        directory.appendingPathComponent("\(key).\(Self.metadataExtension)")
    }

    private func readMetadata(key: String, in directory: URL) throws -> Metadata {
        let data = try Data(contentsOf: metadataURL(key: key, in: directory))
        return try JSONDecoder().decode(Metadata.self, from: data)
    }

    private func writeMetadata(_ metadata: Metadata, key: String, in directory: URL) throws {
        let data = try JSONEncoder().encode(metadata)
        try data.write(to: metadataURL(key: key, in: directory), options: .atomic)
    }

    private func removeMetadata(key: String, in directory: URL) throws {
        try FileManager.default.removeItem(at: metadataURL(key: key, in: directory))
    }

    private func removeAudio(named fileName: String, in directory: URL) throws {
        try FileManager.default.removeItem(at: directory.appendingPathComponent(fileName))
    }

    // MARK: - Helpers

    private static func downloadAndPrepare(
        request: URLRequest,
        downloader: Downloader
    ) async throws -> (url: URL, response: URLResponse) {
        let (url, response) = try await downloader(request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            try? FileManager.default.removeItem(at: url)
            throw URLError(.badServerResponse)
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw URLError(.fileDoesNotExist)
        }
        return (url, response)
    }

    private static func request(for source: StreamSource) -> URLRequest {
        var request = URLRequest(url: source.url)
        request.httpMethod = "GET"
        request.timeoutInterval = 120
        request.cachePolicy = .reloadIgnoringLocalCacheData
        for (name, value) in source.headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return request
    }

    private static func cacheKey(for song: Song) -> String {
        let identity = [
            song.id,
            song.title,
            song.effectiveArtist,
            song.album,
            song.fileExtension,
            String(format: "%.3f", song.duration)
        ].joined(separator: "\u{1F}")
        return SHA256.hash(data: Data(identity.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    private var directory: URL {
        rootDirectory.appendingPathComponent(Self.namespaceKey(namespace), isDirectory: true)
    }

    private static func normalizedNamespace(_ value: String) -> String {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "default" : value
    }

    private static func namespaceKey(_ namespace: String) -> String {
        SHA256.hash(data: Data(namespace.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    private static func audioExtension(for rawValue: String) -> String {
        let value = rawValue
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !value.isEmpty,
              value.count <= 10,
              value.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
            return "audio"
        }
        return value
    }
}
