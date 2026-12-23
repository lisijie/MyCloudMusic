import XCTest
import SynoMusicCore

final class RecentlyAddedTests: XCTestCase {
    func testRefreshPreservesFirstSeenDatesAndRanksNewSongsFirst() {
        let old = Song(id: "1", title: "Old", artist: "A", album: "B")
        let new = Song(id: "2", title: "New", artist: "A", album: "B")
        let start = Date(timeIntervalSince1970: 100)
        let previous = MusicLibrary(songs: [old], playlists: [], syncedAt: start)
        var current = MusicLibrary(songs: [old, new], playlists: [], syncedAt: start.addingTimeInterval(10))
        current.fillMissingAddedDates(previous: previous)
        var next = MusicLibrary(songs: [new, old], playlists: [])
        next.fillMissingAddedDates(previous: current)
        XCTAssertEqual(next.songs.map(\.addedAt), [current.syncedAt, start])
        XCTAssertEqual(LibrarySummary(current).recentlyAdded.map(\.id), ["2", "1"])
    }
}

final class DemoRecentlyAddedTests: XCTestCase {
    func testDemoLibraryShipsWithFreshAddedDates() throws {
        let library = DemoContent.library
        XCTAssertEqual(library.songs.compactMap(\.addedAt).count, library.songs.count)
        let summary = LibrarySummary(library)
        XCTAssertEqual(summary.recentlyAdded.map(\.id), ["demo-15", "demo-14", "demo-13", "demo-12"])
        let newest = try XCTUnwrap(library.songs.compactMap(\.addedAt).max())
        XCTAssertLessThan(newest, Date())
        XCTAssertGreaterThan(newest, Date().addingTimeInterval(-3 * 3600))
    }
}
