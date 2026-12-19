import Foundation
import XCTest
@testable import SynoMusicCore

final class SynologyParserTests: XCTestCase {
    private func payload(_ json: String) throws -> JSONPayload {
        try SynologyJSON.data(from: SynologyJSON.object(from: Data(json.utf8)))
    }

    func testParsesSongListWithNestedAdditionalMetadata() throws {
        let json = """
        {"success":true,"data":{"offset":0,"total":1,"songs":[
          {"id":12345,"title":"夜航","artist":"晚风电台","album":"夜航","album_artist":"晚风电台",
           "path":"/music/夜航/01 夜航.flac",
           "additional":{
             "song_tag":{"album":"夜航","artist":"晚风电台","album_artist":"晚风电台","track":1,"disc":1,"year":2024,"genre":"电子"},
             "song_audio":{"bitrate":980000,"frequency":44100,"duration":238.5,"codec":"flac","filesize":30000000},
             "song_rating":{"rating":5}
           }}
        ]}}
        """
        let page = SynologyParser.parseSongPage(try payload(json))
        XCTAssertEqual(page.total, 1)
        XCTAssertEqual(page.songs.count, 1)
        let song = try XCTUnwrap(page.songs.first)
        XCTAssertEqual(song.id, "12345")
        XCTAssertEqual(song.title, "夜航")
        XCTAssertEqual(song.album, "夜航")
        XCTAssertEqual(song.duration, 238.5, accuracy: 0.01)
        XCTAssertEqual(song.trackNumber, 1)
        XCTAssertEqual(song.year, 2024)
        XCTAssertEqual(song.genre, "电子")
        XCTAssertEqual(song.bitrate, 980)
        XCTAssertEqual(song.fileExtension, "flac")
        XCTAssertEqual(song.rating, 5)
    }

    func testParsesFallbackFieldsAndStringTrackNumbers() throws {
        let json = """
        {"data":{"total":1,"songs":[
          {"id":"77","artist":"Mori","album":"山雾","path":"/music/Mori/山雾/02 松针.mp3",
           "additional":{"song_tag":{"track":"2/3","disc":"1/1"},
                         "song_audio":{"bitrate":"320000","duration":210000}}}
        ]}}
        """
        let page = SynologyParser.parseSongPage(try payload(json))
        let song = try XCTUnwrap(page.songs.first)
        XCTAssertEqual(song.title, "02 松针")
        XCTAssertEqual(song.trackNumber, 2)
        XCTAssertEqual(song.discNumber, 1)
        XCTAssertEqual(song.bitrate, 320)
        XCTAssertEqual(song.duration, 210, accuracy: 0.01)
        XCTAssertEqual(song.albumArtist, "Mori")
    }

    func testPrefersNestedSongTagArtistOverTopLevelArtist() throws {
        let json = """
        {"data":{"songs":[
          {"id":"1","title":"Track","artist":"Album Artist (top level)","album":"Album",
           "additional":{"song_tag":{"artist":"Track Artist","album_artist":"Album Artist"}}}
        ]}}
        """
        let song = try XCTUnwrap(SynologyParser.parseSongPage(try payload(json)).songs.first)
        XCTAssertEqual(song.artist, "Track Artist")
        XCTAssertEqual(song.albumArtist, "Album Artist")
        XCTAssertEqual(song.effectiveArtist, "Track Artist")
    }


    func testMissingTitleAndPlaylistNameStayEmptyForLocalizedDisplay() throws {
        let songJSON = #"{"data":{"total":1,"songs":[{"id":"1","artist":""}]}}"#
        let song = try XCTUnwrap(SynologyParser.parseSongPage(try payload(songJSON)).songs.first)
        XCTAssertEqual(song.title, "")
        XCTAssertEqual(song.unknownSafeTitle, String(localized: "Unknown Song", bundle: .module))
        XCTAssertEqual(song.unknownSafeArtist, Song.unknownArtistName)

        let playlistJSON = #"{"data":{"playlists":[{"id":"p1","song_count":1}]}}"#
        let playlist = try XCTUnwrap(SynologyParser.parsePlaylists(try payload(playlistJSON)).first)
        XCTAssertEqual(playlist.name, "")
        XCTAssertEqual(playlist.displayName, String(localized: "Untitled Playlist", bundle: .module))
    }

