#if canImport(AVFoundation)
import XCTest
@testable import SynoMusicCore

final class PlayerEngineCacheTests: XCTestCase {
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
}
#endif
