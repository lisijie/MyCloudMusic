import SwiftUI
import SynoMusicCore

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var showAllAlbums = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                HomeHeader()

                if model.connection.isDemo {
                    demoBanner
                }

                SyncBanner()

                if model.hasLibrary {
                    VStack(spacing: 12) {
                        HomeLibraryCard()
                        HomeQuickActions()
                    }
                    HomeRecentlyPlayed()
                    HomeRecentlyAdded()
                    HomePlaylists()
                    HomeAlbums(showAllAlbums: $showAllAlbums)
                    HomeArtists()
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

private struct HomeLibraryCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            Haptics.tap()
            model.shuffleAll()
        } label: {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Private Mix")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("Shuffle songs from library")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                    Label("Shuffle", systemImage: "shuffle")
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
        let collageSongs = model.homeArtworkSongs
        return Grid(horizontalSpacing: 2, verticalSpacing: 2) {
            ForEach(0..<2) { row in
                GridRow {
                    ForEach(0..<2) { column in
                        let index = row * 2 + column
                        Group {
                            if index < collageSongs.count {
                                SongArtwork(song: collageSongs[index], cornerRadius: 0)
                            } else {
                                collagePlaceholder
                            }
                        }
                        .frame(width: 57, height: 57)
                        .clipped()
                    }
                }
            }
        }
    }

    private var collagePlaceholder: some View {
        Rectangle()
            .fill(.white.opacity(0.1))
            .overlay {
                Image(systemName: "music.note")
                    .foregroundStyle(.white.opacity(0.5))
            }
    }
}

private struct HomeQuickActions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink(value: Route.allSongs) {
                libraryShortcut(icon: "music.note.list", title: "All songs", count: model.songs.count, color: .blue)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("homeAllSongs")

            Button {
                withAnimation(.easeOut(duration: 0.2)) { model.selectedTab = .favorites }
            } label: {
                libraryShortcut(icon: "heart.fill", title: "My favorites", count: model.favorites.count, color: AppTheme.accent)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("homeFavorites")
        }
    }

    private func libraryShortcut(icon: String, title: LocalizedStringKey, count: Int, color: Color) -> some View {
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
                Text(verbatim: "\(count)")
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
}

private struct HomeRecentlyPlayed: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !model.recentSongs.isEmpty {
                SectionHeader(title: "Recently Played", actionTitle: "Play all", actionIcon: "play.fill") {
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
}

private struct HomeRecentlyAdded: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let displaySongs = model.recentlyAdded
        let playbackSongs = model.recentlyAddedForPlayback
        if !displaySongs.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Recently Added", actionTitle: "Play all", actionIcon: "play.fill") {
                    model.playAll(playbackSongs)
                }
                SongList(
                    songs: displaySongs,
                    context: displaySongs,
                    showsIndex: false,
                    showAlbum: true,
                    showDuration: false
                )
            }
        }
    }
}

private struct HomePlaylists: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Recommended playlists", actionTitle: "All") {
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
}

private struct HomeAlbums: View {
    @Environment(AppModel.self) private var model
    @Binding var showAllAlbums: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !model.albums.isEmpty {
                SectionHeader(
                    title: "Recommended albums",
                    subtitle: "Play the full album",
                    actionTitle: "All",
                    action: { showAllAlbums = true },
                    actionAccessibilityIdentifier: "homeAllAlbums"
                )
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(model.albums.prefix(10)) { album in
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
}

private struct HomeArtists: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !model.popularArtists.isEmpty {
                SectionHeader(title: "Most played artists", subtitle: "Automatically organized based on your library", actionTitle: "All") {
                    withAnimation(.easeOut(duration: 0.2)) { model.selectedTab = .artists }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 16) {
                        ForEach(model.popularArtists.prefix(9)) { artist in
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
}