    func testFallsBackToAlbumArtistWhenArtistTagIsMissing() throws {
        let json = """
        {"data":{"songs":[
          {"id":"2","title":"Track","additional":{"song_tag":{"album_artist":"只说专辑的歌手","album":"Album"}}}
        ]}}
        """
        let song = try XCTUnwrap(SynologyParser.parseSongPage(try payload(json)).songs.first)
        XCTAssertEqual(song.artist, "只说专辑的歌手")
        XCTAssertEqual(song.unknownSafeArtist, "只说专辑的歌手")
    }

    func testParsesPlaylists() throws {
        let json = """
        {"success":true,"data":{"total":2,"playlists":[
          {"id":1,"name":"深夜驾驶","song_count":6,"is_smart":false},
          {"id":2,"name":"智能歌单","song_count":12,"type":"smart"}
        ]}}
        """
        let playlists = SynologyParser.parsePlaylists(try payload(json))
        XCTAssertEqual(playlists.count, 2)
        XCTAssertEqual(playlists[0].name, "深夜驾驶")
        XCTAssertEqual(playlists[0].songCount, 6)
        XCTAssertEqual(playlists[0].kind, .normal)
        XCTAssertEqual(playlists[1].kind, .smart)
    }

    func testParsesSongsNestedInPlaylistInfo() throws {
        let json = """
        {"success":true,"data":{"playlist":{"id":1,"name":"深夜驾驶",
          "songs":[{"id":"1","title":"夜航","additional":{"song_tag":{"artist":"晚风电台"}}},
                   {"id":"1","title":"夜航 (duplicate)"}]}}}
        """
        let songs = SynologyParser.parsePlaylistSongs(try payload(json))
        XCTAssertEqual(songs.count, 1)
        XCTAssertEqual(songs.first?.title, "夜航")
    }

    func testParsesSongsFromPlaylistGetInfoPlaylistsAdditional() throws {
        let json = """
        {"success":true,"data":{"playlists":[{"id":"playlist_personal_normal/14","name":"谢霆锋精选",
          "additional":{"songs":[
            {"id":"music_1","title":"夜航","additional":{"song_tag":{"artist":"晚风电台"}}},
            {"id":"music_2","title":"雨后森林"}
          ]}}],"offset":0,"total":1}}
        """
        let songs = SynologyParser.parsePlaylistSongs(try payload(json))
        XCTAssertEqual(songs.map(\.id), ["music_1", "music_2"])
        XCTAssertEqual(songs.first?.title, "夜航")
        XCTAssertEqual(songs.first?.artist, "晚风电台")
    }

