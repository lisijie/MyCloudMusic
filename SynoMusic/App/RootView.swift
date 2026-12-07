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

    var body: some View {
        @Bindable var model = model

        ZStack {
            switch model.selectedTab {
            case .home:
                TabStack { HomeView() }
            case .playlists:
                TabStack { PlaylistsView() }
            case .favorites:
                TabStack { FavoritesView() }
            case .artists:
                TabStack { ArtistsView() }
            case .profile:
                TabStack { ProfileView() }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomChrome(selection: $model.selectedTab)
        }
        .background(AppTheme.background(scheme).ignoresSafeArea())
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
        .onChange(of: model.player.currentSong?.id) { _, _ in
            model.playerDidChange()
        }
        .onChange(of: model.player.status) { _, _ in
            model.playerDidChange()
        }
        .onChange(of: model.showPlayer) { _, shown in
            if !shown { model.showQueue = false }
        }
    }
}

struct TabStack<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        NavigationStack {
            content()
                .navigationDestination(for: Route.self) { route in
                    RouteView(route: route)
                }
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
