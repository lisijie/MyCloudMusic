import SwiftUI
import SynoMusicCore

struct PlaylistsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    private let columns = [
        GridItem(.flexible(), spacing: 16, alignment: .top),
        GridItem(.flexible(), spacing: 16, alignment: .top)
    ]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                header
                favoritesCard
                SyncBanner()

                if model.playlists.isEmpty {
                    emptyState
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeader(title: "我的歌单", subtitle: "来自群晖 Audio Station")
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                            ForEach(model.playlists) { playlist in
                                NavigationLink(value: Route.playlist(playlist)) {
                                    PlaylistGridCard(playlist: playlist)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("gridPlaylist-\(playlist.id)")
                            }
                        }
                    }
                }

                if !model.playlists.isEmpty {
                    Text("歌单在群晖 Audio Station 中创建和管理，汐音会保持同步。")
                        .font(.system(size: 10))
                        .foregroundStyle(AppTheme.tertiaryText(scheme))
                        .padding(.top, 2)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.refresh() }
    }

    private var header: some View {
        HStack(alignment: .top) {
            PageTitle(title: "歌单", subtitle: "共 \(model.playlists.count) 个歌单")
            Spacer()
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
            .accessibilityIdentifier("playlistsSearch")
        }
        .padding(.top, 4)
    }

    private var favoritesCard: some View {
        Button {
            Haptics.tap()
            withAnimation(.easeOut(duration: 0.2)) { model.selectedTab = .favorites }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    LinearGradient(
                        colors: [Color(hex: 0xF55A66), Color(hex: 0x8E1028)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "heart.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 68, height: 68)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text("我喜欢的音乐")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(AppTheme.primaryText(scheme))
                    Text("\(model.favorites.count) 首 · 保存在本机")
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                    Text("点击查看全部收藏")
                        .font(.system(size: 10))
                        .foregroundStyle(AppTheme.tertiaryText(scheme))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
            }
            .padding(12)
            .cardStyle(scheme, radius: 18)
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        EmptyStateView(
            icon: "music.note.list",
            title: "还没有同步到歌单",
            message: model.connection.isConnected
                ? "在群晖 Audio Station 中创建歌单后，下拉刷新即可看到。"
                : "连接群晖 NAS 后，Audio Station 里的歌单会出现在这里。",
            actionTitle: model.connection.isConnected ? "重新同步" : "连接 NAS",
            action: {
                if model.connection.isConnected {
                    Task { await model.refresh() }
                } else {
                    model.showLogin = true
                }
            }
        )
        .padding(.top, 24)
    }
}
