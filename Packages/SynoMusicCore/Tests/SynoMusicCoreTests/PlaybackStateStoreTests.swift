import XCTest
@testable import SynoMusicCore

final class PlaybackStateStoreTests: XCTestCase {
    func testSnapshotsAreIsolatedByNamespaceAndCanBeRemoved() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("playback-state-(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PlaybackStateStore(directory: directory)
        let first = PlaybackSnapshot(
            queue: PlaybackQueue(
                songs: [Song(id: "one", title: "One", artist: "A", album: "B")],
                startingAt: 0
            ),
            position: 12
        )
        let second = PlaybackSnapshot(
            queue: PlaybackQueue(
                songs: [Song(id: "two", title: "Two", artist: "A", album: "B")],
                startingAt: 0
            ),
            position: 23
        )

        try await store.save(first, namespace: "server/account-a")
        try await store.save(second, namespace: "server/account-b")

        let restoredFirst = try await store.load(namespace: "server/account-a")
        let restoredSecond = try await store.load(namespace: "server/account-b")
        XCTAssertEqual(restoredFirst, first)
        XCTAssertEqual(restoredSecond, second)

        try await store.remove(namespace: "server/account-a")
        let removed = try await store.load(namespace: "server/account-a")
        XCTAssertNil(removed)
        let retained = try await store.load(namespace: "server/account-b")
        XCTAssertEqual(retained, second)
    }
}
