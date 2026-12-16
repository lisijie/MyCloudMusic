import XCTest
@testable import SynoMusicCore

final class MusicSearchIndexTests: XCTestCase {
    private let songs = [
        Song(id: "1", title: "晴天", artist: "周杰伦", album: "叶惠美", genre: "流行"),
        Song(id: "2", title: "夜曲", artist: "周杰伦", album: "十一月的萧邦"),
        Song(id: "3", title: "Déjà Vu", artist: "Beyoncé", album: "B'Day")
    ]

    func testSearchMatchesChinesePinyinAndInitials() throws {
        let index = MusicSearchIndex(library: MusicLibrary(songs: songs, playlists: []))

        XCTAssertEqual(try index.search("qing tian").songs.map(\.id), ["1"])
        XCTAssertEqual(try index.search("zjl").songs.map(\.id), ["1", "2"])
        XCTAssertEqual(try index.search("yehuimei").songs.map(\.id), ["1"])
    }

    func testSearchMatchesTraditionalAndSimplifiedChineseThroughTransliteration() throws {
        let index = MusicSearchIndex(library: MusicLibrary(songs: songs, playlists: []))

        XCTAssertEqual(try index.search("葉惠美").songs.map(\.id), ["1"])
    }

    func testSearchFoldsCaseWidthAndDiacritics() throws {
        let index = MusicSearchIndex(library: MusicLibrary(songs: songs, playlists: []))

        XCTAssertEqual(try index.search("DEJA").songs.map(\.id), ["3"])
        XCTAssertEqual(try index.search("beyonce").songs.map(\.id), ["3"])
    }

    func testSearchIncludesAlbumsArtistsAndProvidedPlaylists() throws {
        let playlist = Playlist(id: "favorites", name: "通勤收藏", songCount: 3)
        let library = MusicLibrary(songs: songs, playlists: [])
        let results = try MusicSearchIndex(library: library, playlists: [playlist]).search("通勤")

        XCTAssertEqual(results.playlists.map(\.id), ["favorites"])
        XCTAssertTrue(results.songs.isEmpty)
    }

    func testLargeLibrarySearch() throws {
        try measureSearch(size: 10_000)
        try measureSearch(size: 50_000)
    }

    private func measureSearch(size: Int) throws {
        let largeLibrary = MusicLibrary(
            songs: (0..<size).map { index in
                Song(
                    id: String(index),
                    title: index == 9_999 ? "唯一命中目标" : "曲目 \(index)",
                    artist: "歌手 \(index % 200)",
                    album: "专辑 \(index % 500)"
                )
            },
            playlists: []
        )
        let buildStart = ContinuousClock.now
        let index = MusicSearchIndex(library: largeLibrary)
        let build = buildStart.duration(to: .now)

        let startedAt = ContinuousClock.now
        let results = try index.search("唯一命中目标")
        let elapsed = startedAt.duration(to: .now)

        XCTAssertEqual(results.songs.map(\.id), ["9999"])
        let missStart = ContinuousClock.now
        let missing = try index.search("nosuchsong")
        let miss = missStart.duration(to: .now)
        XCTAssertTrue(missing.songs.isEmpty)
        print("Search benchmark: \(size) build=\(build) hit=\(elapsed) miss=\(miss)")
    }
}
