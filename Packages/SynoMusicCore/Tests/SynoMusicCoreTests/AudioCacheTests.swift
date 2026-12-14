import Foundation
import XCTest
@testable import SynoMusicCore

final class AudioCacheTests: XCTestCase {
    func testDefaultLimitIs500MB() {
        XCTAssertEqual(AudioCache.defaultLimitBytes, 524_288_000)
    }

    func testStoresAudioAndResolvesItAsLocalSourceAcrossInstances() async throws {
        let environment = try CacheTestEnvironment(payloadSize: 16)
        defer { environment.cleanup() }

        let first = environment.makeCache(maxBytes: 100)
        let song = makeSong(id: "one")
        let stored = try await first.store(song: song, source: remoteSource(for: song))

        XCTAssertEqual(stored?.byteCount, 16)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: stored!.url.path)[.size] as? Int, 16)

        let second = environment.makeCache(maxBytes: 100)
        let snapshot = try await second.snapshot()
        XCTAssertEqual(snapshot.entries.map(\.song.id), ["one"])
        XCTAssertEqual(snapshot.usedBytes, 16)

        let source = await second.cachedSource(for: song)
        XCTAssertEqual(source?.url, stored?.url)
        XCTAssertEqual(source?.url.isFileURL, true)
    }

    func testLRUEvictsTheLeastRecentlyAccessedSong() async throws {
        let environment = try CacheTestEnvironment(payloadSize: 10)
        defer { environment.cleanup() }

        let cache = environment.makeCache(maxBytes: 30)
        let first = makeSong(id: "first")
        let second = makeSong(id: "second")
        let third = makeSong(id: "third")
        let fourth = makeSong(id: "fourth")

        _ = try await cache.store(song: first, source: remoteSource(for: first))
        environment.clock.advance(1)
        _ = try await cache.store(song: second, source: remoteSource(for: second))
        environment.clock.advance(1)
        _ = try await cache.store(song: third, source: remoteSource(for: third))
        environment.clock.advance(1)
        _ = await cache.cachedSource(for: first)
        environment.clock.advance(1)
        _ = try await cache.store(song: fourth, source: remoteSource(for: fourth))

        let snapshot = try await cache.snapshot()
        XCTAssertEqual(Set(snapshot.entries.map(\.song.id)), Set(["first", "third", "fourth"]))
        XCTAssertEqual(snapshot.usedBytes, 30)
        let evictedSource = await cache.cachedSource(for: second)
        XCTAssertNil(evictedSource)
    }

    func testPrefetchHitDoesNotRefreshPlaybackRecency() async throws {
        let environment = try CacheTestEnvironment(payloadSize: 10)
        defer { environment.cleanup() }

        let cache = environment.makeCache(maxBytes: 20)
        let favorite = makeSong(id: "favorite")
        let ordinary = makeSong(id: "ordinary")
        let newest = makeSong(id: "newest")

        _ = try await cache.store(song: favorite, source: remoteSource(for: favorite))
        environment.clock.advance(1)
        _ = try await cache.store(song: ordinary, source: remoteSource(for: ordinary))
        environment.clock.advance(1)
        let source = try await cache.resolveSource(for: favorite, isPrefetch: true) { _ in
            throw CancellationError()
        }
        XCTAssertTrue(source.url.isFileURL)
        _ = try await cache.store(song: newest, source: remoteSource(for: newest))

        let snapshot = try await cache.snapshot()
        XCTAssertEqual(Set(snapshot.entries.map(\.song.id)), Set([ordinary.id, newest.id]))
    }

    func testUnplayedPrefetchIsEvictedAheadOfPreviouslyPlayedSong() async throws {
        let environment = try CacheTestEnvironment(payloadSize: 10)
        defer { environment.cleanup() }

        let cache = environment.makeCache(maxBytes: 10)
        let favorite = makeSong(id: "favorite")
        let ordinary = makeSong(id: "ordinary")
        _ = try await cache.store(song: ordinary, source: remoteSource(for: ordinary))
        environment.clock.advance(1)
        let stored = try await cache.store(song: favorite, source: remoteSource(for: favorite), isPrefetch: true)

        let snapshot = try await cache.snapshot()
        XCTAssertNil(stored)
        XCTAssertEqual(snapshot.entries.map(\.song.id), [ordinary.id])
    }

    func testLoweringLimitImmediatelyEvictsUntilUnderBudget() async throws {
        let environment = try CacheTestEnvironment(payloadSize: 10)
        defer { environment.cleanup() }

        let cache = environment.makeCache(maxBytes: 30)
        for id in ["a", "b", "c"] {
            let song = makeSong(id: id)
            _ = try await cache.store(song: song, source: remoteSource(for: song))
            environment.clock.advance(1)
        }

        try await cache.setLimit(20)
        let snapshot = try await cache.snapshot()

        XCTAssertEqual(snapshot.usedBytes, 20)
        XCTAssertEqual(snapshot.entries.map(\.song.id), ["c", "b"])
        let evictedSource = await cache.cachedSource(for: makeSong(id: "a"))
        XCTAssertNil(evictedSource)
    }

    func testRejectsAFileLargerThanTheCacheLimit() async throws {
        let environment = try CacheTestEnvironment(payloadSize: 20)
        defer { environment.cleanup() }

        let cache = environment.makeCache(maxBytes: 10)
        let song = makeSong(id: "large")
        let stored = try await cache.store(song: song, source: remoteSource(for: song))
        let snapshot = try await cache.snapshot()

        XCTAssertNil(stored)
        XCTAssertTrue(snapshot.entries.isEmpty)
        XCTAssertEqual(snapshot.usedBytes, 0)
    }

    func testCachesTranscodedSourceUsingReturnedContainer() async throws {
        let environment = try CacheTestEnvironment(payloadSize: 16)
        defer { environment.cleanup() }

        let cache = environment.makeCache(maxBytes: 100)
        var song = makeSong(id: "ape-track")
        song.fileExtension = "ape"
        let source = StreamSource(
            url: URL(string: "https://music.example.test/stream?id=ape-track")!,
            headers: ["X-Test": "yes"],
            suggestedFileExtension: "mp3"
        )
        let stored = try await cache.store(song: song, source: source)

        XCTAssertEqual(stored?.url.pathExtension, "mp3")
        let cached = await cache.cachedSource(for: song)
        XCTAssertEqual(cached?.url.pathExtension, "mp3")
    }

    func testDiscardsLegacyRawAPECacheEntry() async throws {
        let environment = try CacheTestEnvironment(payloadSize: 16)
        defer { environment.cleanup() }

        let cache = environment.makeCache(maxBytes: 100)
        var song = makeSong(id: "legacy-ape")
        song.fileExtension = "ape"
        _ = try await cache.store(
            song: song,
            source: StreamSource(
                url: URL(string: "https://music.example.test/stream?id=legacy-ape")!,
                headers: ["X-Test": "yes"]
            )
        )

        let cached = await cache.cachedSource(for: song)
        let snapshot = try await cache.snapshot()
        XCTAssertNil(cached)
        XCTAssertTrue(snapshot.entries.isEmpty)
    }

    func testNamespacesIsolateSongsWithTheSameIdentity() async throws {
        let environment = try CacheTestEnvironment(payloadSize: 16)
        defer { environment.cleanup() }

        let cache = environment.makeCache(maxBytes: 100, namespace: "nas-a/account/shared")
        let song = makeSong(id: "same-id")
        let first = try await cache.store(song: song, source: remoteSource(for: song))
        XCTAssertNotNil(first)

        await cache.setNamespace("nas-b/account/shared")
        let otherNamespaceSource = await cache.cachedSource(for: song)
        let otherNamespaceSnapshot = try await cache.snapshot()
        XCTAssertNil(otherNamespaceSource)
        XCTAssertTrue(otherNamespaceSnapshot.entries.isEmpty)

        await cache.setNamespace("nas-a/account/shared")
        let restoredSource = await cache.cachedSource(for: song)
        XCTAssertEqual(restoredSource?.url, first?.url)
    }

    func testNamespacePersistsAcrossCacheInstances() async throws {
        let environment = try CacheTestEnvironment(payloadSize: 16)
        defer { environment.cleanup() }

        let song = makeSong(id: "persisted")
        let first = environment.makeCache(maxBytes: 100, namespace: "server/account/personal")
        _ = try await first.store(song: song, source: remoteSource(for: song))

        let matching = environment.makeCache(maxBytes: 100, namespace: "server/account/personal")
        let other = environment.makeCache(maxBytes: 100, namespace: "server/account/shared")
        let matchingSource = await matching.cachedSource(for: song)
        let otherSource = await other.cachedSource(for: song)
        XCTAssertNotNil(matchingSource)
        XCTAssertNil(otherSource)
    }

    func testRejectsAndRemovesTruncatedCachedAudio() async throws {
        let environment = try CacheTestEnvironment(payloadSize: 16)
        defer { environment.cleanup() }

        let cache = environment.makeCache(maxBytes: 100)
        let song = makeSong(id: "truncated")
        let stored = try await cache.store(song: song, source: remoteSource(for: song))
        try Data([1]).write(to: XCTUnwrap(stored?.url))

        let cachedSource = await cache.cachedSource(for: song)
        let snapshot = try await cache.snapshot()
        XCTAssertNil(cachedSource)
        XCTAssertTrue(snapshot.entries.isEmpty)
    }

    func testLocalHitDoesNotInvokeRemoteResolver() async throws {
        let environment = try CacheTestEnvironment(payloadSize: 16)
        defer { environment.cleanup() }
        let cache = environment.makeCache(maxBytes: 100)
        let song = makeSong(id: "offline")
        let stored = try await cache.store(song: song, source: remoteSource(for: song))
        let resolved = try await cache.resolveSource(for: song) { _ in
            XCTFail("Local playback must not connect to the NAS")
            throw URLError(.notConnectedToInternet)
        }
        XCTAssertEqual(resolved.url, stored?.url)
    }

    func testInvalidatedLocalSourceFallsBackToRemote() async throws {
        let environment = try CacheTestEnvironment(payloadSize: 16)
        defer { environment.cleanup() }
        let cache = environment.makeCache(maxBytes: 100)
        let song = makeSong(id: "decoder-failure")
        let remote = remoteSource(for: song)
        _ = try await cache.store(song: song, source: remote)
        let cached = await cache.cachedSource(for: song)
        try await cache.invalidate(song: song, source: XCTUnwrap(cached))
        let requested = expectation(description: "Remote resolver called on cache miss")
        let resolved = try await cache.resolveSource(for: song) { _ in
            requested.fulfill()
            return remote
        }
        XCTAssertEqual(resolved.url, remote.url)
        await fulfillment(of: [requested], timeout: 1)
    }

    func testRemoteResolutionCannotCrossNamespaceSwitch() async throws {
        let environment = try CacheTestEnvironment(payloadSize: 16)
        defer { environment.cleanup() }
        let cache = environment.makeCache(maxBytes: 100, namespace: "first")
        let song = makeSong(id: "same")
        let remote = remoteSource(for: song)
        do {
            _ = try await cache.resolveSource(for: song) { _ in
                await cache.setNamespace("second")
                return remote
            }
            XCTFail("An old account's remote response must be rejected")
        } catch is CancellationError {} catch { XCTFail("Unexpected error: \(error)") }
    }

    func testDelayedStoreCallbackCannotWriteIntoAnotherAccount() async throws {
        let environment = try CacheTestEnvironment(payloadSize: 16)
        defer { environment.cleanup() }
        let cache = environment.makeCache(maxBytes: 100, namespace: "first")
        let song = makeSong(id: "same")
        let remote = remoteSource(for: song)
        let source = try await cache.resolveSource(for: song) { _ in remote }
        await cache.setNamespace("second")
        let stored = try await cache.store(song: song, source: source)
        XCTAssertNil(stored)
        let snapshot = try await cache.snapshot()
        XCTAssertTrue(snapshot.entries.isEmpty)
    }

    private func makeSong(id: String) -> Song {
        Song(
            id: id,
            title: "Song \(id)",
            artist: "Artist",
            album: "Album",
            duration: 180,
            fileExtension: "mp3"
        )
    }

    private func remoteSource(for song: Song) -> StreamSource {
        StreamSource(
            url: URL(string: "https://music.example.test/stream?id=\(song.id)")!,
            headers: ["X-Test": "yes"]
        )
    }
}

