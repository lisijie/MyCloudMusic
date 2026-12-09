import SwiftUI
import SynoMusicCore

struct PlaylistsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var isCreating = false
    @State private var newPlaylistName = ""
    @State private var pendingDeletion: Playlist?
    @State private var isConfirmingDelete = false

    private let columns = [
        GridItem(.flexible(), spacing: 14, alignment: .top),
        GridItem(.flexible(), spacing: 14, alignment: .top)
    ]

    private var playlists: [Playlist] {
        model.playlists
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                header
                shortcuts
                playlistSection

                Text(model.connection.isDemo
                    ? "演示歌单仅保存在本机。"
                    : model.playlistsAreLocalOnly
                        ? "当前账号没有歌单写入权限，自建歌单仅保存在本机。权限变更后可下拉刷新重试。"
                        : "自建歌单会在账号有权限时同步到群晖；同步失败可下拉刷新重试。")
                    .font(.system(size: 10))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
                    .padding(.top, 2)
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.refresh() }
        .alert("新建歌单", isPresented: $isCreating) {
            TextField("给歌单取个名字", text: $newPlaylistName)
            Button("取消", role: .cancel) {}
            Button("创建") {
                let name = newPlaylistName
                newPlaylistName = ""
                Task { await model.createPlaylist(named: name) }
            }
        } message: {
            Text("把不同心情的歌收在一起。")
        }
        .confirmationDialog(
            pendingDeletion.map { "删除「\($0.displayName)」？" } ?? "删除歌单？",
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("删除歌单", role: .destructive) {
                guard let playlist = pendingDeletion else { return }
                pendingDeletion = nil
                Task { await model.deletePlaylist(playlist) }
            }
            Button("取消", role: .cancel) {
                pendingDeletion = nil
            }
        } message: {
            Text(model.connection.isDemo
                ? "只会删除演示歌单，歌曲不会受影响。"
                : "有写入权限时，删除会同步到群晖；无权限时仅删除本机副本。歌曲文件不会受影响。")
        }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text("歌单")
                    .font(.system(size: 32, weight: .heavy, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                Text("收藏你的每一种心情")
                    .font(.system(size: 13))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
            }
            Spacer()
            Button {
                presentCreator()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(AppTheme.primaryText(scheme))
                    .clipShape(Circle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("新建歌单")
            .accessibilityIdentifier("createPlaylist")
        }
        .padding(.top, 4)
    }

    private var shortcuts: some View {
        LazyVGrid(columns: columns, spacing: 14) {
            NavigationLink {
                AllAlbumsView()
            } label: {
                PlaylistShortcutCard(
                    title: "所有专辑",
                    count: model.albums.count,
                    countUnit: "张",
                    icon: "rectangle.stack.fill",
                    colors: [Color(hex: 0xF45D67), Color(hex: 0xEF7A6F)]
                )
            }
            .accessibilityIdentifier("allAlbumsShortcut")

            NavigationLink {
                SmartSongCollectionView(
                    title: "最近播放",
                    subtitle: "最近听过的歌曲",
                    icon: "clock.fill",
                    colors: [Color(hex: 0x34445F), Color(hex: 0x6888AE)],
                    songs: model.recentSongs,
                    emptyTitle: "还没有播放记录",
                    emptyMessage: "播放一首歌曲后，最近听过的音乐会自动出现在这里。"
                )
            } label: {
                PlaylistShortcutCard(
                    title: "最近播放",
                    count: model.recentSongs.count,
                    icon: "clock.fill",
                    colors: [Color(hex: 0x34445F), Color(hex: 0x6888AE)]
                )
            }

            NavigationLink {
                AllSongsView()
            } label: {
                PlaylistShortcutCard(
                    title: "NAS 曲库",
                    count: model.songs.count,
                    icon: "externaldrive.fill",
                    colors: [Color(hex: 0x2E67D1), Color(hex: 0x5CA3E8)]
                )
            }

            NavigationLink {
                SmartSongCollectionView(
                    title: "本地缓存",
                    subtitle: "保存在设备上的歌曲",
                    icon: "internaldrive.fill",
                    colors: [Color(hex: 0x506E5B), Color(hex: 0x94B59A)],
                    songs: model.localSongs,
                    emptyTitle: "还没有本地缓存",
                    emptyMessage: "播放过的歌曲会自动缓存到本机，并在这里显示。"
                )
            } label: {
                PlaylistShortcutCard(
                    title: "本地缓存",
                    count: model.localSongs.count,
                    icon: "internaldrive.fill",
                    colors: [Color(hex: 0x506E5B), Color(hex: 0x94B59A)]
                )
            }
        }
        .buttonStyle(.plain)
    }

    private var playlistSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("我的歌单")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                Spacer()
                Button(action: presentCreator) {
                    Label("新建", systemImage: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                }
                .buttonStyle(.plain)
            }

            if playlists.isEmpty {
                Button(action: presentCreator) {
                    HStack(spacing: 14) {
                        Image(systemName: "plus")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(AppTheme.accent)
                            .frame(width: 54, height: 54)
                            .background(AppTheme.accent.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))

                        VStack(alignment: .leading, spacing: 4) {
                            Text("创建你的第一张歌单")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AppTheme.primaryText(scheme))
                            Text("把不同心情的歌收在一起")
                                .font(.system(size: 11))
                                .foregroundStyle(AppTheme.secondaryText(scheme))
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AppTheme.tertiaryText(scheme))
                    }
                    .padding(12)
                    .cardStyle(scheme, radius: 18)
                }
                .buttonStyle(.plain)
            } else {
                VStack(spacing: 10) {
                    ForEach(playlists) { playlist in
                        NavigationLink(value: Route.playlist(playlist)) {
                            MyPlaylistRow(playlist: playlist)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if playlist.isLocal {
                                Button(role: .destructive) {
                                    pendingDeletion = playlist
                                    isConfirmingDelete = true
                                } label: {
                                    Label("删除歌单", systemImage: "trash")
                                }
                            }
                        }
                        .accessibilityIdentifier("gridPlaylist-\(playlist.id)")
                    }
                }
            }
        }
    }

    private func presentCreator() {
        newPlaylistName = ""
        isCreating = true
    }
}

