import XCTest
@testable import SynoMusicCore

final class ArtworkSelectionTests: XCTestCase {
    private func song(
        id: String,
        album: String,
        artist: String = "Artist",
        albumArtist: String? = nil,
        coverID: String? = nil
    ) -> Song {
        Song(
            id: id,
            title: "Song \(id)",
            artist: artist,
            album: album,
            albumArtist: albumArtist,
            coverID: coverID
        )
    }

    func testDistinctArtworkSongsPicksOneSongPerAlbum() {
        let songs = [
            song(id: "1", album: "Night Flight"),
            song(id: "2", album: "Night Flight"),
            song(id: "3", album: "Night Flight"),
            song(id: "4", album: "Forest"),
            song(id: "5", album: "Forest"),
            song(id: "6", album: "Midnight Drive"),
            song(id: "7", album: "Midnight Drive"),
            song(id: "8", album: "Paper Plane")
        ]

        let picks = songs.distinctArtworkSongs(limit: 4)

        XCTAssertEqual(picks.map(\.id), ["1", "4", "6", "8"])
        XCTAssertEqual(Set(picks.map(\.artworkGroupKey)).count, 4)
    }

    func testLibrarySummaryCachesHomeArtworkSongs() {
        let songs = [
            song(id: "1", album: "Night Flight"),
            song(id: "2", album: "Night Flight"),
            song(id: "3", album: "Forest"),
            song(id: "4", album: "Midnight Drive"),
            song(id: "5", album: "Paper Plane")
        ]

        let summary = LibrarySummary(MusicLibrary(songs: songs, playlists: []))

        XCTAssertEqual(summary.homeArtworkSongs.map(\.id), ["1", "3", "4", "5"])
    }

    func testDistinctArtworkSongsDoesNotRepeatWhenTwoOrThreeCoversExist() {
        let songs = [
            song(id: "1", album: "Night Flight"),
            song(id: "2", album: "Night Flight"),
            song(id: "3", album: "Forest")
        ]

        let picks = songs.distinctArtworkSongs(limit: 4)

        XCTAssertEqual(picks.map(\.id), ["1", "3"])
    }

    func testDistinctArtworkSongsRepeatsTheOnlyCoverToFillTheCollage() {
        let songs = [
            song(id: "1", album: "Night Flight"),
            song(id: "2", album: "Night Flight"),
            song(id: "3", album: "Night Flight")
        ]

        let picks = songs.distinctArtworkSongs(limit: 4)

        XCTAssertEqual(picks.map(\.id), ["1", "1", "1", "1"])
    }

    func testDistinctArtworkSongsHandlesEmptyLibrary() {
        XCTAssertTrue([Song]().distinctArtworkSongs(limit: 4).isEmpty)
        XCTAssertTrue([song(id: "1", album: "A")].distinctArtworkSongs(limit: 0).isEmpty)
    }

    func testAlbumsWithTheSameNameButDifferentArtistsAreDistinct() {
        let songs = [
            song(id: "1", album: "Greatest Hits", albumArtist: "Artist A"),
            song(id: "2", album: "Greatest Hits", albumArtist: "Artist B")
        ]

        let picks = songs.distinctArtworkSongs(limit: 4)

        XCTAssertEqual(picks.map(\.id), ["1", "2"])
    }

    func testSongsWithoutAlbumMetadataUseTheirCoverID() {
        let songs = [
            song(id: "1", album: "", coverID: "shared-cover"),
            song(id: "2", album: "", coverID: "shared-cover"),
            song(id: "3", album: "", coverID: "another-cover")
        ]

        let picks = songs.distinctArtworkSongs(limit: 4)

        XCTAssertEqual(picks.map(\.id), ["1", "3"])
    }

    func testSongsWithoutAlbumOrCoverStayDistinctBySongID() {
        let songs = [
            song(id: "1", album: ""),
            song(id: "2", album: "")
        ]

        let picks = songs.distinctArtworkSongs(limit: 4)

        XCTAssertEqual(picks.map(\.id), ["1", "2"])
    }

    func testPlaylistEditabilityCoversLocalAndNormalRemotePlaylists() {
        func playlist(_ id: String, _ kind: Playlist.Kind) -> Playlist {
            Playlist(id: id, name: id, songCount: 0, kind: kind)
        }
        XCTAssertTrue(playlist("local", .local).isEditable)
        XCTAssertTrue(playlist("normal", .normal).isEditable)
        XCTAssertFalse(playlist("smart", .smart).isEditable)
        XCTAssertFalse(playlist("favorites", .favorites).isEditable)
        XCTAssertFalse(playlist("demo", .demo).isEditable)
    }
}
