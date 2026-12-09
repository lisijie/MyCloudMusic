import CryptoKit
import Foundation
import ImageIO
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Persistent artwork storage keyed independently from authenticated NAS URLs.
public actor ArtworkCache {
    public struct Key: Codable, Hashable, Sendable {
        public let namespace: String
        public let source: SongArtworkSource

        public init(namespace: String, source: SongArtworkSource) {
            self.namespace = namespace
            self.source = source
        }
    }

    public struct Snapshot: Equatable, Sendable {
        public let entryCount: Int
        public let byteCount: Int64

        public init(entryCount: Int, byteCount: Int64) {
            self.entryCount = entryCount
            self.byteCount = byteCount
        }
    }

    public typealias Downloader = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    public typealias Validator = @Sendable (Data) -> Bool
    public typealias Writer = @Sendable (Data, URL) throws -> Void

    private struct Metadata: Codable {
        let key: Key
        var fileName: String
        var byteCount: Int64
        var contentHash: String
        var eTag: String?
        var lastModified: String?
        var checkedAt: Date
        var updatedAt: Date
    }

    private struct RefreshOperation {
        let id: UUID
        let key: Key
        let task: Task<Bool, Error>
    }

    private let directory: URL
    private let freshnessInterval: TimeInterval
    private let downloader: Downloader
    private let validator: Validator
    private let writer: Writer
    private let clock: @Sendable () -> Date
    private var generation = 0
    private var refreshes: [String: RefreshOperation] = [:]
    private var validatedStorageKeys = Set<String>()

    public init(
        directory: URL? = nil,
        freshnessInterval: TimeInterval = 24 * 60 * 60,
        downloader: Downloader? = nil,
        validator: Validator? = nil,
        writer: Writer? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        let fileManager = FileManager.default
        self.directory = directory
            ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
                .appendingPathComponent("SynoMusic", isDirectory: true)
                .appendingPathComponent("ArtworkCache", isDirectory: true)
            ?? fileManager.temporaryDirectory.appendingPathComponent("SynoMusicArtworkCache", isDirectory: true)
        self.freshnessInterval = max(0, freshnessInterval)
        self.downloader = downloader ?? { request in
            try await URLSession.shared.data(for: request)
        }
        self.validator = validator ?? { data in
            guard !data.isEmpty,
                  let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
            return CGImageSourceCreateImageAtIndex(source, 0, nil) != nil
        }
        self.writer = writer ?? { data, url in
            try data.write(to: url, options: .atomic)
        }
        self.clock = now
    }

    /// Returns the local file without attempting a network request.
    public func localURL(for key: Key) -> URL? {
        let storageKey = Self.storageKey(for: key)
        return validatedMetadata(storageKey: storageKey, forceDiskValidation: false)
            .map { directory.appendingPathComponent($0.fileName) }
    }

    /// Refreshes an entry when stale. The return value is true only when local image bytes changed.
    public func refresh(key: Key, remoteURL: URL, force: Bool = false) async throws -> Bool {
        let storageKey = Self.storageKey(for: key)
        if !force,
           let metadata = validatedMetadata(storageKey: storageKey, forceDiskValidation: true),
           clock().timeIntervalSince(metadata.checkedAt) < freshnessInterval,
           FileManager.default.fileExists(atPath: directory.appendingPathComponent(metadata.fileName).path) {
            return false
        }
        if let operation = refreshes[storageKey] {
            return try await withTaskCancellationHandler {
                try await operation.task.value
            } onCancel: {
                operation.task.cancel()
            }
        }

        let expectedGeneration = generation
        let operationID = UUID()
        let refresh = Task {
            try await self.performRefresh(
                key: key,
                storageKey: storageKey,
                remoteURL: remoteURL,
                expectedGeneration: expectedGeneration
            )
        }
        refreshes[storageKey] = RefreshOperation(id: operationID, key: key, task: refresh)
        defer {
            if refreshes[storageKey]?.id == operationID {
                refreshes[storageKey] = nil
            }
        }
        return try await withTaskCancellationHandler {
            try await refresh.value
        } onCancel: {
            refresh.cancel()
        }
    }

    public func snapshot(namespace: String) -> Snapshot {
        // Statistics stay metadata-only so a large offline library does not decode
        // every image during startup. Image integrity is checked lazily on access.
        let metadata = ((try? loadMetadata()) ?? []).filter { $0.key.namespace == namespace }
        var files = Set<String>()
        let uniqueBytes = metadata.reduce(Int64(0)) { total, item in
            total + (files.insert(item.fileName).inserted ? item.byteCount : 0)
        }
        return Snapshot(entryCount: metadata.count, byteCount: uniqueBytes)
    }

    public func clear(namespace: String) throws {
        generation += 1
        let matchingOperations = refreshes.filter { $0.value.key.namespace == namespace }
        for (storageKey, operation) in matchingOperations {
            operation.task.cancel()
            refreshes[storageKey] = nil
        }
        let all = try loadMetadata(requiringFile: false)
        let removed = all.filter { $0.key.namespace == namespace }
        for metadata in removed {
            let storageKey = Self.storageKey(for: metadata.key)
            let metadataURL = metadataURL(storageKey: storageKey)
            if FileManager.default.fileExists(atPath: metadataURL.path) {
                try FileManager.default.removeItem(at: metadataURL)
            }
            validatedStorageKeys.remove(storageKey)
        }
        let retainedFiles = Set(all.filter { $0.key.namespace != namespace }.map(\.fileName))
        for fileName in Set(removed.map(\.fileName)).subtracting(retainedFiles) {
            let url = directory.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
        }
    }

    private func performRefresh(
        key: Key,
        storageKey: String,
        remoteURL: URL,
        expectedGeneration: Int
    ) async throws -> Bool {
        let existing = validatedMetadata(storageKey: storageKey, forceDiskValidation: true)
        var request = URLRequest(url: remoteURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let eTag = existing?.eTag {
            request.setValue(eTag, forHTTPHeaderField: "If-None-Match")
        }
        if let lastModified = existing?.lastModified {
            request.setValue(lastModified, forHTTPHeaderField: "If-Modified-Since")
        }

        let (data, response) = try await downloader(request)
        try Task.checkCancellation()
        guard expectedGeneration == generation else { throw CancellationError() }
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }

        if http.statusCode == 304, var existing {
            existing.checkedAt = clock()
            try ensureDirectory()
            try writeMetadata(existing, storageKey: storageKey)
            return false
        }
        guard (200..<300).contains(http.statusCode), validator(data) else {
            throw URLError(.cannotDecodeContentData)
        }

        let contentHash = Self.hash(data)
        let checkedAt = clock()
        if var existing, existing.contentHash == contentHash,
           FileManager.default.fileExists(atPath: directory.appendingPathComponent(existing.fileName).path) {
            existing.byteCount = Int64(data.count)
            existing.eTag = http.value(forHTTPHeaderField: "ETag") ?? existing.eTag
            existing.lastModified = http.value(forHTTPHeaderField: "Last-Modified") ?? existing.lastModified
            existing.checkedAt = checkedAt
            try writeMetadata(existing, storageKey: storageKey)
            validatedStorageKeys.insert(storageKey)
            return false
        }

        try ensureDirectory()
        guard expectedGeneration == generation else { throw CancellationError() }
        // References are source-specific; image bytes are shared by content hash.
        let fileName = "\(contentHash).artwork"
        let fileURL = directory.appendingPathComponent(fileName)
        let alreadyStored = (try? Data(contentsOf: fileURL)).map(Self.hash) == contentHash
        if !alreadyStored { try writer(data, fileURL) }
        let metadata = Metadata(
            key: key,
            fileName: fileName,
            byteCount: Int64(data.count),
            contentHash: contentHash,
            eTag: http.value(forHTTPHeaderField: "ETag"),
            lastModified: http.value(forHTTPHeaderField: "Last-Modified"),
            checkedAt: checkedAt,
            updatedAt: checkedAt
        )
        do {
            try writeMetadata(metadata, storageKey: storageKey)
            validatedStorageKeys.insert(storageKey)
            if let previousFileName = existing?.fileName, previousFileName != fileName {
                try? removeUnreferencedImage(named: previousFileName)
            }
        } catch {
            if !alreadyStored { try? removeUnreferencedImage(named: fileName) }
            throw error
        }
        return true
    }

    private func removeUnreferencedImage(named fileName: String) throws {
        guard try !loadMetadata(requiringFile: false).contains(where: { $0.fileName == fileName }) else { return }
        let url = directory.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    private func ensureDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutableDirectory = directory
        try? mutableDirectory.setResourceValues(values)
    }

    private func loadMetadata(requiringFile: Bool = true) throws -> [Metadata] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        .filter { $0.pathExtension == "json" }
        .compactMap { try? JSONDecoder().decode(Metadata.self, from: Data(contentsOf: $0)) }
        .filter { metadata in
            !requiringFile
                || FileManager.default.fileExists(atPath: directory.appendingPathComponent(metadata.fileName).path)
        }
    }

    private func validatedMetadata(
        storageKey: String,
        forceDiskValidation: Bool
    ) -> Metadata? {
        guard let metadata = try? readMetadata(storageKey: storageKey) else { return nil }
        let fileURL = directory.appendingPathComponent(metadata.fileName)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            try? removeMetadata(storageKey: storageKey)
            validatedStorageKeys.remove(storageKey)
            return nil
        }
        if !forceDiskValidation, validatedStorageKeys.contains(storageKey) {
            return metadata
        }
        guard let data = try? Data(contentsOf: fileURL),
              Self.hash(data) == metadata.contentHash,
              validator(data) else {
            try? FileManager.default.removeItem(at: fileURL)
            try? removeMetadata(storageKey: storageKey)
            validatedStorageKeys.remove(storageKey)
            return nil
        }
        validatedStorageKeys.insert(storageKey)
        return metadata
    }

    private func readMetadata(storageKey: String) throws -> Metadata {
        let data = try Data(contentsOf: metadataURL(storageKey: storageKey))
        return try JSONDecoder().decode(Metadata.self, from: data)
    }

    private func writeMetadata(_ metadata: Metadata, storageKey: String) throws {
        try ensureDirectory()
        let data = try JSONEncoder().encode(metadata)
        try writer(data, metadataURL(storageKey: storageKey))
    }

    private func removeMetadata(storageKey: String) throws {
        try FileManager.default.removeItem(at: metadataURL(storageKey: storageKey))
    }

    private func metadataURL(storageKey: String) -> URL {
        directory.appendingPathComponent("\(storageKey).json")
    }

    private static func storageKey(for key: Key) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(key)) ?? Data(String(describing: key).utf8)
        return hash(data)
    }

    private static func hash(_ data: Data) -> String {
        SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