private struct PlaylistShortcutCard: View {
    let title: String
    let count: Int
    var countUnit: String = "首"
    let icon: String
    let colors: [Color]

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: colors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Circle()
                .fill(Color.white.opacity(0.15))
                .frame(width: 92, height: 92)
                .offset(x: 98, y: -18)
            Circle()
                .fill(Color.white.opacity(0.10))
                .frame(width: 58, height: 58)
                .offset(x: 120, y: 24)

            VStack(alignment: .leading, spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
                Spacer()
                Text(title)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("\(count) \(countUnit)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.68))
            }
            .padding(16)
        }
        .frame(height: 128)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: colors.last?.opacity(0.18) ?? .clear, radius: 12, y: 7)
    }
}

private struct MyPlaylistRow: View {
    let playlist: Playlist
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 13) {
            PlaylistCoverArt(playlist: playlist, size: 58, cornerRadius: 14, showTypeBadge: false)

            VStack(alignment: .leading, spacing: 5) {
                Text(playlist.displayName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Text("\(playlist.songCount) 首")
                    Text("·")
                    Text(sourceLabel)
                        .foregroundStyle(playlist.isLocal ? AppTheme.accent : AppTheme.tertiaryText(scheme))
                }
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.secondaryText(scheme))
            }

            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.tertiaryText(scheme))
        }
        .padding(10)
        .cardStyle(scheme, radius: 18)
    }

    private var sourceLabel: String {
        if playlist.isLocal { return "本地" }
        if playlist.kind == .smart { return "智能歌单" }
        return "群晖歌单"
    }
}
