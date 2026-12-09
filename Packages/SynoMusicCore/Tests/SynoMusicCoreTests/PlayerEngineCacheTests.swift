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
}
#endif
