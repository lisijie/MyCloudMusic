import Foundation
import XCTest
@testable import SynoMusicCore

final class ArtworkCacheTests: XCTestCase {
    func testStoresArtworkAndReadsItAcrossInstances() async throws {
        let environment = ArtworkCacheTestEnvironment()
        defer { environment.cleanup() }
        environment.server.enqueue(status: 200, body: Data("first".utf8), headers: ["ETag": "v1"])
        let key = environment.key(.album(name: "Album", artist: "Artist"))

        let changed = try await environment.makeCache().refresh(
            key: key,
            remoteURL: environment.remoteURL
        )
        let second = environment.makeCache()
        let localURL = await second.localURL(for: key)
        let snapshot = await second.snapshot(namespace: environment.namespace)

        XCTAssertTrue(changed)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(localURL)), Data("first".utf8))
        XCTAssertEqual(snapshot, ArtworkCache.Snapshot(entryCount: 1, byteCount: 5))
    }

    func testIdenticalArtworkSharesOneFileAndCountsBytesOnce() async throws {
        let environment = ArtworkCacheTestEnvironment()
        defer { environment.cleanup() }
        for _ in 0..<3 { environment.server.enqueue(status: 200, body: Data("shared".utf8)) }
        let cache = environment.makeCache()
        let keys = [environment.key(.song(id: "one")), environment.key(.song(id: "two")),
                    environment.key(.album(name: "Album", artist: "Artist"))]
        var urls = Set<URL>()
        for key in keys {
            _ = try await cache.refresh(key: key, remoteURL: environment.remoteURL)
            let url = await cache.localURL(for: key)
            urls.insert(try XCTUnwrap(url))
        }
        XCTAssertEqual(urls.count, 1)
        let snapshot = await cache.snapshot(namespace: environment.namespace)
        XCTAssertEqual(snapshot.entryCount, 3)
        XCTAssertEqual(snapshot.byteCount, 6)
    }

    func testUpdatingOneReferencePreservesSharedImageForOtherSongs() async throws {
        let environment = ArtworkCacheTestEnvironment()
        defer { environment.cleanup() }
        environment.server.enqueue(status: 200, body: Data("shared".utf8))
        environment.server.enqueue(status: 200, body: Data("shared".utf8))
        environment.server.enqueue(status: 200, body: Data("updated".utf8))
        let cache = environment.makeCache()
        let first = environment.key(.song(id: "one"))
        let second = environment.key(.song(id: "two"))
        _ = try await cache.refresh(key: first, remoteURL: environment.remoteURL)
        _ = try await cache.refresh(key: second, remoteURL: environment.remoteURL)
        let sharedURL = await cache.localURL(for: second)
        _ = try await cache.refresh(key: first, remoteURL: environment.remoteURL, force: true)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(sharedURL)), Data("shared".utf8))
        let firstURL = await cache.localURL(for: first)
        XCTAssertNotEqual(firstURL, sharedURL)
    }

    func testClearingAccountRetainsImageReferencedByAnotherAccount() async throws {
        let environment = ArtworkCacheTestEnvironment()
        defer { environment.cleanup() }
        for _ in 0..<2 { environment.server.enqueue(status: 200, body: Data("shared".utf8)) }
        let cache = environment.makeCache()
        let first = environment.key(.song(id: "one"))
        let second = ArtworkCache.Key(namespace: "other-account", source: .song(id: "one"))
        _ = try await cache.refresh(key: first, remoteURL: environment.remoteURL)
        _ = try await cache.refresh(key: second, remoteURL: environment.remoteURL)
        let sharedURL = await cache.localURL(for: first)
        try await cache.clear(namespace: environment.namespace)
        let remaining = await cache.localURL(for: second)
        XCTAssertEqual(remaining, sharedURL)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(remaining)), Data("shared".utf8))
        try await cache.clear(namespace: "other-account")
        XCTAssertFalse(FileManager.default.fileExists(atPath: try XCTUnwrap(sharedURL).path))
    }

    func testFreshArtworkDoesNotRequestRemoteAgain() async throws {
        let environment = ArtworkCacheTestEnvironment()
        defer { environment.cleanup() }
        environment.server.enqueue(status: 200, body: Data("first".utf8))
        let cache = environment.makeCache()
        let key = environment.key(.song(id: "one"))

        _ = try await cache.refresh(key: key, remoteURL: environment.remoteURL)
        let changed = try await cache.refresh(key: key, remoteURL: environment.remoteURL)

        XCTAssertFalse(changed)
        XCTAssertEqual(environment.server.requestCount, 1)
    }

    func testConditional304RefreshKeepsExistingFile() async throws {
        let environment = ArtworkCacheTestEnvironment()
        defer { environment.cleanup() }
        environment.server.enqueue(
            status: 200,
            body: Data("first".utf8),
            headers: ["ETag": "v1", "Last-Modified": "Mon, 01 Jan 2024 00:00:00 GMT"]
        )
        environment.server.enqueue(status: 304, body: Data())
        let cache = environment.makeCache()
        let key = environment.key(.artist(name: "Artist"))

        _ = try await cache.refresh(key: key, remoteURL: environment.remoteURL)
        let originalURL = await cache.localURL(for: key)
        let changed = try await cache.refresh(key: key, remoteURL: environment.remoteURL, force: true)

        XCTAssertFalse(changed)
        let refreshedURL = await cache.localURL(for: key)
        XCTAssertEqual(refreshedURL, originalURL)
        XCTAssertEqual(environment.server.requests.last?.value(forHTTPHeaderField: "If-None-Match"), "v1")
        XCTAssertEqual(
            environment.server.requests.last?.value(forHTTPHeaderField: "If-Modified-Since"),
            "Mon, 01 Jan 2024 00:00:00 GMT"
        )
    }

    func testSameContentUpdatesMetadataWithoutReplacingFile() async throws {
        let environment = ArtworkCacheTestEnvironment()
        defer { environment.cleanup() }
        environment.server.enqueue(status: 200, body: Data("same".utf8), headers: ["ETag": "v1"])
        environment.server.enqueue(status: 200, body: Data("same".utf8), headers: ["ETag": "v2"])
        let cache = environment.makeCache()
        let key = environment.key(.song(id: "same"))

        _ = try await cache.refresh(key: key, remoteURL: environment.remoteURL)
        let originalURL = await cache.localURL(for: key)
        let changed = try await cache.refresh(key: key, remoteURL: environment.remoteURL, force: true)

        XCTAssertFalse(changed)
        let refreshedURL = await cache.localURL(for: key)
        XCTAssertEqual(refreshedURL, originalURL)
    }

    func testChangedContentAtomicallyReplacesThePreviousFile() async throws {
        let environment = ArtworkCacheTestEnvironment()
        defer { environment.cleanup() }
        environment.server.enqueue(status: 200, body: Data("first".utf8))
        environment.server.enqueue(status: 200, body: Data("second".utf8))
        let cache = environment.makeCache()
        let key = environment.key(.album(name: "Changed", artist: "Artist"))

        _ = try await cache.refresh(key: key, remoteURL: environment.remoteURL)
        let firstLocalURL = await cache.localURL(for: key)
        let firstURL = try XCTUnwrap(firstLocalURL)
        let changed = try await cache.refresh(key: key, remoteURL: environment.remoteURL, force: true)
        let secondLocalURL = await cache.localURL(for: key)
        let secondURL = try XCTUnwrap(secondLocalURL)

        XCTAssertTrue(changed)
        XCTAssertNotEqual(secondURL, firstURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: firstURL.path))
        XCTAssertEqual(try Data(contentsOf: secondURL), Data("second".utf8))
    }

    func testInvalidReplacementPreservesExistingArtwork() async throws {
        let environment = ArtworkCacheTestEnvironment()
        defer { environment.cleanup() }
        environment.server.enqueue(status: 200, body: Data("valid-first".utf8))
        environment.server.enqueue(status: 200, body: Data("invalid".utf8))
        let cache = environment.makeCache(validator: { $0 != Data("invalid".utf8) })
        let key = environment.key(.artist(name: "Invalid"))

        _ = try await cache.refresh(key: key, remoteURL: environment.remoteURL)
        let firstLocalURL = await cache.localURL(for: key)
        let originalURL = try XCTUnwrap(firstLocalURL)
        do {
            _ = try await cache.refresh(key: key, remoteURL: environment.remoteURL, force: true)
            XCTFail("Expected invalid image data to fail")
        } catch {}

        let remainingLocalURL = await cache.localURL(for: key)
        let remainingURL = try XCTUnwrap(remainingLocalURL)
        XCTAssertEqual(remainingURL, originalURL)
        XCTAssertEqual(try Data(contentsOf: remainingURL), Data("valid-first".utf8))
    }

    func testMetadataWriteFailurePreservesPreviousArtwork() async throws {
        let environment = ArtworkCacheTestEnvironment()
        defer { environment.cleanup() }
        environment.server.enqueue(status: 200, body: Data("first".utf8))
        environment.server.enqueue(status: 200, body: Data("second".utf8))
        let writes = ArtworkCacheTestWriter()
        let cache = environment.makeCache(writer: { data, url in try writes.write(data, to: url) })
        let key = environment.key(.song(id: "write-failure"))

        _ = try await cache.refresh(key: key, remoteURL: environment.remoteURL)
        let firstLocalURL = await cache.localURL(for: key)
        let originalURL = try XCTUnwrap(firstLocalURL)
        writes.failNextMetadataWrite()
        do {
            _ = try await cache.refresh(key: key, remoteURL: environment.remoteURL, force: true)
            XCTFail("Expected metadata write to fail")
        } catch {}

        let remainingLocalURL = await cache.localURL(for: key)
        let remainingURL = try XCTUnwrap(remainingLocalURL)
        XCTAssertEqual(remainingURL, originalURL)
        XCTAssertEqual(try Data(contentsOf: remainingURL), Data("first".utf8))
    }

    func testConcurrentRefreshesShareOneRequest() async throws {
        let environment = ArtworkCacheTestEnvironment()
        defer { environment.cleanup() }
        environment.server.delayNanoseconds = 50_000_000
        environment.server.enqueue(status: 200, body: Data("shared".utf8))
        let cache = environment.makeCache()
        let key = environment.key(.song(id: "coalesced"))

        async let first = cache.refresh(key: key, remoteURL: environment.remoteURL)
        async let second = cache.refresh(key: key, remoteURL: environment.remoteURL)
        let results = try await [first, second]

        XCTAssertEqual(results.filter { $0 }.count, 2)
        XCTAssertEqual(environment.server.requestCount, 1)
    }

    func testClearCancelsInflightRefreshAndAllowsImmediateReplacement() async throws {
        let environment = ArtworkCacheTestEnvironment()
        defer { environment.cleanup() }
        environment.server.delayNanoseconds = 500_000_000
        environment.server.enqueue(status: 200, body: Data("stale".utf8))
        environment.server.enqueue(status: 200, body: Data("current".utf8))
        let cache = environment.makeCache()
        let key = environment.key(.song(id: "cancelled"))
        let first = Task { try await cache.refresh(key: key, remoteURL: environment.remoteURL) }

        for _ in 0..<100 where environment.server.requestCount == 0 {
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        XCTAssertEqual(environment.server.requestCount, 1)
        try await cache.clear(namespace: environment.namespace)
        environment.server.delayNanoseconds = 0
        let replaced = try await cache.refresh(key: key, remoteURL: environment.remoteURL)

        do {
            _ = try await first.value
            XCTFail("Expected the cleared refresh to be cancelled")
        } catch is CancellationError {}
        let resultingLocalURL = await cache.localURL(for: key)
        let localURL = try XCTUnwrap(resultingLocalURL)
        XCTAssertTrue(replaced)
        XCTAssertEqual(try Data(contentsOf: localURL), Data("current".utf8))
    }

    func testFailedRefreshPreservesExistingArtwork() async throws {
        let environment = ArtworkCacheTestEnvironment()
        defer { environment.cleanup() }
        environment.server.enqueue(status: 200, body: Data("first".utf8))
        environment.server.enqueue(status: 500, body: Data())
        let cache = environment.makeCache()
        let key = environment.key(.song(id: "failure"))

        _ = try await cache.refresh(key: key, remoteURL: environment.remoteURL)
        let originalURL = await cache.localURL(for: key)
        do {
            _ = try await cache.refresh(key: key, remoteURL: environment.remoteURL, force: true)
            XCTFail("Expected refresh to fail")
        } catch {}

        let refreshedURL = await cache.localURL(for: key)
        XCTAssertEqual(refreshedURL, originalURL)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(originalURL)), Data("first".utf8))
    }

    func testClearOnlyRemovesRequestedNamespace() async throws {
        let environment = ArtworkCacheTestEnvironment()
        defer { environment.cleanup() }
        environment.server.enqueue(status: 200, body: Data("one".utf8))
        environment.server.enqueue(status: 200, body: Data("two".utf8))
        let cache = environment.makeCache()
        let first = environment.key(.song(id: "one"))
        let second = ArtworkCache.Key(namespace: "another", source: .song(id: "two"))

        _ = try await cache.refresh(key: first, remoteURL: environment.remoteURL)
        _ = try await cache.refresh(key: second, remoteURL: environment.remoteURL)
        try await cache.clear(namespace: environment.namespace)

        let firstURL = await cache.localURL(for: first)
        let secondURL = await cache.localURL(for: second)
        XCTAssertNil(firstURL)
        XCTAssertNotNil(secondURL)
    }

    func testCorruptLocalFileIsRepairedWithoutConditionalHeaders() async throws {
        let environment = ArtworkCacheTestEnvironment()
        defer { environment.cleanup() }
        environment.server.enqueue(status: 200, body: Data("first".utf8), headers: ["ETag": "v1"])
        environment.server.enqueue(status: 200, body: Data("repaired".utf8), headers: ["ETag": "v2"])
        let cache = environment.makeCache()
        let key = environment.key(.song(id: "corrupt"))

        _ = try await cache.refresh(key: key, remoteURL: environment.remoteURL)
        let originalURL = await cache.localURL(for: key)
        let localURL = try XCTUnwrap(originalURL)
        try Data("broken".utf8).write(to: localURL)
        let changed = try await cache.refresh(key: key, remoteURL: environment.remoteURL)
        let refreshedURL = await cache.localURL(for: key)
        let repairedURL = try XCTUnwrap(refreshedURL)

        XCTAssertTrue(changed)
        XCTAssertNil(environment.server.requests.last?.value(forHTTPHeaderField: "If-None-Match"))
        XCTAssertEqual(try Data(contentsOf: repairedURL), Data("repaired".utf8))
    }

    func testMissingLocalFileDoesNotAccept304AsValidCache() async throws {
        let environment = ArtworkCacheTestEnvironment()
        defer { environment.cleanup() }
        environment.server.enqueue(status: 200, body: Data("first".utf8), headers: ["ETag": "v1"])
        environment.server.enqueue(status: 304, body: Data())
        let cache = environment.makeCache()
        let key = environment.key(.song(id: "missing"))

        _ = try await cache.refresh(key: key, remoteURL: environment.remoteURL)
        let originalURL = await cache.localURL(for: key)
        let localURL = try XCTUnwrap(originalURL)
        try FileManager.default.removeItem(at: localURL)
        do {
            _ = try await cache.refresh(key: key, remoteURL: environment.remoteURL)
            XCTFail("Expected a 304 without a local file to fail")
        } catch {}

        XCTAssertNil(environment.server.requests.last?.value(forHTTPHeaderField: "If-None-Match"))
        let remainingURL = await cache.localURL(for: key)
        XCTAssertNil(remainingURL)
    }

    func testConfigurationNamespaceIsStableAndIsolatesAccountAndLibrary() {
        let base = ServerConfiguration(host: "NAS.local", account: "alice")
        var same = base
        same.displayName = "Living Room"
        var otherAccount = base
        otherAccount.account = "bob"
        var otherLibrary = base
        otherLibrary.library = "personal"

        XCTAssertEqual(base.mediaCacheNamespace, same.mediaCacheNamespace)
        XCTAssertNotEqual(base.mediaCacheNamespace, otherAccount.mediaCacheNamespace)
        XCTAssertNotEqual(base.mediaCacheNamespace, otherLibrary.mediaCacheNamespace)
        XCTAssertEqual(base.mediaCacheNamespace.count, 64)
        XCTAssertFalse(base.mediaCacheNamespace.contains("alice"))
    }
}

