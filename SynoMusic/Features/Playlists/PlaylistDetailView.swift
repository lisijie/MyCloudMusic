import SwiftUI
import SynoMusicCore

struct DetailBackdrop: View {
    let seed: UInt64
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = ArtworkPalette.palette(for: seed)
        ZStack(alignment: .top) {
            AppTheme.background(scheme)
            LinearGradient(
                colors: [
                    Color(uiColor: palette.start).opacity(scheme == .dark ? 0.32 : 0.20),
                    Color(uiColor: palette.mid).opacity(scheme == .dark ? 0.16 : 0.08),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 400)
            .blur(radius: 20)
        }
        .ignoresSafeArea()
    }
}

struct AllAlbumsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""

    private let columns = [
        GridItem(.flexible(), spacing: 16, alignment: .top),
        GridItem(.flexible(), spacing: 16, alignment: .top)
    ]

    private var albums: [Album] {
        guard !query.isEmpty else { return model.albums }
        let needle = query.lowercased()
        return model.albums.filter {
            $0.displayName.lowercased().contains(needle)
                || $0.displayArtist.lowercased().contains(needle)
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(model.albums.count) albums")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(AppTheme.primaryText(scheme))
                        Text("All music organized by album")
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.tertiaryText(scheme))
                    }
                    Spacer()
                    Image(systemName: "rectangle.stack.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                        .frame(width: 38, height: 38)
                        .background(AppTheme.accent.opacity(0.09))
                        .clipShape(Circle())
                }

                if model.albums.count > 6 {
                    InlineSearchField(text: $query, placeholder: "Search albums or artists")
                }

                if albums.isEmpty {
                    EmptyStateView(
                        icon: query.isEmpty ? "rectangle.stack" : "magnifyingglass",
                        title: query.isEmpty ? "No albums yet" : "No related albums found",
                        message: query.isEmpty
                            ? "After you connect to NAS and sync your music, albums will appear here."
                            : "Try a different keyword."
                    )
                    .padding(.top, 20)
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                        ForEach(albums) { album in
                            NavigationLink {
                                AlbumDetailView(album: album)
                            } label: {
                                AllAlbumTile(album: album)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("allAlbum-\(album.id)")
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .navigationTitle("All Albums")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AllAlbumTile: View {
    let album: Album
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Group {
                if let song = model.representativeSong(for: album) {
                    SongArtwork(song: song, cornerRadius: 14)
                } else {
                    StaticArtwork(
                        seed: StableHash.seed(album.displayName + album.displayArtist),
                        title: album.displayName,
                        cornerRadius: 14
                    )
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .shadow(color: .black.opacity(0.08), radius: 8, y: 4)

            Text(album.displayName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText(scheme))
                .lineLimit(1)
            Text("\(album.displayArtist) · \(album.songCount) songs")
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.secondaryText(scheme))
                .lineLimit(1)
        }
        .contentShape(Rectangle())
    }
}

struct SmartSongCollectionView: View {
    let title: String
    let subtitle: String
    let icon: String
    let colors: [Color]
    let songs: [Song]
    let emptyTitle: LocalizedStringKey
    let emptyMessage: LocalizedStringKey

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""

    private var displaySongs: [Song] {
        guard !query.isEmpty else { return songs }
        return songs.filter { $0.matches(query) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                hero

                if !songs.isEmpty {
                    HStack(spacing: 10) {
                        PlayAllButton { model.playAll(displaySongs) }
                        ShuffleButton { model.playAll(displaySongs, shuffled: true) }
                        Spacer()
                    }
                }

                if songs.count > 8 {
                    InlineSearchField(text: $query, placeholder: "Search in \(title)")
                }

                if displaySongs.isEmpty {
                    EmptyStateView(
                        icon: query.isEmpty ? icon : "magnifyingglass",
                        title: query.isEmpty ? emptyTitle : "No related songs found",
                        message: query.isEmpty ? emptyMessage : "Try a different keyword."
                    )
                    .padding(.top, 8)
                } else {
                    SongList(songs: displaySongs, showAlbum: true)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var hero: some View {
        ZStack(alignment: .leading) {
            LinearGradient(
                colors: colors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(Color.white.opacity(0.14))
                .frame(width: 150, height: 150)
                .offset(x: 250, y: -48)
            Circle()
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
                .frame(width: 108, height: 108)
                .offset(x: 275, y: 32)

            VStack(alignment: .leading, spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text(title)
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text("\(subtitle) · \(songs.count) songs · \(TimeFormatting.totalDuration(songs.totalDuration))")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            .padding(18)
        }
        .frame(height: 148)
        .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
        .shadow(color: colors.last?.opacity(0.18) ?? .clear, radius: 16, y: 8)
    }
}

struct PlaylistDetailView: View {
    let playlist: Playlist

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    @State private var songs: [Song] = []
    @State private var didLoad = false
    @State private var isAddingTracks = false
    @State private var isRenaming = false
    @State private var isConfirmingDelete = false
    @State private var renameText = ""

    private var currentPlaylist: Playlist {
        if playlist.isFavorites {
            return model.favoritesPlaylist
        }
        return model.playlist(withID: playlist.id) ?? playlist
    }

    private var isLocal: Bool {
        currentPlaylist.isLocal
    }

    private var canEdit: Bool {
        currentPlaylist.isEditable
    }

    private var displaySongs: [Song] {
        if playlist.isFavorites {
            return model.favorites
        }
        if let cached = model.playlistSongsCache[currentPlaylist.id] {
            return cached
        }
        return songs
    }

    private var playableSongs: [Song] {
        displaySongs.filter { !model.needsPlaylistRelink($0, playlistID: canEdit ? currentPlaylist.id : nil) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                actions

                if !didLoad {
                    HStack(spacing: 8) {
                        ProgressView().tint(AppTheme.accent)
                        Text("Loading playlists…")
                            .font(.system(size: 12))
                            .foregroundStyle(AppTheme.secondaryText(scheme))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                } else if displaySongs.isEmpty {
                    EmptyStateView(
                        icon: "music.note.list",
                        title: "This playlist has no songs yet",
                        message: playlist.isFavorites
                            ? "Add favorites from a song menu or the player to collect the songs you love here."
                            : canEdit
                                ? "Select some songs from your library to build your own playback order."
                                : "After you add songs to this playlist in Synology Audio Station, re-enter it to see them.",
                        actionTitle: canEdit ? "Add Songs" : nil,
                        action: canEdit ? { isAddingTracks = true } : nil
                    )
                } else {
                    songList
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .background(DetailBackdrop(seed: StableHash.seed(currentPlaylist.displayName)))
        .navigationTitle(Text(verbatim: ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task(id: model.library.syncedAt) {
            await load()
        }
        .onChange(of: model.favorites) { _, _ in
            if playlist.isFavorites { songs = model.favorites }
        }
        .sheet(isPresented: $isAddingTracks) {
            AddTracksSheet(playlist: currentPlaylist)
                .environment(model)
        }
        .alert("Rename playlist", isPresented: $isRenaming) {
            TextField("Playlist Name", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                let name = renameText
                Task { await model.renamePlaylist(currentPlaylist, to: name) }
            }
        } message: {
            Text(isLocal
                ? "The new name is only saved on this device."
                : "The new name will sync to Synology.")
        }
        .confirmationDialog(
            "Delete “\(currentPlaylist.displayName)”?",
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete playlist", role: .destructive) {
                Task {
                    if await model.deletePlaylist(currentPlaylist) {
                        dismiss()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(model.connection.isDemo
                ? "Only the demo playlist will be deleted; songs will not be affected."
                : isLocal
                    ? "When you have write permission, deletions sync to Synology; without permission, only the on-device copy is deleted. Song files are not affected."
                    : "The playlist will be deleted from Synology Audio Station. Song files are not affected.")
        }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 16) {
            ZStack {
                PlaylistCoverArt(playlist: currentPlaylist, size: 124, cornerRadius: 18)
                if playlist.isFavorites {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(.black.opacity(0.28))
                        .clipShape(Circle())
                }
            }
            .shadow(color: .black.opacity(0.22), radius: 16, y: 8)

            VStack(alignment: .leading, spacing: 6) {
                Text(currentPlaylist.displayName)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                HStack(spacing: 6) {
                    Text(playlistLabel)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(AppTheme.elevated(scheme))
                        .clipShape(Capsule())
                    Text("\(displaySongs.count) songs")
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                }
                Text(TimeFormatting.totalDuration(displaySongs.totalDuration))
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
            }
            .padding(.bottom, 4)
        }
        .padding(.top, 8)
    }

    private var playlistLabel: LocalizedStringKey {
        if playlist.isFavorites { return "On-device Favorites" }
        if isLocal { return "Local Playlists" }
        return currentPlaylist.kind == .smart ? "Smart Playlist" : "Synology Playlists"
    }

    private var actions: some View {
        HStack(spacing: 10) {
            PlayAllButton {
                model.playAll(playableSongs)
            }
            .disabled(playableSongs.isEmpty)
            ShuffleButton {
                model.playAll(playableSongs, shuffled: true)
            }
            .disabled(playableSongs.isEmpty)
            if canEdit {
                Button {
                    isAddingTracks = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                        .frame(width: 38, height: 38)
                        .background(AppTheme.elevated(scheme))
                        .clipShape(Circle())
                }
                .buttonStyle(PressableButtonStyle())
                .accessibilityLabel("Add Songs")
                .accessibilityIdentifier("addPlaylistTracks")
            }
            Spacer()
            Menu {
                Button {
                    model.playAll(playableSongs, shuffled: true)
                } label: {
                    Label("Shuffle", systemImage: "shuffle")
                }
                .disabled(playableSongs.isEmpty)
                if canEdit {
                    Divider()
                    Button {
                        isAddingTracks = true
                    } label: {
                        Label("Add Songs", systemImage: "plus")
                    }
                    Button {
                        renameText = currentPlaylist.displayName
                        isRenaming = true
                    } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        isConfirmingDelete = true
                    } label: {
                        Label("Delete playlist", systemImage: "trash")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
                    .frame(width: 38, height: 38)
                    .background(AppTheme.elevated(scheme))
                    .clipShape(Circle())
            }
        }
    }

    private var songList: some View {
        SongList(
            songs: displaySongs,
            context: playableSongs,
            showAlbum: true,
            playlistID: canEdit ? currentPlaylist.id : nil
        )
    }

    private func load() async {
        didLoad = false
        if playlist.isFavorites {
            songs = model.favorites
            didLoad = true
            return
        }
        songs = await model.playlistSongs(for: currentPlaylist)
        didLoad = true
    }
}

private struct AddTracksSheet: View {
    let playlist: Playlist

    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""

    private var results: [Song] {
        guard !query.isEmpty else { return model.songs }
        return model.songs.filter { $0.matches(query) }
    }

    private var currentPlaylist: Playlist {
        model.playlist(withID: playlist.id) ?? playlist
    }

    private var existingIDs: Set<String> {
        Set((model.playlistSongsCache[playlist.id] ?? []).map(\.id))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    InlineSearchField(text: $query, placeholder: "Search songs, artists, or albums")
                        .padding(.bottom, 10)

                    if results.isEmpty {
                        EmptyStateView(
                            icon: "magnifyingglass",
                            title: "No songs found",
                            message: "Try a different keyword."
                        )
                    } else {
                        SongList(
                            songs: results,
                            showsIndex: false,
                            showAlbum: true,
                            showMenu: false,
                            showDuration: false,
                            onTap: addSongIfNeeded,
                            accessory: addTrackAccessory
                        )
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(AppTheme.background(scheme).ignoresSafeArea())
            .navigationTitle("Add Songs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func addSongIfNeeded(_ song: Song) {
        guard !existingIDs.contains(song.id) else { return }
        Task { await model.add(song, to: currentPlaylist) }
    }

    private func addTrackAccessory(_ song: Song) -> AnyView {
        let isAdded = existingIDs.contains(song.id)
        return AnyView(
            Button {
                addSongIfNeeded(song)
            } label: {
                Image(systemName: isAdded ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(isAdded ? Color.green : AppTheme.accent)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .disabled(isAdded)
            .accessibilityLabel(isAdded ? "Already in Playlist" : "Add to Playlist")
            .accessibilityIdentifier("addPlaylistSong-\(song.id)")
        )
    }
}
