import XCTest
@testable import SynoMusicCore

final class OnlineLyricsTests: XCTestCase {
    private let song = Song(
        id: "local-1",
        title: "夜航",
        artist: "晚风电台",
        album: "夜航",
        duration: 215
    )

    func testSelectsClosestDurationAndPrefersSyncedLyrics() {
        let wrongVersion = LRCLIBCandidate(
            trackName: "夜航",
            artistName: "晚风电台",
            albumName: "夜航",
            duration: 260,
            plainLyrics: "错误版本"
        )
        let rightVersion = LRCLIBCandidate(
            trackName: "夜航",
            artistName: "晚风电台",
            albumName: "夜航",
            duration: 215,
            syncedLyrics: "[00:01.00]第一句\n[00:05.00]第二句"
        )

        let lyrics = LRCLIBLyricsProvider.bestMatch(
            in: [wrongVersion, rightVersion],
            for: song
        )

        XCTAssertEqual(lyrics?.lines.count, 2)
        XCTAssertEqual(lyrics?.lines.first?.text, "第一句")
        XCTAssertTrue(lyrics?.isSynced == true)
    }

    func testFallsBackToPlainLyrics() {
        let candidate = LRCLIBCandidate(
            trackName: "夜航（现场版）",
            artistName: "晚风电台",
            albumName: "夜航",
            duration: 215,
            plainLyrics: "第一行\n第二行"
        )

        let lyrics = LRCLIBLyricsProvider.bestMatch(in: [candidate], for: song)

        XCTAssertEqual(lyrics?.plainText, "第一行\n第二行")
        XCTAssertEqual(lyrics?.lines.count, 0)
    }

    func testRejectsInstrumentalAndWrongArtistMatches() {
        let instrumental = LRCLIBCandidate(
            trackName: "夜航",
            artistName: "晚风电台",
            albumName: "夜航",
            duration: 215,
            instrumental: true,
            syncedLyrics: "[00:01.00]纯音乐"
        )
        let wrongArtist = LRCLIBCandidate(
            trackName: "夜航",
            artistName: "另一个歌手",
            albumName: "另一张专辑",
            duration: 215,
            plainLyrics: "错误歌词"
        )

        XCTAssertNil(LRCLIBLyricsProvider.bestMatch(in: [instrumental, wrongArtist], for: song))
    }

    func testCachePersistsSuccessfulLyricsAcrossInstances() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SynoMusicLyricsTests-\(UUID().uuidString)")
        let fileURL = directory.appendingPathComponent("cache.json")
        defer { try? FileManager.default.removeItem(at: directory) }

        let lyrics = LRCParser.parse("[00:01.00]第一句\n[00:05.00]第二句")
        let key = LRCLIBLyricsProvider.cacheKey(for: song)
        let first = OnlineLyricsCache(fileURL: fileURL)
        await first.store(lyrics, forKey: key)

        let reloaded = OnlineLyricsCache(fileURL: fileURL)
        let cached = await reloaded.lyrics(forKey: key)

        XCTAssertEqual(cached, lyrics)
    }

}