private final class ArtworkCacheTestServer: @unchecked Sendable {
    struct Reply {
        let status: Int
        let body: Data
        let headers: [String: String]
    }

    private let lock = NSLock()
    private var replies: [Reply] = []
    private var recordedRequests: [URLRequest] = []
    private var responseDelayNanoseconds: UInt64 = 0

    var delayNanoseconds: UInt64 {
        get { lock.withLock { responseDelayNanoseconds } }
        set { lock.withLock { responseDelayNanoseconds = newValue } }
    }

    var requestCount: Int {
        lock.withLock { recordedRequests.count }
    }

    var requests: [URLRequest] {
        lock.withLock { recordedRequests }
    }

    func enqueue(status: Int, body: Data, headers: [String: String] = [:]) {
        lock.withLock { replies.append(Reply(status: status, body: body, headers: headers)) }
    }

    func respond(to request: URLRequest) async throws -> (Data, URLResponse) {
        let (reply, delay): (Reply, UInt64) = try lock.withLock {
            recordedRequests.append(request)
            guard !replies.isEmpty else { throw URLError(.resourceUnavailable) }
            return (replies.removeFirst(), responseDelayNanoseconds)
        }
        if delay > 0 { try await Task.sleep(nanoseconds: delay) }
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: reply.status,
            httpVersion: "HTTP/1.1",
            headerFields: reply.headers
        )!
        return (reply.body, response)
    }
}

