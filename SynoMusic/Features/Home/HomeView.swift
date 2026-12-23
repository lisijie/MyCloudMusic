import SwiftUI
import SynoMusicCore

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var showAllAlbums = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                HomeHeader()

                if model.connection.isDemo {
                    demoBanner
                }

                SyncBanner()

                if model.hasLibrary {
                    HomeQuickPlaySection()
                    HomeTopPlaylistsSection()
                    HomeTopAlbumsSection(showAllAlbums: $showAllAlbums)
                    HomeTopArtistsSection()
                } else {
                    emptyLibrary
                }
            }
            .padding(.horizontal, 16)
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

    private var demoBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("Demo mode active")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                Text("Original sample music, no NAS required")
                    .font(.system(size: 10))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
            }
            Spacer()
            Button("Connect to NAS") {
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

    private var emptyLibrary: some View {
        VStack(spacing: 14) {
            if model.connection.isConnected || model.connection.isDemo {
                EmptyStateView(
                    icon: "music.note.tv",
                    title: "Your music library is still empty",
                    message: "Add music to a shared folder in Audio Station, or tap Resync below.",
                    actionTitle: "Resync",
                    action: { Task { await model.refresh() } }
                )
            } else {
                EmptyStateView(
                    icon: "externaldrive.connected.to.line.below",
                    title: "Your music library is not connected",
                    message: "Connect to your Synology NAS to see songs, playlists, and artists here.",
                    actionTitle: "Connect to NAS",
                    action: { model.showLogin = true }
                )
            }
        }
        .padding(.top, 10)
    }
}

private struct HomeHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(DateFormatting.greeting())
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(AppTheme.primaryText(scheme))
                    if model.connection.isDemo {
                        Text(verbatim: "DEMO")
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
            .accessibilityLabel("Search")
            .accessibilityIdentifier("homeSearch")
        }
    }

    private var dateLine: String {
        Date().formatted(
            .dateTime
                .weekday(.wide)
                .month(.abbreviated)
                .day()
                .locale(locale)
        )
    }
}

// MARK: - Quick play

private struct HomeQuickPlaySection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale

    private let columns = [
        GridItem(.flexible(), spacing: 10, alignment: .top),
        GridItem(.flexible(), spacing: 10, alignment: .top)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HomeSectionHeader(title: "Quick play") {}

            LazyVGrid(columns: columns, spacing: 10) {
                resumeButton
                favoritesButton
                shuffleButton
                recentlyAddedButton
            }
        }
    }

    // MARK: Actions

    private var resumeButton: some View {
        Button {
            Haptics.tap()
            resumeLastMix()
        } label: {
            HomeQuickPlayCard(
                kind: .resume,
                title: Text("Keep listening"),
                subtitle: resumeSubtitle
            ) {
                resumeArtwork
            }
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityIdentifier("homeQuickResume")
    }

    private var favoritesButton: some View {
        Button {
            Haptics.tap()
            model.playAll(model.favorites)
        } label: {
            HomeQuickPlayCard(
                kind: .favorites,
                title: Text("Liked songs"),
                subtitle: Text("\(model.favorites.count) favorite songs")
            ) {
                HomeFavoritesIconTile()
            }
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityIdentifier("homeQuickFavorites")
    }

    private var shuffleButton: some View {
        Button {
            Haptics.tap()
            model.shuffleAll()
        } label: {
            HomeQuickPlayCard(
                kind: .shuffle,
                title: Text("Music roam"),
                subtitle: Text("Shuffle through your NAS library")
            ) {
                HomeRoamIconTile()
            }
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityIdentifier("homeQuickRoam")
    }

    private var recentlyAddedButton: some View {
        Button {
            Haptics.tap()
            model.playAll(model.recentlyAddedForPlayback)
        } label: {
            HomeQuickPlayCard(
                kind: .recent,
                title: Text("Recently added"),
                subtitle: recentlyAddedSubtitle
            ) {
                HomeRecentIconTile()
            }
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityIdentifier("homeQuickRecent")
    }

    private func resumeLastMix() {
        guard let song = model.recentSongs.first else {
            model.playAll([])
            return
        }
        if model.player.currentSong?.id == song.id {
            // The last queue is still loaded: continue where it stopped.
            if !model.player.isPlaying {
                model.player.resume()
            }
            model.showPlayer = true
        } else {
            model.play(song, context: model.recentSongs)
        }
    }

    // MARK: Copy

    private var resumeSubtitle: Text {
        guard let song = model.recentSongs.first else {
            return Text("Nothing played yet")
        }
        if let date = model.lastPlayedAt {
            return Text("Played \(relativeText(date)) · \(song.unknownSafeArtist)")
        }
        return Text(verbatim: song.unknownSafeArtist)
    }

    private var recentlyAddedSubtitle: Text {
        let count = model.recentlyAddedCount
        if let date = model.recentlyAddedUpdatedAt {
            return Text("Updated \(relativeText(date)) · \(count) songs")
        }
        return Text("\(count) songs")
    }

    private func relativeText(_ date: Date) -> String {
        var style = Date.RelativeFormatStyle(presentation: .named, unitsStyle: .abbreviated)
        style.locale = locale
        return date.formatted(style)
    }

    // MARK: Artwork

    @ViewBuilder
    private var resumeArtwork: some View {
        ZStack {
            if let song = model.recentSongs.first {
                SongArtwork(song: song, cornerRadius: 12, showsTitle: false)
            } else {
                StaticArtwork(seed: StableHash.seed("home-resume"), title: "", cornerRadius: 12)
            }
        }
        .frame(width: 42, height: 42)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.26), lineWidth: 0.8)
        )
        .overlay(alignment: .bottomTrailing) {
            HomeQuickPlayBadge()
                .offset(x: 3, y: 3)
        }
    }
}

