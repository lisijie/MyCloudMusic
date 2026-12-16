import XCTest
@testable import SynoMusicCore

final class ArtworkManifestTests: XCTestCase {
    func testManifestIncludesUnvisitedSongsSharedAlbumArtistsAndPlaylistOnlyCover() {
        let songs = [
            Song(id: "one", title: "One", artist: "Singer", album: "Album", coverID: "embedded"),
            Song(id: "two", title: "Two", artist: "Singer", album: "Album")
        ]
        let library = MusicLibrary(songs: songs, playlists: [
            Playlist(id: "playlist", name: "List", songCount: 1, coverSongID: "outside-page")
        ])
        let manifest = library.artworkSources
        XCTAssertTrue(manifest.contains(.song(id: "one")))
        XCTAssertTrue(manifest.contains(.song(id: "two")))
        XCTAssertTrue(manifest.contains(.song(id: "embedded")))
        XCTAssertTrue(manifest.contains(.song(id: "outside-page")))
        XCTAssertTrue(manifest.contains(.album(name: "Album", artist: "Singer")))
        XCTAssertTrue(manifest.contains(.artist(name: "Singer")))
        XCTAssertEqual(manifest.count, Set(manifest).count)
        let summary = LibrarySummary(library)
        XCTAssertEqual(manifest, summary.artworkSources)
        XCTAssertEqual(summary.albums(for: summary.artists[0], in: library), library.albums)
        XCTAssertEqual(summary.songsByID["one"], songs.first)
        XCTAssertEqual(summary.recentlyAdded, Array(songs.reversed()))
    }
}