private final class ArtworkCacheTestWriter: @unchecked Sendable {
    private let lock = NSLock()
    private var shouldFailMetadata = false

    func failNextMetadataWrite() {
        lock.withLock { shouldFailMetadata = true }
    }

    func write(_ data: Data, to url: URL) throws {
        let shouldFail = lock.withLock { () -> Bool in
            guard url.pathExtension == "json", shouldFailMetadata else { return false }
            shouldFailMetadata = false
            return true
        }
        if shouldFail { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url, options: .atomic)
    }
}

private final class ArtworkCacheTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: 1_800_000_000)

    func now() -> Date { lock.withLock { date } }
}

private struct ArtworkCacheTestEnvironment {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("ArtworkCacheTests-\(UUID().uuidString)", isDirectory: true)
    let namespace = "test-namespace"
    let remoteURL = URL(string: "https://music.example.test/cover")!
    let server = ArtworkCacheTestServer()
    let clock = ArtworkCacheTestClock()

    func key(_ source: SongArtworkSource) -> ArtworkCache.Key {
        ArtworkCache.Key(namespace: namespace, source: source)
    }

    func makeCache(
        validator: @escaping ArtworkCache.Validator = { !$0.isEmpty },
        writer: ArtworkCache.Writer? = nil
    ) -> ArtworkCache {
        let server = server
        let clock = clock
        return ArtworkCache(
            directory: root,
            downloader: { request in try await server.respond(to: request) },
            validator: validator,
            writer: writer,
            now: { clock.now() }
        )
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: root)
    }
}
