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

        ModulePager(selection: $model.selectedTab)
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

/// Keep each navigation stack alive while the cards move between modules.
private struct ModulePager: View {
    @Binding var selection: AppModel.Tab
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState(resetTransaction: Transaction(animation: .spring(response: 0.38, dampingFraction: 0.86)))
    private var swipeState = SwipeState()
    // GestureState may reset before onEnded. Keep the last direction decision separately.
    @State private var releaseIsHorizontal = false
    @State private var suppressContentActions = false

    private struct SwipeState {
        var horizontal: Bool?
        var translation: CGFloat = 0
    }

    private let tabs = AppModel.Tab.allCases
    private var selectedIndex: Int { tabs.firstIndex(of: selection) ?? 0 }
    private var settlingAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.86)
    }

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let drag = boundedTranslation(width: width)
            ZStack {
                ForEach(Array(tabs.enumerated()), id: \.element) { index, tab in
                    let offset = CGFloat(index - selectedIndex) * (width + 12) + drag
                    let distance = min(abs(offset) / width, 1)
                    NavigationStack {
                        ZStack {
                            module(tab)
                                .disabled(suppressContentActions)
                        }
                        // Keep the recognizer enabled while disabling buttons inside the root page.
                        // Pushed destinations retain their own interactions and back gestures.
                        .simultaneousGesture(swipe(width: width))
                        .navigationDestination(for: Route.self) { route in
                            RouteView(route: route)
                        }
                    }
                    .frame(width: width, height: geometry.size.height)
                    .background(AppTheme.background(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: reduceMotion ? 0 : 22 * distance))
                    .scaleEffect(reduceMotion ? 1 : 1 - 0.045 * distance)
                    .opacity(reduceMotion ? (tab == selection ? 1 : 0) : 1)
                    .offset(x: reduceMotion ? 0 : offset)
                    .allowsHitTesting(tab == selection)
                    .accessibilityHidden(tab != selection)
                    .zIndex(tab == selection ? 1 : 0)
                }
            }
            .clipped()
            .animation(settlingAnimation, value: selection)
        }
        .task(id: swipeState.horizontal) {
            guard swipeState.horizontal == nil else { return }
            // Also runs on cancellation and below-threshold drags, not just committed swipes.
            // Keep the release event from activating a button on either card.
            do {
                try await Task.sleep(for: .milliseconds(200))
                suppressContentActions = false
            } catch {
                // A new drag cancels this reset and keeps its controls protected.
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

    private func boundedTranslation(width: CGFloat) -> CGFloat {
        let bounded = min(max(swipeState.translation, -width), width)
        if (selectedIndex == 0 && bounded > 0) || (selectedIndex == tabs.count - 1 && bounded < 0) {
            return bounded * 0.18
        }
        return bounded
    }

    private func swipe(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($swipeState) { value, state, _ in
                // Decide once: a vertical scroll must not become a page swipe halfway through.
                if state.horizontal == nil {
                    state.horizontal = abs(value.translation.width) > abs(value.translation.height) * 1.15
                }
                guard state.horizontal == true else { return }
                state.translation = value.translation.width
            }
            .onChanged { value in
                // Refresh on every event, including the first event after a cancelled drag.
                releaseIsHorizontal = swipeState.horizontal
                    ?? (abs(value.translation.width) > abs(value.translation.height) * 1.15)
                if releaseIsHorizontal {
                    suppressContentActions = true
                }
            }
            .onEnded { value in
                defer { releaseIsHorizontal = false }
                guard releaseIsHorizontal else { return }
                let distance = value.translation.width
                let projected = value.predictedEndTranslation.width
                let threshold = min(64, width * 0.16)
                let isDrag = abs(distance) >= threshold
                let isFlick = abs(distance) >= 20 && abs(projected) >= threshold * 1.5
                    && distance * projected > 0
                guard isDrag || isFlick else { return }
                let movement = distance
                let next = min(max(selectedIndex + (movement < 0 ? 1 : -1), 0), tabs.count - 1)
                guard next != selectedIndex else { return }
                withAnimation(settlingAnimation) {
                    selection = tabs[next]
                }
                Haptics.tap()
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