private final class CacheTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: 1_800_000_000)

    func now() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return date
    }

    func advance(_ seconds: TimeInterval) {
        lock.lock()
        date = date.addingTimeInterval(seconds)
        lock.unlock()
    }
}

private struct CacheTestEnvironment {
    let root: URL
    let cacheDirectory: URL
    let sourcesDirectory: URL
    let payload: Data
    let clock = CacheTestClock()

    init(payloadSize: Int) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioCacheTests-\(UUID().uuidString)", isDirectory: true)
        cacheDirectory = root.appendingPathComponent("cache", isDirectory: true)
        sourcesDirectory = root.appendingPathComponent("sources", isDirectory: true)
        payload = Data((0..<payloadSize).map { UInt8($0 % 255) })
        try FileManager.default.createDirectory(at: sourcesDirectory, withIntermediateDirectories: true)
    }

    func makeCache(maxBytes: Int64, namespace: String = "default") -> AudioCache {
        let clock = clock
        let sourcesDirectory = sourcesDirectory
        let payload = payload
        return AudioCache(
            directory: cacheDirectory,
            maxBytes: maxBytes,
            namespace: namespace,
            downloader: { request in
                XCTAssertEqual(request.value(forHTTPHeaderField: "X-Test"), "yes")
                let file = sourcesDirectory.appendingPathComponent(UUID().uuidString)
                try payload.write(to: file)
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "audio/mpeg"]
                )!
                return (file, response)
            },
            now: { clock.now() }
        )
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: root)
    }
}
