import SwiftUI
import SynoMusicCore

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var showAllAlbums = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                header

                if model.connection.isDemo {
                    demoBanner
                }

                SyncBanner()

                dailyCard
                quickActions

                if model.hasLibrary {
                    playlistSection
                    recentSection
                    albumSection
                    artistSection
                    allSongsEntry
                } else {
                    emptyLibrary
                }

                Text("音频由你的群晖 NAS 直接串流")
                    .font(.system(size: 10))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showAllAlbums) {
            AllAlbumsView()
        }
        .refreshable {
            await model.refresh()
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(DateFormatting.greeting())
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(AppTheme.primaryText(scheme))
                    if model.connection.isDemo {
                        Text("DEMO")
                            .font(.system(size: 8, weight: .heavy))
                            .foregroundStyle(AppTheme.accent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(AppTheme.accent.opacity(0.6), lineWidth: 0.5))
                    }
                }
                Text(dateLine)
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
            }
            Spacer()
            HStack(spacing: 10) {
                Button {
                    model.showSearch = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText(scheme))
                        .frame(width: 36, height: 36)
                        .background(AppTheme.elevated(scheme))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("搜索")
                .accessibilityIdentifier("homeSearch")

                Button {
                    withAnimation(.easeOut(duration: 0.2)) {
                        model.selectedTab = .profile
                    }
                } label: {
                    ZStack {
                        LinearGradient(
                            colors: [Color(hex: 0xF55A66), Color(hex: 0x98102E)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: "waveform")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 36, height: 36)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.2), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var demoBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("正在体验演示模式")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                Text("原创示例音乐，无需 NAS")
                    .font(.system(size: 10))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
            }
            Spacer()
            Button("连接 NAS") {
                model.showLogin = true
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(AppTheme.accent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            LinearGradient(
                colors: [AppTheme.accent.opacity(0.10), AppTheme.accent.opacity(0.04)],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var dailyCard: some View {
        Button {
            Haptics.tap()
            if model.dailySongs.isEmpty {
                model.shuffleAll()
            } else {
                model.playAll(model.dailySongs)
            }
        } label: {
            ZStack(alignment: .leading) {
                LinearGradient(
                    colors: [Color(hex: 0xF5525F), Color(hex: 0xC0193B), Color(hex: 0x7E0C24)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                    .frame(width: 210, height: 210)
                    .offset(x: 235, y: -46)
                Circle()
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                    .frame(width: 150, height: 150)
                    .offset(x: 265, y: -16)
                Circle()
                    .fill(Color.white.opacity(0.10))
                    .frame(width: 86, height: 86)
                    .offset(x: 296, y: 30)
                Image(systemName: "waveform")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .offset(x: 290, y: 30)

                VStack(alignment: .leading, spacing: 0) {
                    Text("DAILY MIX")
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(2)
                        .foregroundStyle(.white.opacity(0.55))
                    Text("每日推荐")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.top, 2)
                    Text("\(dateLine) · \(model.dailySongs.count) 首")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
                        .padding(.top, 5)
                    Spacer(minLength: 14)
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 9, weight: .bold))
                        Text("立即播放")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(Color(hex: 0xA81432))
                    .padding(.horizontal, 13)
                    .frame(height: 30)
                    .background(.white)
                    .clipShape(Capsule())
                }
                .padding(20)
            }
            .frame(height: 178)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
            )
            .shadow(color: Color(hex: 0x9A102B).opacity(0.25), radius: 18, y: 10)
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var quickActions: some View {
        HStack(spacing: 0) {
            quickAction(icon: "shuffle", title: "私人漫游", color: Color(hex: 0x6B5CE7)) {
                Haptics.tap()
                model.shuffleAll()
            }
            quickAction(icon: "heart.fill", title: "我喜欢的", color: AppTheme.accent) {
                withAnimation(.easeOut(duration: 0.2)) { model.selectedTab = .favorites }
            }
            NavigationLink {
                SmartSongCollectionView(
                    title: "最近播放",
                    subtitle: "最近听过的歌曲",
                    icon: "clock.fill",
                    colors: [Color(hex: 0x2F9C95), Color(hex: 0x4FB7AA)],
                    songs: model.recentSongs,
                    emptyTitle: "还没有播放记录",
                    emptyMessage: "播放一首歌曲后，最近听过的音乐会自动出现在这里。"
                )
            } label: {
                quickActionLabel(
                    icon: "clock.arrow.circlepath",
                    title: "最近播放",
                    color: Color(hex: 0x2F9C95)
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("homeRecentSongs")
            NavigationLink(value: Route.allSongs) {
                quickActionLabel(icon: "music.note", title: "全部歌曲", color: Color(hex: 0xD18B2E))
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 6)
    }

    private func quickAction(icon: String, title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            quickActionLabel(icon: icon, title: title, color: color)
        }
        .buttonStyle(.plain)
    }

    private func quickActionLabel(icon: String, title: String, color: Color) -> some View {
        VStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 46, height: 46)
                .background(color.opacity(0.10))
                .clipShape(Circle())
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(AppTheme.secondaryText(scheme))
        }
        .frame(maxWidth: .infinity)
    }

    private var playlistSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "推荐歌单", subtitle: "你的收藏与群晖歌单", actionTitle: "全部") {
                withAnimation(.easeOut(duration: 0.2)) { model.selectedTab = .playlists }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(model.homePlaylists) { playlist in
                        NavigationLink(value: Route.playlist(playlist)) {
                            PlaylistCard(playlist: playlist, width: 138)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("playlistCard-\(playlist.id)")
                    }
                }
                .padding(.vertical, 2)
            }
            .padding(.horizontal, -2)
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !model.recentSongs.isEmpty {
                SectionHeader(title: "最近播放", actionTitle: "播放全部") {
                    model.playAll(model.recentSongs)
                }
                SongList(
                    songs: Array(model.recentSongs.prefix(4)),
                    context: model.recentSongs,
                    showsIndex: false,
                    showAlbum: true,
                    showDuration: false
                )
            }
        }
    }

    private var albumSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !model.albums.isEmpty {
                SectionHeader(
                    title: "专辑推荐",
                    subtitle: "从整张专辑开始听",
                    actionTitle: "全部",
                    action: { showAllAlbums = true },
                    actionAccessibilityIdentifier: "homeAllAlbums"
                )
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(Array(model.albums.prefix(10))) { album in
                            NavigationLink(value: Route.album(album)) {
                                AlbumCard(album: album, width: 128)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var artistSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !model.popularArtists.isEmpty {
                SectionHeader(title: "热门歌手", actionTitle: "全部") {
                    withAnimation(.easeOut(duration: 0.2)) { model.selectedTab = .artists }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 16) {
                        ForEach(Array(model.popularArtists.prefix(9))) { artist in
                            NavigationLink(value: Route.artist(artist)) {
                                ArtistCircleCard(artist: artist, size: 64)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("artistCard-\(artist.id)")
                        }
                    }
                }
            }
        }
    }

    private var allSongsEntry: some View {
        NavigationLink(value: Route.allSongs) {
            HStack(spacing: 12) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 42, height: 42)
                    .background(AppTheme.accent.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("全部歌曲")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText(scheme))
                    Text("\(model.songs.count) 首 · \(TimeFormatting.totalDuration(model.songs.totalDuration))")
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
            }
            .padding(14)
            .cardStyle(scheme, radius: 16)
        }
        .buttonStyle(.plain)
    }

    private var emptyLibrary: some View {
        VStack(spacing: 14) {
            if model.connection.isConnected || model.connection.isDemo {
                EmptyStateView(
                    icon: "music.note.tv",
                    title: "音乐库还是空的",
                    message: "在 Audio Station 中把音乐放入共享文件夹，或点击下方重新同步。",
                    actionTitle: "重新同步",
                    action: { Task { await model.refresh() } }
                )
            } else {
                EmptyStateView(
                    icon: "externaldrive.connected.to.line.below",
                    title: "未连接你的音乐库",
                    message: "连接群晖 NAS，即可在这里看到歌曲、歌单和歌手。",
                    actionTitle: "连接 NAS",
                    action: { model.showLogin = true }
                )
            }
        }
        .padding(.top, 10)
    }

    private var dateLine: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEEE"
        return formatter.string(from: Date())
    }
}
