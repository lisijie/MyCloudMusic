import SwiftUI
import SynoMusicCore
import UIKit

struct PlaylistCoverArt: View {
    let playlist: Playlist
    var size: CGFloat
    var cornerRadius: CGFloat = 14
    var showTypeBadge: Bool = true

    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let song = coverSong {
                SongArtwork(song: song, cornerRadius: cornerRadius)
            } else {
                StaticArtwork(
                    seed: StableHash.seed(playlist.displayName + playlist.id),
                    title: playlist.displayName,
                    cornerRadius: cornerRadius
                )
            }
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 3) {
                Image(systemName: "play.fill")
                    .font(.system(size: 8, weight: .bold))
                Text(verbatim: "\(max(playlist.songCount, 0))")
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(.black.opacity(0.35))
            .clipShape(Capsule())
            .padding(size <= 60 ? 4 : 8)
        }
        .overlay(alignment: .topTrailing) {
            if showTypeBadge && (playlist.kind == .smart || playlist.kind == .local) {
                Text(playlist.kind == .local ? "Local" : "Smart")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(playlist.kind == .local ? Color.black.opacity(0.35) : AppTheme.accent)
                    .clipShape(Capsule())
                    .padding(8)
            }
        }
    }

    private var coverSong: Song? {
        if playlist.isFavorites {
            return model.favorites.first
        }
        if let id = playlist.coverSongID, let song = model.song(id: id) {
            return song
        }
        return model.playlistSongsCache[playlist.id]?.first
    }
}

struct PlaylistCard: View {
    let playlist: Playlist
    var width: CGFloat = 150

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            PlaylistCoverArt(playlist: playlist, size: width)
            Text(playlist.displayName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText(scheme))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if !playlist.isFavorites {
                Text(playlist.isLocal ? "Local Playlists" : "Synology Playlists")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
            }
        }
        .frame(width: width, alignment: .leading)
    }
}

struct PlaylistGridCard: View {
    let playlist: Playlist

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            PlaylistCoverArt(playlist: playlist, size: 160, cornerRadius: 16)
                .frame(maxWidth: .infinity)
            Text(playlist.displayName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText(scheme))
                .lineLimit(2)
            HStack(spacing: 4) {
                Text("\(playlist.songCount) songs")
                if playlist.isLocal {
                    Text(verbatim: "·")
                    Text("Local")
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(AppTheme.tertiaryText(scheme))
        }
    }
}

struct ArtistAvatar: View {
    let artist: Artist
    var size: CGFloat = 62
    var cornerRadius: CGFloat?
    @Environment(AppModel.self) private var model
    @State private var artistImage: UIImage?
    @Environment(\.displayScale) private var scale
    @State private var loadedArtistID: String?

    var body: some View {
        Group {
            if let artistImage {
                Image(uiImage: artistImage)
                    .resizable()
                    .scaledToFill()
            } else {
                ArtistMonogramArtwork(
                    seed: StableHash.seed(artist.name),
                    title: artist.name
                )
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(
            Circle().strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
        )
        .task(id: "\(artist.id)#\(model.artistVersion(for: artist))") {
            if loadedArtistID != artist.id {
                artistImage = nil
                loadedArtistID = artist.id
            }
            let image = await model.artistImage(for: artist, pixels: Int(ceil(size * scale)))
            guard !Task.isCancelled else { return }
            artistImage = image
        }
    }
}

struct ArtistCircleCard: View {
    @Environment(\.searchHighlight) private var searchHighlight
    let artist: Artist
    var size: CGFloat = 66

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 6) {
            ArtistAvatar(artist: artist, size: size)
            highlightedSearchText(artist.displayName, query: searchHighlight)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppTheme.primaryText(scheme))
                .lineLimit(1)
                .frame(width: size + 8)
        }
    }
}

struct AlbumCard: View {
    @Environment(\.searchHighlight) private var searchHighlight
    let album: Album
    var width: CGFloat = 130

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let song = model.representativeSong(for: album) {
                    SongArtwork(song: song, cornerRadius: 12)
                } else {
                    StaticArtwork(seed: StableHash.seed(album.name), title: album.name, cornerRadius: 12)
                }
            }
            .frame(width: width, height: width)
            highlightedSearchText(album.displayName, query: searchHighlight)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText(scheme))
                .lineLimit(1)
            highlightedSearchText(album.displayArtist, query: searchHighlight)
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.tertiaryText(scheme))
                .lineLimit(1)
        }
        .frame(width: width, alignment: .leading)
    }
}

extension AppModel {
    func representativeSong(for album: Album) -> Song? {
        song(id: album.coverSongID ?? "") ?? songs(inAlbum: album).first
    }
}
