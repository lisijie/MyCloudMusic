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
                    ? "Demo playlists are saved only on this device."
                    : model.playlistsAreLocalOnly
                        ? "The current account doesn't have permission to write playlists, so playlists you create are saved on this device only. Pull down to refresh and try again after permissions change."
                        : "Your playlists sync to Synology when your account has permission; if syncing fails, pull to refresh and try again.")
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
        .alert("New Playlist", isPresented: $isCreating) {
            TextField("Name your playlist", text: $newPlaylistName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let name = newPlaylistName
                newPlaylistName = ""
                Task { await model.createPlaylist(named: name) }
            }
        } message: {
            Text("Gather songs of different moods in one place.")
        }
        .confirmationDialog(
            deletionTitle,
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete playlist", role: .destructive) {
                guard let playlist = pendingDeletion else { return }
                pendingDeletion = nil
                Task { await model.deletePlaylist(playlist) }
            }
            Button("Cancel", role: .cancel) {
                pendingDeletion = nil
            }
        } message: {
            Text(model.connection.isDemo
                ? "Only the demo playlist will be deleted; songs will not be affected."
                : pendingDeletion?.isLocal == false
                    ? "The playlist will be deleted from Synology Audio Station. Song files are not affected."
                    : "When you have write permission, deletions sync to Synology; without permission, only the on-device copy is deleted. Song files are not affected.")
        }
    }

    private var deletionTitle: String {
        guard let pendingDeletion else { return String(localized: "Delete playlist?") }
        return String(localized: "Delete “\(pendingDeletion.displayName)”?")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Playlists")
                .font(.system(size: 32, weight: .heavy, design: .rounded))
                .foregroundStyle(AppTheme.primaryText(scheme))
            Text("Collect every mood you're in")
                .font(.system(size: 13))
                .foregroundStyle(AppTheme.secondaryText(scheme))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }

    private var shortcuts: some View {
        LazyVGrid(columns: columns, spacing: 14) {
            NavigationLink {
                AllAlbumsView()
            } label: {
                PlaylistShortcutCard(
                    title: "All Albums",
                    count: model.albums.count,
                    countKind: .albums,
                    icon: "rectangle.stack.fill",
                    colors: [Color(hex: 0xF45D67), Color(hex: 0xEF7A6F)]
                )
            }
            .accessibilityIdentifier("allAlbumsShortcut")

            NavigationLink {
                SmartSongCollectionView(
                    title: String(localized: "Recently Played"),
                    subtitle: String(localized: "Recently Listened Songs"),
                    icon: "clock.fill",
                    colors: [Color(hex: 0x34445F), Color(hex: 0x6888AE)],
                    songs: model.recentSongs,
                    origin: .init(.recent),
                    emptyTitle: "No play history yet",
                    emptyMessage: "After you play a song, recently played music will appear here automatically."
                )
            } label: {
                PlaylistShortcutCard(
                    title: "Recently Played",
                    count: model.recentSongs.count,
                    icon: "clock.fill",
                    colors: [Color(hex: 0x34445F), Color(hex: 0x6888AE)]
                )
            }

            NavigationLink {
                AllSongsView()
            } label: {
                PlaylistShortcutCard(
                    title: "NAS library",
                    count: model.songs.count,
                    icon: "externaldrive.fill",
                    colors: [Color(hex: 0x2E67D1), Color(hex: 0x5CA3E8)]
                )
            }
            .accessibilityIdentifier("nasLibraryShortcut")

            NavigationLink {
                SmartSongCollectionView(
                    title: String(localized: "Local Cache"),
                    subtitle: String(localized: "Songs saved on this device"),
                    icon: "internaldrive.fill",
                    colors: [Color(hex: 0x506E5B), Color(hex: 0x94B59A)],
                    songs: model.localSongs,
                    origin: .init(.cache),
                    emptyTitle: "No local cache yet",
                    emptyMessage: "Favorite songs are cached first. Cached songs will appear here."
                )
            } label: {
                PlaylistShortcutCard(
                    title: "Local Cache",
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
                Text("My Playlists")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                Spacer()
                Button(action: presentCreator) {
                    Label("New", systemImage: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("New Playlist")
                .accessibilityIdentifier("createPlaylist")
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
                            Text("Create your first playlist")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AppTheme.primaryText(scheme))
                            Text("Gather songs of different moods in one place")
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
                            if playlist.isEditable {
                                Button(role: .destructive) {
                                    pendingDeletion = playlist
                                    isConfirmingDelete = true
                                } label: {
                                    Label("Delete playlist", systemImage: "trash")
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
    enum CountKind {
        case songs
        case albums
    }

    let title: LocalizedStringKey
    let count: Int
    var countKind: CountKind = .songs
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
                Group {
                    switch countKind {
                    case .songs:
                        Text("\(count) songs")
                    case .albums:
                        Text("\(count) albums")
                    }
                }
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
                    Text("\(playlist.songCount) songs")
                    Text(verbatim: "·")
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

    private var sourceLabel: LocalizedStringKey {
        if playlist.isLocal { return "Local" }
        if playlist.kind == .smart { return "Smart Playlist" }
        return "Synology Playlists"
    }
}
