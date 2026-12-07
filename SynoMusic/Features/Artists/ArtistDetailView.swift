import SwiftUI
import SynoMusicCore

struct ArtistDetailView: View {
    let artist: Artist

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    private var songs: [Song] { model.artistSongs(artist) }
    private var albums: [Album] { model.artistAlbums(artist) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                actionRow
                topSongs
                if !albums.isEmpty { albumSection }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .background(DetailBackdrop(seed: StableHash.seed(artist.name)))
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
    }

    private var header: some View {
        VStack(spacing: 12) {
            ArtistAvatar(artist: artist, size: 92)
                .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
            VStack(spacing: 4) {
                Text(artist.displayName)
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                    .multilineTextAlignment(.center)
                Text("\(artist.songCount) 首歌曲 · \(artist.albumCount) 张专辑")
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 14)
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            PlayAllButton { model.playArtist(artist) }
            ShuffleButton { model.playArtist(artist, shuffled: true) }
            Spacer()
            NavigationLink(value: Route.artistSongs(artist)) {
                HStack(spacing: 4) {
                    Text("全部歌曲")
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppTheme.secondaryText(scheme))
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(AppTheme.elevated(scheme))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var topSongs: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "热门歌曲")
            VStack(spacing: 0) {
                let top = Array(songs.prefix(10))
                ForEach(Array(top.enumerated()), id: \.element.id) { index, song in
                    SongRow(
                        song: song,
                        context: songs,
                        index: index + 1,
                        showCover: false,
                        showAlbum: true
                    )
                    if song.id != top.last?.id {
                        Divider().overlay(AppTheme.separator(scheme))
                    }
                }
            }
        }
    }

    private var albumSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "专辑")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(albums) { album in
                        NavigationLink(value: Route.album(album)) {
                            AlbumCard(album: album, width: 126)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

struct ArtistSongsView: View {
    let artist: Artist

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""

    private var songs: [Song] {
        let all = model.artistSongs(artist)
        guard !query.isEmpty else { return all }
        return all.filter { $0.matches(query) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    ArtistAvatar(artist: artist, size: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(artist.name)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(AppTheme.primaryText(scheme))
                        Text("\(model.artistSongs(artist).count) 首歌曲")
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.secondaryText(scheme))
                    }
                    Spacer()
                }
                .padding(.top, 6)

                InlineSearchField(text: $query, placeholder: "在 \(artist.name) 的歌曲中搜索")

                HStack(spacing: 10) {
                    PlayAllButton { model.playAll(songs) }
                    ShuffleButton { model.playAll(songs, shuffled: true) }
                    Spacer()
                }

                VStack(spacing: 0) {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                        SongRow(song: song, context: songs, index: index + 1, showCover: false, showAlbum: true)
                        if song.id != songs.last?.id {
                            Divider().overlay(AppTheme.separator(scheme))
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .navigationTitle(artist.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
