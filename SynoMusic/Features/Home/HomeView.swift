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

                if model.hasLibrary {
                    VStack(spacing: 12) {
                        libraryCard
                        quickActions
                    }
                    recentSection
                    if !model.recentlyAdded.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeader(title: "最近添加", actionTitle: "播放全部", actionIcon: "play.fill") {
                                model.playAll(model.recentlyAdded)
                            }
                            SongList(
                                songs: model.recentlyAdded,
                                context: model.recentlyAdded,
                                showsIndex: false,
                                showAlbum: true,
                                showDuration: false
                            )
                        }
                    }
                    playlistSection
                    albumSection
                    artistSection
                } else {
                    emptyLibrary
                }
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
            HStack(spacing: 2) {
                Button {
                    model.showSearch = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText(scheme))
                        .frame(width: 36, height: 36)
                        .background(AppTheme.elevated(scheme))
                        .clipShape(Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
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
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("我的")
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

    private var libraryCard: some View {
        Button {
            Haptics.tap()
            model.shuffleAll()
        } label: {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("私人漫游")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("从曲库随机选歌")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                    Label("随机播放", systemImage: "shuffle")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(hex: 0x211B1C))
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(.white)
                        .clipShape(Capsule())
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                coverCollage
                    .frame(width: 116, height: 116)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .rotationEffect(.degrees(4))
                    .accessibilityHidden(true)
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 160, alignment: .center)
            .background(
                LinearGradient(
                    colors: [Color(hex: 0x211B1C), Color(hex: 0x481C22), Color(hex: 0xAD1823)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(color: AppTheme.accent.opacity(0.16), radius: 18, y: 8)
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(model.songs.isEmpty)
        .accessibilityIdentifier("homeLibraryPlay")
    }

    private var coverCollage: some View {
        Grid(horizontalSpacing: 2, verticalSpacing: 2) {
            ForEach(0..<2) { row in
                GridRow {
                    ForEach(0..<2) { column in
                        let index = row * 2 + column
                        Group {
                            if !model.songs.isEmpty {
                                SongArtwork(song: model.songs[index % model.songs.count], cornerRadius: 0)
                            } else {
                                Rectangle()
                                    .fill(.white.opacity(0.1))
                                    .overlay {
                                        Image(systemName: "music.note")
                                            .foregroundStyle(.white.opacity(0.5))
                                    }
                            }
                        }
                        .frame(width: 57, height: 57)
                        .clipped()
                    }
                }
            }
        }
    }

    private var quickActions: some View {
        HStack(spacing: 12) {
            NavigationLink(value: Route.allSongs) {
                libraryShortcut(icon: "music.note.list", title: "全部歌曲", count: model.songs.count, color: .blue)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("homeAllSongs")

            Button {
                withAnimation(.easeOut(duration: 0.2)) { model.selectedTab = .favorites }
            } label: {
                libraryShortcut(icon: "heart.fill", title: "我喜欢的", count: model.favorites.count, color: AppTheme.accent)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("homeFavorites")
        }
    }

    private func libraryShortcut(icon: String, title: String, count: Int, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 36, height: 36)
                .background(color.opacity(0.08))
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
                Text("\(count)")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 68)
        .background(AppTheme.elevated(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var playlistSection: some View {
        VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "推荐歌单", actionTitle: "全部") {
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
                SectionHeader(title: "最近播放", actionTitle: "播放全部", actionIcon: "play.fill") {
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
                SectionHeader(title: "常听歌手", subtitle: "按你的曲库自动整理", actionTitle: "全部") {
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
