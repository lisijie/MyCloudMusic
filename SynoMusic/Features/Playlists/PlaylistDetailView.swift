import SwiftUI
import SynoMusicCore

struct DetailBackdrop: View {
    let seed: UInt64
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = ArtworkPalette.palette(for: seed)
        ZStack(alignment: .top) {
            AppTheme.background(scheme)
            LinearGradient(
                colors: [
                    Color(uiColor: palette.start).opacity(scheme == .dark ? 0.32 : 0.20),
                    Color(uiColor: palette.mid).opacity(scheme == .dark ? 0.16 : 0.08),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 400)
            .blur(radius: 20)
        }
        .ignoresSafeArea()
    }
}

struct PlaylistDetailView: View {
    let playlist: Playlist

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var songs: [Song] = []
    @State private var didLoad = false

    private var currentPlaylist: Playlist {
        if playlist.isFavorites {
            return model.favoritesPlaylist
        }
        return model.playlist(withID: playlist.id) ?? playlist
    }

    private var displaySongs: [Song] {
        playlist.isFavorites ? model.favorites : songs
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                actions

                if !didLoad {
                    HStack(spacing: 8) {
                        ProgressView().tint(AppTheme.accent)
                        Text("正在从 Audio Station 加载歌单…")
                            .font(.system(size: 12))
                            .foregroundStyle(AppTheme.secondaryText(scheme))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                } else if displaySongs.isEmpty {
                    EmptyStateView(
                        icon: "music.note.list",
                        title: "歌单里还没有歌曲",
                        message: playlist.isFavorites
                            ? "在歌曲列表点击爱心，把喜欢的音乐收进这里。"
                            : "在群晖 Audio Station 中为这个歌单添加歌曲后，重新进入即可看到。"
                    )
                } else {
                    songList
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .background(DetailBackdrop(seed: StableHash.seed(currentPlaylist.displayName)))
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task(id: playlist.id) {
            await load()
        }
        .onChange(of: model.favorites) { _, _ in
            if playlist.isFavorites { songs = model.favorites }
        }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 16) {
            ZStack {
                PlaylistCoverArt(playlist: currentPlaylist, size: 124, cornerRadius: 18)
                if playlist.isFavorites {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(.black.opacity(0.28))
                        .clipShape(Circle())
                }
            }
            .shadow(color: .black.opacity(0.22), radius: 16, y: 8)

            VStack(alignment: .leading, spacing: 6) {
                Text(currentPlaylist.displayName)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                HStack(spacing: 6) {
                    Text(playlist.isFavorites ? "本机收藏" : currentPlaylist.kind == .smart ? "智能歌单" : "群晖歌单")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(AppTheme.elevated(scheme))
                        .clipShape(Capsule())
                    Text("\(displaySongs.count) 首")
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                }
                Text(TimeFormatting.totalDuration(displaySongs.totalDuration))
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
            }
            .padding(.bottom, 4)
        }
        .padding(.top, 8)
    }

    private var actions: some View {
        HStack(spacing: 10) {
            PlayAllButton {
                model.playAll(displaySongs)
            }
            ShuffleButton {
                model.playAll(displaySongs, shuffled: true)
            }
            Spacer()
            Menu {
                Button {
                    model.addToQueue(displaySongs)
                } label: {
                    Label("加入播放队列", systemImage: "text.badge.plus")
                }
                Button {
                    model.playAll(displaySongs, shuffled: true)
                } label: {
                    Label("随机播放", systemImage: "shuffle")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
                    .frame(width: 38, height: 38)
                    .background(AppTheme.elevated(scheme))
                    .clipShape(Circle())
            }
        }
    }

    private var songList: some View {
        VStack(spacing: 0) {
            ForEach(Array(displaySongs.enumerated()), id: \.element.id) { index, song in
                SongRow(
                    song: song,
                    context: displaySongs,
                    index: index + 1,
                    showCover: false,
                    showAlbum: true
                )
                if song.id != displaySongs.last?.id {
                    Divider().overlay(AppTheme.separator(scheme))
                }
            }
        }
    }

    private func load() async {
        if playlist.isFavorites {
            songs = model.favorites
            didLoad = true
            return
        }
        let loaded = await model.playlistSongs(for: playlist)
        songs = loaded
        didLoad = true
    }
}
