import XCTest
@testable import SynoMusicCore

final class PlaybackQueueTests: XCTestCase {
    private let songs = (1...5).map { index in
        Song(
            id: "\(index)",
            title: "Song \(index)",
            artist: "Artist",
            album: "Album",
            duration: Double(index * 10)
        )
    }

    func testInitialQueueStartsAtRequestedIndex() {
        let queue = PlaybackQueue(songs: songs, startingAt: 2)
        XCTAssertEqual(queue.current?.id, "3")
        XCTAssertEqual(queue.upcoming.map(\.id), ["4", "5"])
        XCTAssertEqual(queue.currentPosition, 3)
    }

    func testAdvanceStopsAtEndAndKeepsCurrent() {
        var queue = PlaybackQueue(songs: songs, startingAt: 4)
        XCTAssertNil(queue.advance())
        XCTAssertEqual(queue.current?.id, "5")
    }

    func testRepeatAllWrapsAround() {
        var queue = PlaybackQueue(songs: songs, startingAt: 4, repeatMode: .all)
        XCTAssertEqual(queue.advance()?.id, "1")
    }

    func testRepeatOneHoldsForAutomaticAdvanceButNotForUserNext() {
        var queue = PlaybackQueue(songs: songs, startingAt: 1, repeatMode: .one)
        XCTAssertEqual(queue.advance()?.id, "2")
        XCTAssertEqual(queue.advance(userInitiated: true)?.id, "3")
    }

    func testPreviousAtStartWrapsOnlyWhenRepeating() {
        var queue = PlaybackQueue(songs: songs, startingAt: 0, repeatMode: .off)
        XCTAssertNil(queue.previous())
        XCTAssertEqual(queue.current?.id, "1")

        queue.cycleRepeatMode() // .off -> .all
        XCTAssertEqual(queue.previous()?.id, "5")
    }

    func testShuffleKeepsCurrentSongAndCanBeDisabled() {
        var queue = PlaybackQueue(songs: songs, startingAt: 3)
        queue.toggleShuffle()
        XCTAssertTrue(queue.shuffleEnabled)
        XCTAssertEqual(queue.current?.id, "4")
        XCTAssertEqual(Set(queue.order), Set(0..<5))

        queue.toggleShuffle()
        XCTAssertFalse(queue.shuffleEnabled)
        XCTAssertEqual(queue.current?.id, "4")
        XCTAssertEqual(queue.order, Array(0..<5))
        XCTAssertEqual(queue.cursor, 3)
    }

    func testRemovingCurrentSongMovesToNextTrack() {
        var queue = PlaybackQueue(songs: songs, startingAt: 1)
        XCTAssertTrue(queue.removeSong(id: "2"))
        XCTAssertEqual(queue.current?.id, "3")
        XCTAssertEqual(queue.count, 4)
    }

    func testRemovingLastCurrentSongClampsToLastRemaining() {
        var queue = PlaybackQueue(songs: songs, startingAt: 4)
        queue.removeSong(id: "5")
        XCTAssertEqual(queue.current?.id, "4")
    }

    func testAppendDeduplicates() {
        var queue = PlaybackQueue(songs: Array(songs.prefix(2)), startingAt: 0)
        queue.append([songs[1], songs[3], songs[4]])
        XCTAssertEqual(queue.songs.map(\.id), ["1", "2", "4", "5"])
        XCTAssertEqual(queue.order, Array(0..<4))
    }

    func testInsertNextMovesExistingSongAfterCurrent() {
        var queue = PlaybackQueue(songs: songs, startingAt: 0)
        queue.insertNext(songs[4])
        XCTAssertEqual(queue.current?.id, "1")
        XCTAssertEqual(queue.upcoming.map(\.id), ["5", "2", "3", "4"])
        XCTAssertEqual(queue.count, 5)
    }

    func testInsertNextAddsNewSongAfterCurrent() {
        var queue = PlaybackQueue(songs: Array(songs.prefix(3)), startingAt: 1)
        let extra = Song(id: "99", title: "Extra", artist: "A", album: "B", duration: 42)
        queue.insertNext(extra)
        XCTAssertEqual(queue.current?.id, "2")
        XCTAssertEqual(queue.upcoming.map(\.id), ["99", "3"])
    }

    func testInsertNextOfEarlierSongKeepsCurrentTrack() {
        var queue = PlaybackQueue(songs: songs, startingAt: 3)
        queue.insertNext(songs[1])
        XCTAssertEqual(queue.current?.id, "4")
        XCTAssertEqual(queue.upcoming.map(\.id), ["2", "5"])
        XCTAssertEqual(queue.count, 5)
    }

    func testJumpFindsSongInShuffledOrder() {
        var queue = PlaybackQueue(songs: songs, startingAt: 0, shuffle: true)
        queue.jump(toSongID: "5")
        XCTAssertEqual(queue.current?.id, "5")
        XCTAssertEqual(queue.currentPosition, queue.cursor.map { $0 + 1 })
    }

    func testMovePreservesCurrentTrackAndChangesPlaybackOrder() {
        var queue = PlaybackQueue(songs: songs, startingAt: 2)
        XCTAssertTrue(queue.move(songID: "5", before: "2"))
        XCTAssertEqual(queue.current?.id, "3")
        XCTAssertEqual(
            queue.order.compactMap { queue.songs.indices.contains($0) ? queue.songs[$0].id : nil },
            ["1", "5", "2", "3", "4"]
        )
    }

    func testSnapshotRoundTripPreservesShuffleOrderAndPosition() throws {
        let queue = PlaybackQueue(songs: songs, startingAt: 3, shuffle: true, repeatMode: .all)
        let snapshot = PlaybackSnapshot(queue: queue, position: 27.5)
        let restored = try JSONDecoder().decode(
            PlaybackSnapshot.self,
            from: JSONEncoder().encode(snapshot)
        )
        XCTAssertEqual(restored, snapshot)
        XCTAssertEqual(restored.queue.order, queue.order)
    }
}
