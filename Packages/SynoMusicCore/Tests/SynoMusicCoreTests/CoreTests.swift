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

    func testAlbumsGroupByNameAcrossDifferentTrackAndAlbumArtists() throws {
        let solo = Song(id: "solo", title: "Solo", artist: "A", album: "Night", trackNumber: 1)
        let duet = Song(
            id: "duet", title: "Duet", artist: "A & B", album: " night ",
            albumArtist: "B", trackNumber: 2
        )
        let other = Song(id: "other", title: "Other", artist: "A", album: "Day")
        let library = MusicLibrary(songs: [duet, solo, other], playlists: [])

        XCTAssertEqual(library.albums.count, 2)
        let album = try XCTUnwrap(library.albums.first { $0.id == "night" })
        XCTAssertEqual(album.songCount, 2)
        XCTAssertEqual(library.songs(inAlbum: album).map(\.id), ["solo", "duet"])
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

    func testDailyMixBalancesListeningHistoryAndDiscovery() {
        let now = Date()
        var history = HomeListening()
        var songs = [Song]()
        for group in ["recent", "old", "unheard", "added"] {
            for index in 0..<20 {
                let song = Song(id: "\(group)-\(index)", title: "", artist: group, album: "",
                                addedAt: group == "added" ? now : nil)
                songs.append(song)
                if group == "recent" || group == "old" {
                    let date = group == "old" ? now.addingTimeInterval(-100 * 86400) : now
                    history.add(song, count: 5, lastPlayed: date, now: now, plays: 5)
                }
            }
        }
        let mix = DailyMix.songs(from: songs, date: now, history: history)
        XCTAssertEqual(Set(mix.map(\.id)).count, 30)
        XCTAssertEqual(Dictionary(grouping: mix, by: \.artist).mapValues(\.count),
                       ["recent": 12, "old": 7, "unheard": 6, "added": 5])
        XCTAssertEqual(DailyMix.songs(from: [songs[0], songs[0], songs[1]]).count, 2)
    }

    func testRoamDefersRecentTracksAndSeparatesArtists() {
        let songs = (0..<10).map { Song(id: String($0), title: "", artist: String($0 % 2), album: "") }
        let mix = DailyMix.roam(from: songs + songs, recent: Array(songs.prefix(2)))
        XCTAssertEqual(Set(mix.map(\.id)).count, 10)
        XCTAssertEqual(mix.count, 10)
        XCTAssertEqual(Set(mix.suffix(2).map(\.id)), ["0", "1"])
        XCTAssertNotEqual(mix.first?.artist, songs[0].artist)
        XCTAssertTrue(zip(mix, mix.dropFirst()).allSatisfy { $0.artist != $1.artist })
        XCTAssertEqual(DailyMix.roam(from: [songs[0]], recent: songs), [songs[0]])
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

final class SongArtworkSourceTests: XCTestCase {
    func testArtworkSourcesPreferSongThenAlbumThenArtist() {
        let song = Song(
            id: "song-1",
            title: "Track",
            artist: "Track Artist",
            album: "Album",
            albumArtist: "Album Artist",
            coverID: "cover-1"
        )

        XCTAssertEqual(
            song.artworkSources,
            [
                .song(id: "song-1"),
                .song(id: "cover-1"),
                .album(name: "Album", artist: "Album Artist"),
                .artist(name: "Track Artist")
            ]
        )
    }

    func testArtworkSourcesSkipMissingAlbumAndUseAlbumArtistFallback() {
        let song = Song(
            id: "song-2",
            title: "Track",
            artist: "",
            album: "",
            albumArtist: "Album Artist",
            coverID: "song-2"
        )

        XCTAssertEqual(
            song.artworkSources,
            [
                .song(id: "song-2"),
                .artist(name: "Album Artist")
            ]
        )
    }
}

final class SongPlaybackFormatTests: XCTestCase {
    func testUnsupportedSourceFormatsRequestServerTranscoding() {
        let ape = Song(
            id: "ape",
            title: "Track",
            artist: "Artist",
            album: "Album",
            fileExtension: "ape"
        )
        let flac = Song(
            id: "flac",
            title: "Track",
            artist: "Artist",
            album: "Album",
            fileExtension: "flac"
        )
        let codecOnly = Song(
            id: "codec",
            title: "Track",
            artist: "Artist",
            album: "Album",
            codec: "Monkey's Audio"
        )

        XCTAssertTrue(ape.requiresServerTranscoding)
        XCTAssertFalse(flac.requiresServerTranscoding)
        XCTAssertFalse(codecOnly.requiresServerTranscoding)
    }
}

final class LibraryDeduplicationTests: XCTestCase {
    private func song(
        id: String,
        title: String = "Midnight Drive",
        artist: String = "Neon Harbor",
        album: String = "Midnight Drive",
        duration: TimeInterval = 113,
        track: Int = 1
    ) -> Song {
        Song(
            id: id,
            title: title,
            artist: artist,
            album: album,
            albumArtist: artist,
            duration: duration,
            trackNumber: track,
            discNumber: 1
        )
    }

    func testCopiesFromMultipleFoldersCollapseIntoOneRow() {
        let library = MusicLibrary(
            songs: [
                song(id: "shared/1.flac"),
                song(id: "personal/1.flac"),
                song(id: "shared/2.flac", title: "Chrome Hearts", track: 2)
            ],
            playlists: []
        )

        XCTAssertEqual(library.songs.map(\.id), ["shared/1.flac", "shared/2.flac"])
        let artist = library.artists.first { $0.name == "Neon Harbor" }
        XCTAssertEqual(artist?.songCount, 2)
        XCTAssertEqual(library.songs(byArtistName: "Neon Harbor").map(\.id), ["shared/1.flac", "shared/2.flac"])
    }

    func testSameTitleOnDifferentAlbumsIsKept() {
        let library = MusicLibrary(
            songs: [
                song(id: "studio"),
                song(id: "live", album: "Midnight Drive (Live)")
            ],
            playlists: []
        )

        XCTAssertEqual(library.songs.map(\.id), ["studio", "live"])
    }

    func testDuplicateIDsAreCollapsed() {
        let library = MusicLibrary(songs: [song(id: "same"), song(id: "same")], playlists: [])
        XCTAssertEqual(library.songs.count, 1)
    }
}
