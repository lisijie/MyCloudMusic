import XCTest
@testable import SynoMusicCore

final class LRCParserTests: XCTestCase {
    func testParsesMultipleTimestampsOffsetAndMetadata() {
        let raw = """
        [ti:测试歌曲]
        [ar:测试歌手]
        [offset:+500]
        [00:10.00][00:20.00]副歌
        [00:12.50]主歌
        [01:02.123]结束
        """
        let lyrics = LRCParser.parse(raw)
        XCTAssertEqual(lyrics.title, "测试歌曲")
        XCTAssertEqual(lyrics.artist, "测试歌手")
        XCTAssertTrue(lyrics.isSynced)
        XCTAssertEqual(lyrics.lines.count, 4)
        XCTAssertEqual(lyrics.lines[0].time, 10.5, accuracy: 0.001)
        XCTAssertEqual(lyrics.lines[0].text, "副歌")
        XCTAssertEqual(lyrics.lines[3].time, 62.623, accuracy: 0.001)
    }

    func testCurrentLineLookup() {
        let lyrics = LRCParser.parse("[00:05.00]a\n[00:10.00]b\n[00:15.00]c")
        XCTAssertNil(lyrics.index(at: 1))
        XCTAssertEqual(lyrics.index(at: 5), 0)
        XCTAssertEqual(lyrics.index(at: 12), 1)
        XCTAssertEqual(lyrics.index(at: 100), 2)
    }

    func testPlainTextFallback() {
        let lyrics = LRCParser.parse("第一行\n第二行")
        XCTAssertTrue(lyrics.lines.isEmpty)
        XCTAssertEqual(lyrics.plainText, "第一行\n第二行")
    }

    func testEmptyInput() {
        XCTAssertTrue(LRCParser.parse("").isEmpty)
    }
}

final class LibraryStoreTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SynoMusicTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func song(_ id: String) -> Song {
        Song(id: id, title: "Song \(id)", artist: "A", album: "B", duration: 60)
    }

    func testToggleFavoriteAndReloadFromDisk() async {
        let store = LibraryStore(directory: directory)
        let liked = await store.toggleFavorite(song("1"))
        XCTAssertTrue(liked)
        let isFavorite = await store.isFavorite(song("1"))
        XCTAssertTrue(isFavorite)

        let reloaded = LibraryStore(directory: directory)
        let favorites = await reloaded.favorites()
        XCTAssertEqual(favorites.map(\.id), ["1"])

        let unliked = await reloaded.toggleFavorite(song("1"))
        XCTAssertFalse(unliked)
        let favoritesAfterUnliking = await reloaded.favorites()
        XCTAssertTrue(favoritesAfterUnliking.isEmpty)
    }

    func testRecordPlayDedupesAndOrdersMostRecentFirst() async {
        let store = LibraryStore(directory: directory)
        await store.recordPlay(song("1"))
        await store.recordPlay(song("2"))
        await store.recordPlay(song("1"))
        let recent = await store.recent()
        XCTAssertEqual(recent.map(\.id), ["1", "2"])
        let snapshot = await store.currentSnapshot()
        XCTAssertEqual(snapshot.playCounts["1"], 2)
    }

    func testRecentIsCapped() async {
        let store = LibraryStore(directory: directory)
        for index in 0..<210 {
            await store.recordPlay(song("\(index)"))
        }
        let recent = await store.recent(limit: 500)
        XCTAssertEqual(recent.count, 200)
    }

    func testCorruptFileIsBackedUpAndReset() async throws {
        let url = directory.appendingPathComponent("user-library.json")
        try Data("not json".utf8).write(to: url)
        let store = LibraryStore(directory: directory)
        let favorites = await store.favorites()
        XCTAssertTrue(favorites.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("user-library.corrupt.json").path))
    }
}

final class DemoContentTests: XCTestCase {
    func testDemoLibraryShape() {
        XCTAssertEqual(DemoContent.songs.count, 15)
        XCTAssertEqual(DemoContent.playlists.count, 4)
        XCTAssertEqual(Set(DemoContent.songs.map(\.id)).count, 15)
        for playlist in DemoContent.playlists {
            XCTAssertEqual(DemoContent.songs(in: playlist).count, playlist.songCount)
        }
    }

    func testAlbumAndArtistIndexing() {
        let library = DemoContent.library
        XCTAssertEqual(library.albums.count, 5)
        XCTAssertEqual(library.artists.count, 5)
        let album = library.albums.first { $0.name == "夜航" }!
        XCTAssertEqual(library.songs(inAlbum: album).count, 3)
        XCTAssertEqual(library.songs(byArtist: library.artists.first { $0.name == "晚风电台" }!).count, 3)
    }

    func testLyricsAvailableForKnownDemoSong() {
        let song = DemoContent.song(id: "demo-1")!
        let lyrics = DemoContent.lyrics(for: song)
        XCTAssertNotNil(lyrics)
        XCTAssertGreaterThan(lyrics?.lines.count ?? 0, 5)
    }

    func testWAVHeaderAndPayloadForShortRender() throws {
        let data = try DemoAudioFactory.renderWAV(seed: 42, duration: 0.5)
        XCTAssertGreaterThan(data.count, 44)
        XCTAssertEqual(String(data: data.prefix(4), encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: Data(data[8..<12]), encoding: .ascii), "WAVE")
        let header = Data(data[0..<44])
        let sampleRate = header[24..<28].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        XCTAssertEqual(sampleRate, UInt32(DemoAudioFactory.sampleRate))
        XCTAssertEqual(data.count, 44 + Int(0.5 * Double(DemoAudioFactory.sampleRate)) * 2)
    }

    func testArtistIndexIncludesAlbumArtistOnlySongsAndMatchesCaseInsensitively() {
        let artistOnlySong = Song(
            id: "album-only", title: "Album Only", artist: "", album: "夜航",
            albumArtist: "晚风电台", duration: 100
        )
        let library = MusicLibrary(
            songs: DemoContent.songs + [artistOnlySong],
            playlists: DemoContent.playlists
        )
        let artist = library.artists.first { $0.name == "晚风电台" }
        XCTAssertNotNil(artist)
        XCTAssertEqual(artist?.songCount, 4)
        let songs = library.songs(byArtistName: "晚风电台")
        XCTAssertTrue(songs.contains { $0.id == "album-only" })
        XCTAssertTrue(library.songs(byArtistName: " 晚风电台 ").count == 4)
    }

    func testArtistSectionKeyUsesPinyinForChineseNames() {
        let artists = LibraryIndex.artists(from: DemoContent.songs)
        let lin = artists.first { $0.name == "林间雨" }
        let wan = artists.first { $0.name == "晚风电台" }
        let paper = artists.first { $0.name == "纸飞机乐队" }
        XCTAssertEqual(lin?.sectionKey, "L")
        XCTAssertEqual(wan?.sectionKey, "W")
        XCTAssertEqual(paper?.sectionKey, "Z")
    }

    func testDailyMixIsStableWithinADay() {
        var components = DateComponents()
        components.year = 2026
        components.month = 12
        components.day = 7
        components.timeZone = TimeZone(secondsFromGMT: 0)
        let date = Calendar(identifier: .gregorian).date(from: components)!
        let first = DailyMix.songs(from: DemoContent.songs, date: date, limit: 10)
        let second = DailyMix.songs(from: DemoContent.songs, date: date, limit: 10)
        XCTAssertEqual(first.map(\.id), second.map(\.id))
        XCTAssertEqual(first.count, 10)
    }
}
