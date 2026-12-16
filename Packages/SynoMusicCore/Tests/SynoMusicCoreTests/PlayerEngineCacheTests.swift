#if canImport(AVFoundation)
import XCTest
@testable import SynoMusicCore

final class PlayerEngineCacheTests: XCTestCase {
    @MainActor
    func testRestoreDefersSourceResolutionUntilPlayback() async throws {
        var queue = PlaybackQueue()
        queue.setQueue([Song(id: "saved", title: "Saved", artist: "A", album: "B")], startingAt: 0)
        let engine = PlayerEngine(resolveSource: { _ in
            XCTFail("Restoring a queue should not request audio")
            throw CancellationError()
        })
        engine.restore(PlaybackSnapshot(queue: queue, position: 42))
        await Task.yield()
        XCTAssertEqual(engine.status, .paused)
        XCTAssertEqual(engine.snapshot().position, 42)
        XCTAssertEqual(engine.currentSong?.id, "saved")
        engine.stopAndClear()
    }

    @MainActor
    func testDecoderFailureInvokesLocalRecoveryOnce() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("invalid-\(UUID()).mp3")
        try Data("not an audio file".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let recovered = expectation(description: "Invalid local media falls back")
        recovered.assertForOverFulfill = true
        let engine = PlayerEngine(
            resolveSource: { _ in StreamSource(url: url, cacheNamespace: "account") },
            recoverLocalSource: { _, failed in
                XCTAssertEqual(failed.url, url)
                recovered.fulfill()
                // No network access in this test; an untagged source cannot retry again.
                return StreamSource(url: url)
            }
        )
        engine.play(songs: [Song(id: "bad", title: "Bad", artist: "A", album: "B")], startingAt: 0)
        await fulfillment(of: [recovered], timeout: 5)
        engine.stopAndClear()
    }

    @MainActor
    func testShufflePlaybackStartsAtARandomTrack() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("shuffle-\(UUID()).mp3")
        let songs = (1...3).map {
            Song(id: "\($0)", title: "Song \($0)", artist: "A", album: "B")
        }
        let engine = PlayerEngine(
            resolveSource: { _ in StreamSource(url: url, cacheNamespace: "account") }
        )

        var startingIDs: Set<String> = []
        for _ in 0..<24 {
            engine.playShuffled(songs)
            if let id = engine.currentSong?.id {
                startingIDs.insert(id)
            }
        }

        XCTAssertEqual(engine.queue.count, songs.count)
        XCTAssertTrue(engine.queue.shuffleEnabled)
        XCTAssertEqual(Set(engine.queue.order), Set(songs.indices))
        XCTAssertNotEqual(
            startingIDs, [songs[0].id],
            "Shuffled playback should not always start with the first song"
        )
        engine.stopAndClear()
    }

    @MainActor
    func testTransientResolutionFailureRetriesTwice() async {
        var attempts = 0
        let resolved = expectation(description: "Transient source eventually resolves")
        let engine = PlayerEngine(resolveSource: { _ in
            attempts += 1
            if attempts < 3 {
                throw URLError(.networkConnectionLost)
            }
            return StreamSource(url: FileManager.default.temporaryDirectory)
        })
        engine.onSourceResolved = { _, _ in resolved.fulfill() }

        engine.play(song: Song(id: "retry", title: "Retry", artist: "A", album: "B"))
        await fulfillment(of: [resolved], timeout: 3)
        XCTAssertEqual(attempts, 3)
        engine.stopAndClear()
    }

    @MainActor
    func testAuthenticationFailureDoesNotRetry() async {
        var attempts = 0
        let engine = PlayerEngine(resolveSource: { _ in
            attempts += 1
            throw SynologyError.sessionExpired
        })

        engine.play(song: Song(id: "auth", title: "Auth", artist: "A", album: "B"))
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(attempts, 1)
        XCTAssertEqual(engine.status.errorMessage, SynologyError.sessionExpired.localizedDescription)
        engine.stopAndClear()
    }
}
#endif
