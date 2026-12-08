import SwiftUI
import SynoMusicCore
import UIKit

struct PlaylistCoverArt: View {
    let playlist: Playlist
    var size: CGFloat
    var cornerRadius: CGFloat = 14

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
                Text("\(max(playlist.songCount, 0))")
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(.black.opacity(0.35))
            .clipShape(Capsule())
            .padding(8)
        }
        .overlay(alignment: .topTrailing) {
            if playlist.kind == .smart || playlist.kind == .local {
                Text(playlist.kind == .local ? "自建" : "智能")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(playlist.kind == .local ? Color.blue : AppTheme.accent)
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
                .frame(height: 38, alignment: .topLeading)
            Text(
                playlist.isFavorites
                    ? "本地收藏"
                    : playlist.isLocal ? "自建歌单" : "群晖歌单"
            )
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.tertiaryText(scheme))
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
            Text("\(playlist.songCount) 首\(playlist.isLocal ? " · 本机" : "")")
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

    var body: some View {
        Group {
            if let artistImage {
                Image(uiImage: artistImage)
                    .resizable()
                    .scaledToFill()
            } else if let song = coverSong {
                SongLeadingArtwork(song: song, cornerRadius: size / 2)
            } else {
                StaticArtwork(
                    seed: StableHash.seed(artist.name),
                    title: artist.name,
                    cornerRadius: size / 2
                )
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(
            Circle().strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
        )
        .task(id: artist.id) {
            artistImage = nil
            guard let url = await model.artistPhotoURL(for: artist),
                  let image = await CoverImageCache.shared.image(for: url) else { return }
            guard !Task.isCancelled else { return }
            artistImage = image
        }
    }

    private var coverSong: Song? {
        if let id = artist.coverSongID, let song = model.song(id: id) {
            return song
        }
        return model.artistSongs(artist).first
    }
}

struct ArtistCircleCard: View {
    let artist: Artist
    var size: CGFloat = 66

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 6) {
            ArtistAvatar(artist: artist, size: size)
            Text(artist.displayName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppTheme.primaryText(scheme))
                .lineLimit(1)
                .frame(width: size + 8)
        }
    }
}

struct AlbumCard: View {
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
            Text(album.displayName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText(scheme))
                .lineLimit(1)
            Text(album.displayArtist)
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
