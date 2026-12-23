import SwiftUI
import SynoMusicCore

/// Heading used by every home section. The trailing view is an optional link to
/// the complete collection.
struct HomeSectionHeader<Trailing: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var trailing: () -> Trailing

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(AppTheme.primaryText(scheme))
            Spacer(minLength: 8)
            trailing()
        }
    }
}

/// Secondary "See all ›" affordance shared by the section headers.
struct HomeSectionActionLabel: View {
    let title: LocalizedStringKey

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 3) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(AppTheme.secondaryText(scheme))
        .padding(.vertical, 6)
        .padding(.leading, 8)
        .contentShape(Rectangle())
    }
}

// MARK: - Playlists

/// Compact square playlist cover. Unlike the library grid this variant does
/// not draw a count badge: the count is part of the two-line caption instead.
struct HomePlaylistCard: View {
    let playlist: Playlist
    var width: CGFloat = 106

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let song = coverSong {
                    SongArtwork(song: song, cornerRadius: 12)
                } else {
                    StaticArtwork(
                        seed: StableHash.seed(playlist.displayName + playlist.id),
                        title: playlist.displayName,
                        cornerRadius: 12
                    )
                }
            }
            .frame(width: width, height: width)

            Text(playlist.displayName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText(scheme))
                .lineLimit(1)
                .padding(.top, 6)
            Text("\(playlist.songCount) songs")
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.secondaryText(scheme))
                .lineLimit(1)
                .padding(.top, 2)
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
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

// MARK: - Albums

struct HomeAlbumCard: View {
    let album: Album
    var width: CGFloat = 106

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let song = model.representativeSong(for: album) {
                    SongArtwork(song: song, cornerRadius: 12)
                } else {
                    StaticArtwork(
                        seed: StableHash.seed(album.name),
                        title: album.name,
                        cornerRadius: 12
                    )
                }
            }
            .frame(width: width, height: width)

            Text(album.displayName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText(scheme))
                .lineLimit(1)
                .padding(.top, 6)
            Text(verbatim: metadataLine)
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.secondaryText(scheme))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .allowsTightening(true)
                .padding(.top, 2)
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var metadataLine: String {
        var parts: [String] = []
        let artist = album.displayArtist
        if !artist.isEmpty { parts.append(artist) }
        if let year = album.year, year > 0 { parts.append(String(year)) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Artists

struct HomeArtistCard: View {
    let artist: Artist
    var size: CGFloat = 64

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            ArtistAvatar(artist: artist, size: size)
            Text(artist.displayName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText(scheme))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.top, 6)
            Text("\(artist.songCount) songs")
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.secondaryText(scheme))
                .lineLimit(1)
                .padding(.top, 2)
        }
        .frame(width: size + 14)
        .contentShape(Rectangle())
    }
}
