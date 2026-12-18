import SwiftUI
import SynoMusicCore

enum Route: Hashable {
    case playlist(Playlist)
    case album(Album)
    case artist(Artist)
    case allSongs
    case artistSongs(Artist)
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase

    @State private var moduleResetIDs: [AppModel.Tab: UUID] = [:]

    var body: some View {
        @Bindable var model = model

        let selection = Binding(
            get: { model.selectedTab },
            set: { tab in
                moduleResetIDs[tab] = UUID()
                model.selectedTab = tab
            }
        )

        // 将迷你播放条和底部标签栏一并计入布局高度，
        // 避免页面滚动内容被它们遮挡。
        VStack(spacing: 0) {
            ModuleContainer(selection: $model.selectedTab, resetIDs: moduleResetIDs)

            if model.player.currentSong != nil {
                MiniPlayer()
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            BottomChrome(selection: selection)
        }
        .animation(
            .spring(response: 0.34, dampingFraction: 0.86),
            value: model.player.currentSong?.id
        )
        .background(AppTheme.background(scheme).ignoresSafeArea())
        // 键盘应覆盖底部标签栏和迷你播放条，而不是把它们顶上去。
        // 搜索、登录、弹窗等独立弹出的页面仍会正常避让键盘。
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .tint(AppTheme.accent)
        .overlay(alignment: .top) {
            if let toast = model.toast {
                ToastOverlay(toast: toast)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(10)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.toast)
        .fullScreenCover(isPresented: $model.showPlayer) {
            PlayerView()
                .environment(model)
        }
        .sheet(isPresented: $model.showSearch) {
            SearchView()
                .environment(model)
        }
        .sheet(isPresented: $model.showLogin) {
            ServerLoginView()
                .environment(model)
        }
        .fullScreenCover(isPresented: $model.showOnboarding) {
            WelcomeView()
                .environment(model)
        }
        .task {
            await model.bootstrap()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.refreshArtworkIfNeeded()
            } else if phase == .background {
                model.persistPlaybackState()
            }
        }
        .onChange(of: model.player.currentSong?.id) { _, _ in
            model.playerDidChange()
        }
        .onChange(of: model.player.status) { _, _ in
            model.playerDidChange()
        }
        .onChange(of: model.showPlayer) { _, shown in
            if !shown { model.showQueue = false }
        }
        .dismissKeyboardOnTapOutside()
    }
}

/// 每次点击底部标签页时重置该模块的导航栈，包括通过值绑定的跳转链接。
private struct ModuleContainer: View {
    @Binding var selection: AppModel.Tab
    let resetIDs: [AppModel.Tab: UUID]

    var body: some View {
        ZStack {
            ForEach(AppModel.Tab.allCases, id: \.self) { tab in
                NavigationStack {
                    module(tab)
                        .navigationDestination(for: Route.self) { route in
                            RouteView(route: route)
                        }
                }
                .id(resetIDs[tab])
                .opacity(tab == selection ? 1 : 0)
                .allowsHitTesting(tab == selection)
                .accessibilityHidden(tab != selection)
                .zIndex(tab == selection ? 1 : 0)
            }
        }
    }

    @ViewBuilder
    private func module(_ tab: AppModel.Tab) -> some View {
        switch tab {
        case .home: HomeView()
        case .playlists: PlaylistsView()
        case .favorites: FavoritesView()
        case .artists: ArtistsView()
        case .profile: ProfileView()
        }
    }

}

struct RouteView: View {
    let route: Route

    var body: some View {
        switch route {
        case .playlist(let playlist):
            PlaylistDetailView(playlist: playlist)
        case .album(let album):
            AlbumDetailView(album: album)
        case .artist(let artist):
            ArtistDetailView(artist: artist)
        case .allSongs:
            AllSongsView()
        case .artistSongs(let artist):
            ArtistSongsView(artist: artist)
        }
    }
}
