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
                        Text("\(model.albums.count) 张专辑")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(AppTheme.primaryText(scheme))
                        Text("按专辑整理的全部音乐")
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
                    InlineSearchField(text: $query, placeholder: "搜索专辑或歌手")
                }

                if albums.isEmpty {
                    EmptyStateView(
                        icon: query.isEmpty ? "rectangle.stack" : "magnifyingglass",
                        title: query.isEmpty ? "还没有专辑" : "没有找到相关专辑",
                        message: query.isEmpty
                            ? "连接 NAS 并同步音乐后，专辑会出现在这里。"
                            : "换个关键词试试。"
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
        .navigationTitle("所有专辑")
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
            Text("\(album.displayArtist) · \(album.songCount) 首")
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
    let emptyTitle: String
    let emptyMessage: String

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
                        Button {
                            model.addToQueue(displaySongs)
                        } label: {
                            Label("加入队列", systemImage: "text.badge.plus")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(AppTheme.secondaryText(scheme))
                                .padding(.horizontal, 11)
                                .frame(height: 32)
                                .background(AppTheme.elevated(scheme))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if songs.count > 8 {
                    InlineSearchField(text: $query, placeholder: "在\(title)中搜索")
                }

                if displaySongs.isEmpty {
                    EmptyStateView(
                        icon: query.isEmpty ? icon : "magnifyingglass",
                        title: query.isEmpty ? emptyTitle : "没有找到相关歌曲",
                        message: query.isEmpty ? emptyMessage : "换个关键词试试。"
                    )
                    .padding(.top, 8)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(displaySongs.enumerated()), id: \.element.id) { index, song in
                            SongRow(
                                song: song,
                                context: displaySongs,
                                index: index + 1,
                                showAlbum: true
                            )
                            if song.id != displaySongs.last?.id {
                                Divider().overlay(AppTheme.separator(scheme))
                            }
                        }
                    }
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
                Text("\(subtitle) · \(songs.count) 首 · \(TimeFormatting.totalDuration(songs.totalDuration))")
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

    private var displaySongs: [Song] {
        if playlist.isFavorites {
            return model.favorites
        }
        if isLocal, let cached = model.playlistSongsCache[currentPlaylist.id] {
            return cached
        }
        return songs
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                actions

                if !didLoad {
                    HStack(spacing: 8) {
                        ProgressView().tint(AppTheme.accent)
                        Text("正在加载歌单…")
                            .font(.system(size: 12))
                            .foregroundStyle(AppTheme.secondaryText(scheme))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                } else if displaySongs.isEmpty {
                    EmptyStateView(
                        icon: "music.note.list",
                        title: "歌单里还没有歌曲",
                        message: playlist.isFavorites
                            ? "从歌曲菜单或播放页添加喜欢，把心动旋律收进这里。"
                            : isLocal
                                ? "从曲库挑选一些歌曲，组成属于你的播放顺序。"
                                : "在群晖 Audio Station 中为这个歌单添加歌曲后，重新进入即可看到。",
                        actionTitle: isLocal ? "添加歌曲" : nil,
                        action: isLocal ? { isAddingTracks = true } : nil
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
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task(id: playlist.id) {
            await load()
        }
        .onChange(of: model.favorites) { _, _ in
            if playlist.isFavorites { songs = model.favorites }
        }
        .sheet(isPresented: $isAddingTracks) {
            AddTracksSheet(playlist: currentPlaylist)
                .environment(model)
        }
        .alert("重命名歌单", isPresented: $isRenaming) {
            TextField("歌单名称", text: $renameText)
            Button("取消", role: .cancel) {}
            Button("保存") {
                let name = renameText
                Task { await model.renamePlaylist(currentPlaylist, to: name) }
            }
        } message: {
            Text("新的名称只会保存在这台设备。")
        }
        .confirmationDialog(
            "删除「\(currentPlaylist.displayName)」？",
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("删除歌单", role: .destructive) {
                Task {
                    if await model.deletePlaylist(currentPlaylist) {
                        dismiss()
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只会删除本机的歌单，曲库和 NAS 中的歌曲不会受影响。")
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
                    Text("\(displaySongs.count) 首")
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

    private var playlistLabel: String {
        if playlist.isFavorites { return "本机收藏" }
        if isLocal { return "自建歌单" }
        return currentPlaylist.kind == .smart ? "智能歌单" : "群晖歌单"
    }

    private var actions: some View {
        HStack(spacing: 10) {
            PlayAllButton {
                model.playAll(displaySongs)
            }
            ShuffleButton {
                model.playAll(displaySongs, shuffled: true)
            }
            if isLocal {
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
                .accessibilityLabel("添加歌曲")
                .accessibilityIdentifier("addPlaylistTracks")
            }
            Spacer()
            Menu {
                Button {
                    model.addToQueue(displaySongs)
                } label: {
                    Label("加入播放队列", systemImage: "text.badge.plus")
                }
                Button {
                    model.playAll(displaySongs, shuffled: true)
                } label: {
                    Label("随机播放", systemImage: "shuffle")
                }
                if isLocal {
                    Divider()
                    Button {
                        isAddingTracks = true
                    } label: {
                        Label("添加歌曲", systemImage: "plus")
                    }
                    Button {
                        renameText = currentPlaylist.displayName
                        isRenaming = true
                    } label: {
                        Label("重命名", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        isConfirmingDelete = true
                    } label: {
                        Label("删除歌单", systemImage: "trash")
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
        LazyVStack(spacing: 0) {
            ForEach(Array(displaySongs.enumerated()), id: \.element.id) { index, song in
                SongRow(
                    song: song,
                    context: displaySongs,
                    index: index + 1,
                    showAlbum: true,
                    playlistID: isLocal ? currentPlaylist.id : nil
                )
                if song.id != displaySongs.last?.id {
                    Divider().overlay(AppTheme.separator(scheme))
                }
            }
        }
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
                    InlineSearchField(text: $query, placeholder: "搜索歌曲、歌手或专辑")
                        .padding(.bottom, 10)

                    if results.isEmpty {
                        EmptyStateView(
                            icon: "magnifyingglass",
                            title: "没有找到歌曲",
                            message: "换个关键词试试。"
                        )
                    } else {
                        ForEach(results) { song in
                            AddTrackRow(
                                song: song,
                                isAdded: existingIDs.contains(song.id)
                            ) {
                                Task { await model.add(song, to: currentPlaylist) }
                            }

                            if song.id != results.last?.id {
                                Divider().overlay(AppTheme.separator(scheme))
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(AppTheme.background(scheme).ignoresSafeArea())
            .navigationTitle("添加歌曲")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct AddTrackRow: View {
    let song: Song
    let isAdded: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 12) {
            SongArtwork(song: song, cornerRadius: 9)
                .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 3) {
                Text(song.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                    .lineLimit(1)
                Text("\(song.unknownSafeArtist) · \(song.unknownSafeAlbum)")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
                    .lineLimit(1)
            }

            Spacer(minLength: 8)
            Button(action: action) {
                Image(systemName: isAdded ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(isAdded ? Color.green : AppTheme.accent)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .disabled(isAdded)
            .accessibilityLabel(isAdded ? "已在歌单中" : "添加到歌单")
            .accessibilityIdentifier("addPlaylistSong-\(song.id)")
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard !isAdded else { return }
            action()
        }
        .padding(.vertical, 7)
    }
}