// MARK: - Top playlists

private struct HomeTopPlaylistsSection: View {
    @Environment(AppModel.self) private var model

    private var items: [Playlist] {
        model.playlists.sorted { lhs, rhs in
            if lhs.songCount != rhs.songCount { return lhs.songCount > rhs.songCount }
            return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        }
    }

    var body: some View {
        let items = self.items
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HomeSectionHeader(title: "Top playlists") {
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { model.selectedTab = .playlists }
                    } label: {
                        HomeSectionActionLabel(title: "See all")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("homeAllPlaylists")
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 10) {
                        ForEach(items) { playlist in
                            NavigationLink(value: Route.playlist(playlist)) {
                                HomePlaylistCard(playlist: playlist, width: 106)
                            }
                            .buttonStyle(PressableButtonStyle())
                            .accessibilityIdentifier("homePlaylist-\(playlist.id)")
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 2)
                }
                .padding(.horizontal, -16)
            }
        }
    }
}

// MARK: - Top albums

private struct HomeTopAlbumsSection: View {
    @Environment(AppModel.self) private var model
    @Binding var showAllAlbums: Bool

    private var items: [Album] {
        model.albums.sorted { lhs, rhs in
            if lhs.songCount != rhs.songCount { return lhs.songCount > rhs.songCount }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    var body: some View {
        let items = self.items
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HomeSectionHeader(title: "Top albums") {
                    Button {
                        showAllAlbums = true
                    } label: {
                        HomeSectionActionLabel(title: "See all")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("homeAllAlbums")
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 10) {
                        ForEach(Array(items.prefix(10)), id: \.id) { album in
                            NavigationLink(value: Route.album(album)) {
                                HomeAlbumCard(album: album, width: 106)
                            }
                            .buttonStyle(PressableButtonStyle())
                            .accessibilityIdentifier("homeAlbum-\(album.id)")
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 2)
                }
                .padding(.horizontal, -16)
            }
        }
    }
}

// MARK: - Top artists

private struct HomeTopArtistsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let items = Array(model.popularArtists.prefix(12))
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HomeSectionHeader(title: "Top artists") {
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { model.selectedTab = .artists }
                    } label: {
                        HomeSectionActionLabel(title: "See all")
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("homeAllArtists")
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(items) { artist in
                            NavigationLink(value: Route.artist(artist)) {
                                HomeArtistCard(artist: artist, size: 64)
                            }
                            .buttonStyle(PressableButtonStyle())
                            .accessibilityIdentifier("homeArtist-\(artist.id)")
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 2)
                }
                .padding(.horizontal, -16)
            }
        }
    }
}