    func testParsesLyrics() throws {
        let data = try payload(#"{"success":true,"data":{"lyrics":"[00:01.00]hello"}}"#)
        XCTAssertEqual(SynologyParser.parseLyrics(from: data), "[00:01.00]hello")
    }

    func testParsesAPIInfo() throws {
        let json = """
        {"success":true,"data":{
          "SYNO.AudioStation.Song":{"maxVersion":3,"minVersion":1,"path":"AudioStation/song.cgi","requestFormat":"JSON"},
          "SYNO.AudioStation.Cover":{"maxVersion":2,"minVersion":1,"path":"AudioStation/cover.cgi"}
        }}
        """
        let info = SynologyParser.parseAPIInfo(from: try payload(json))
        XCTAssertEqual(info["SYNO.AudioStation.Song"]?.maxVersion, 3)
        XCTAssertEqual(info["SYNO.AudioStation.Cover"]?.path, "AudioStation/cover.cgi")
    }

    func testAPIErrorEnvelopeThrowsLocalizedError() throws {
        let object = try SynologyJSON.object(from: Data(#"{"success":false,"error":{"code":400}}"#.utf8))
        XCTAssertThrowsError(try SynologyJSON.data(from: object)) { error in
            guard case SynologyError.api(let code, let message) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(code, 400)
            XCTAssertEqual(message, "账号或密码不正确")
        }
    }

    func testAuthParsing() throws {
        let data = try payload(#"{"success":true,"data":{"sid":"SID123","synotoken":"TOKEN","did":"abc"}}"#)
        let auth = try XCTUnwrap(SynologyParser.parseAuth(data, account: "jesse"))
        XCTAssertEqual(auth.sid, "SID123")
        XCTAssertEqual(auth.synoToken, "TOKEN")
    }
}

final class URLBuilderTests: XCTestCase {
    func testBuildsWebAPIPathAndEncodesSpecialCharacters() throws {
        let base = try XCTUnwrap(URL(string: "http://192.168.1.10:5000"))
        let url = SynologyClient.buildURL(
            baseURL: base,
            path: "AudioStation/song.cgi",
            parameters: ["id": "a&b=c", "title": "夜航 02", "offset": "0"]
        )
        let text = url.absoluteString
        XCTAssertTrue(text.hasPrefix("http://192.168.1.10:5000/webapi/AudioStation/song.cgi?"))
        XCTAssertTrue(text.contains("id=a%26b%3Dc"))
        XCTAssertTrue(text.contains("offset=0"))
        XCTAssertTrue(text.contains("title=%E5%A4%9C%E8%88%AA%2002"))
    }

    func testFormEncodingEscapesPlusAndAmpersand() {
        let encoded = SynologyClient.formEncoded(["passwd": "a+b&c=d", "account": "me"])
        XCTAssertEqual(encoded, "account=me&passwd=a%2Bb%26c%3Dd")
    }

    func testBuildsAudioStreamPathInfoBeforeQuery() throws {
        let base = try XCTUnwrap(URL(string: "https://music.example.test:5001"))
        let url = SynologyClient.buildURL(
            baseURL: base,
            path: AudioStationAPI.streamPath,
            pathComponent: "0.ape",
            parameters: ["id": "music_1"]
        )
        XCTAssertTrue(
            url.absoluteString.hasPrefix(
                "https://music.example.test:5001/webapi/AudioStation/stream.cgi/0.ape?"
            )
        )
    }

    func testAPEStreamUsesServerTranscodeToMP3() throws {
        let configuration = ServerConfiguration(
            host: "music.example.test",
            port: 5001,
            useHTTPS: true,
            account: "listener"
        )
        let song = Song(
            id: "music_42",
            title: "CUE Track",
            artist: "Artist",
            album: "Album",
            fileExtension: "ape"
        )
        let source = try SynologyClient.streamSource(
            for: song,
            configuration: configuration,
            authSession: AuthSession(
                sid: "SID",
                synoToken: "TOKEN",
                account: "listener"
            ),
            apiInfo: [:],
            version: 1
        )
        let text = source.url.absoluteString
        XCTAssertTrue(text.contains("/AudioStation/stream.cgi/0.mp3?"))
        XCTAssertTrue(text.contains("method=transcode"))
        XCTAssertTrue(text.contains("format=mp3"))
        XCTAssertTrue(text.contains("bitrate=320000"))
        XCTAssertTrue(text.contains("id=music_42"))
        XCTAssertEqual(source.suggestedFileExtension, "mp3")
    }

    func testFLACStreamStaysDirect() throws {
        let configuration = ServerConfiguration(
            host: "music.example.test",
            port: 5001,
            useHTTPS: true,
            account: "listener"
        )
        let song = Song(
            id: "music_43",
            title: "Track",
            artist: "Artist",
            album: "Album",
            fileExtension: "flac"
        )
        let source = try SynologyClient.streamSource(
            for: song,
            configuration: configuration,
            authSession: AuthSession(sid: "SID", synoToken: nil, account: "listener"),
            apiInfo: [:],
            version: 2
        )
        XCTAssertTrue(source.url.absoluteString.contains("/stream.cgi/0.flac?"))
        XCTAssertTrue(source.url.absoluteString.contains("method=stream"))
        XCTAssertFalse(source.url.absoluteString.contains("transcode"))
        XCTAssertEqual(source.suggestedFileExtension, "flac")
    }
}
