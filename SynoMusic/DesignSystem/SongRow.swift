import SwiftUI
import SynoMusicCore

enum SongRowDensity {
    case regular
    case compact
}

struct SongRow: View {
    let song: Song
    var context: [Song]?
    var index: Int?
    var showCover: Bool = true
    var showAlbum: Bool = false
    var showFavorite: Bool = false
    var showMenu: Bool = true
    var showDuration: Bool = true
    var playlistID: String?
    var density: SongRowDensity = .regular
    var onTap: (() -> Void)?

    private var needsRelink: Bool {
        model.needsPlaylistRelink(song, playlistID: playlistID)
    }

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.searchHighlight) private var searchHighlight
    @State private var swipeOpen = false
    @GestureState private var dragWidth: CGFloat = 0

    private var swipeOffset: CGFloat {
        let width = availableSwipeWidth
        return min(0, max(-width, (swipeOpen ? -width : 0) + dragWidth))
    }

    private let swipeActionWidth: CGFloat = 58

    private var isCurrent: Bool { model.player.currentSong?.id == song.id }
    private var isFavorite: Bool { model.isFavorite(song) }
    private var iconSize: CGFloat { density == .regular ? 48 : 40 }
    private var iconCornerRadius: CGFloat { density == .regular ? 12 : 8 }
    private var rowSpacing: CGFloat { density == .regular ? 12 : 10 }
    private var titleSize: CGFloat { density == .regular ? 15 : 14 }
    private var secondarySize: CGFloat { density == .regular ? 12 : 11 }
    private var verticalPadding: CGFloat { density == .regular ? 7 : 4 }

    var body: some View {
        ZStack(alignment: .trailing) {
            if showMenu && swipeOffset < 0 {
                swipeActions
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(width: -swipeOffset, alignment: .trailing)
                    .clipped()
                    .transition(.identity)
            }

            HStack(spacing: rowSpacing) {
            if let index {
                Text(String(format: "%02d", index))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(isCurrent ? AppTheme.accent : AppTheme.tertiaryText(scheme))
                    .frame(width: 22, alignment: .center)
            }

            if showCover {
                SongLeadingArtwork(song: song, cornerRadius: iconCornerRadius)
                    .frame(width: iconSize, height: iconSize)
                    .overlay(alignment: .bottomTrailing) {
                        if isCurrent {
                            PlaybackSpectrum(isPlaying: model.player.isPlaying && !model.player.isBuffering)
                                .foregroundStyle(.white)
                                .frame(width: 20, height: 20)
                                .background(AppTheme.accent, in: Circle())
                                .padding(3)
                        }
                    }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    highlightedSearchText(song.title, query: searchHighlight)
                        .font(.system(size: titleSize, weight: density == .regular ? .semibold : .medium))
                        .foregroundStyle(isCurrent ? AppTheme.accent : AppTheme.primaryText(scheme))
                        .lineLimit(1)
                    if density == .regular, let badge = song.qualityBadge {
                        TagChip(text: badge, color: song.isLikelyLossless ? Color(hex: 0xD4A64A) : AppTheme.accent)
                    }
                }
                HStack(spacing: 5) {
                    highlightedSearchText(song.unknownSafeArtist, query: searchHighlight)
                        .lineLimit(1)
                    if showAlbum {
                        Text("·")
                        highlightedSearchText(song.unknownSafeAlbum, query: searchHighlight)
                            .lineLimit(1)
                    }
                }
                .font(.system(size: secondarySize))
                .foregroundStyle(AppTheme.secondaryText(scheme))
                if needsRelink {
                    Text("需要重新关联")
                        .font(.system(size: secondarySize))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 4)

            if showDuration {
                Text(song.durationText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
                    .frame(width: 36, alignment: .trailing)
            }

            if isCurrent && !showCover {
                PlaybackSpectrum(isPlaying: model.player.isPlaying && !model.player.isBuffering)
                    .foregroundStyle(model.player.isPlaying ? AppTheme.accent : AppTheme.tertiaryText(scheme))
            }

            if showFavorite {
                Button {
                    Task { await model.toggleFavorite(song) }
                } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isFavorite ? AppTheme.accent : AppTheme.tertiaryText(scheme))
                        .frame(width: 30, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isFavorite ? "取消喜欢" : "喜欢")
            }

            if showMenu {
                Menu {
                    Button {
                        model.playNext(song)
                    } label: {
                        Label("下一首播放", systemImage: "text.line.first.and.arrowtriangle.forward")
                    }
                    .disabled(needsRelink)
                    Button {
                        model.addToQueue([song])
                    } label: {
                        Label("加入播放队列", systemImage: "text.badge.plus")
                    }
                    .disabled(needsRelink)
                    if !model.localPlaylists.isEmpty {
                        Menu {
                            ForEach(model.localPlaylists) { playlist in
                                Button {
                                    Task { await model.add(song, to: playlist) }
                                } label: {
                                    if model.playlistSongsCache[playlist.id]?.contains(where: { $0.id == song.id }) == true {
                                        Label(playlist.displayName, systemImage: "checkmark")
                                    } else {
                                        Text(playlist.displayName)
                                    }
                                }
                            }
                        } label: {
                            Label("加入歌单", systemImage: "music.note.list")
                        }
                        .disabled(needsRelink)
                    }
                    Divider()
                    Button {
                        Task { await model.toggleFavorite(song) }
                    } label: {
                        Label(isFavorite ? "取消喜欢" : "添加到我喜欢", systemImage: isFavorite ? "heart.slash" : "heart")
                    }
                    if let playlistID,
                       let playlist = model.playlist(withID: playlistID),
                       playlist.isLocal {
                        Divider()
                        Button(role: .destructive) {
                            Task { await model.remove(song, from: playlist) }
                        } label: {
                            Label("从歌单移除", systemImage: "minus.circle")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppTheme.tertiaryText(scheme))
                        .frame(width: 30, height: 36)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("更多操作")
            }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, verticalPadding)
            .background {
                ZStack {
                    // Only paint the opaque row background while the swipe
                    // actions are revealed. An always-on background layer per
                    // row adds an extra full-size layer to every list cell.
                    if swipeOffset < 0 {
                        AppTheme.background(scheme)
                    }
                    if isCurrent {
                        RoundedRectangle(cornerRadius: density == .regular ? 14 : 12, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        AppTheme.accent.opacity(0.10),
                                        AppTheme.accent.opacity(0.035)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                    }
                }
            }
            .offset(x: swipeOffset)
            // `simultaneousGesture` lets the enclosing ScrollView keep full
            // ownership of vertical drags. A regular `.gesture` here competed
            // with the scroll pan recognizer, making vertical scrolling feel
            // sticky/laggy.
            .simultaneousGesture(swipeGesture)
        }
        .clipShape(Rectangle())
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: swipeOpen)
        .onDisappear { swipeOpen = false }
        .contentShape(Rectangle())
        .onTapGesture {
            if swipeOffset != 0 {
                closeSwipeActions()
            } else {
                guard !needsRelink else { return }
                Haptics.tap()
                if let onTap {
                    onTap()
                } else {
                    model.play(song, context: context)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(song.title)，\(song.unknownSafeArtist)")
        .accessibilityValue(isCurrent ? "正在播放" : "")
        .accessibilityHint(needsRelink ? "需要重新关联" : "轻点播放，更多操作可用于加入喜欢、歌单或播放队列")
        .accessibilityIdentifier("songRow-\(song.id)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: isFavorite ? "取消喜欢" : "喜欢") {
            Task { await model.toggleFavorite(song) }
        }
        .accessibilityAction(named: "下一首播放") {
            guard !needsRelink else { return }
            model.playNext(song)
        }
    }

    private var swipeActions: some View {
        HStack(spacing: 0) {
            Button {
                Haptics.tap()
                Task { await model.toggleFavorite(song) }
                closeSwipeActions()
            } label: {
                swipeActionLabel(
                    title: isFavorite ? "取消" : "喜欢",
                    systemImage: isFavorite ? "heart.slash.fill" : "heart.fill",
                    color: Color(hex: 0xE75480)
                )
            }
            .accessibilityLabel(isFavorite ? "取消喜欢" : "喜欢")

            Button {
                Haptics.tap()
                model.playNext(song)
                closeSwipeActions()
            } label: {
                swipeActionLabel(
                    title: "下一首",
                    systemImage: "text.line.first.and.arrowtriangle.forward",
                    color: AppTheme.accent
                )
            }
            .disabled(needsRelink)
            .accessibilityLabel("下一首播放")

            if !model.localPlaylists.isEmpty {
                Menu {
                    ForEach(model.localPlaylists) { playlist in
                        Button {
                            Task { await model.add(song, to: playlist) }
                            closeSwipeActions()
                        } label: {
                            Label(playlist.displayName, systemImage: "music.note.list")
                        }
                    }
                } label: {
                    swipeActionLabel(
                        title: "歌单",
                        systemImage: "text.badge.plus",
                        color: Color(hex: 0x5B657A)
                    )
                }
                .disabled(needsRelink)
                .accessibilityLabel("加入歌单")
            }
        }
        .buttonStyle(.plain)
    }

    private func swipeActionLabel(title: String, systemImage: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
            Text(title)
                .font(.system(size: 9, weight: .medium))
        }
        .foregroundStyle(.white)
        .frame(width: swipeActionWidth)
        .frame(maxHeight: .infinity)
        .background(color)
        .contentShape(Rectangle())
    }

    private var availableSwipeWidth: CGFloat {
        let actionCount = model.localPlaylists.isEmpty ? 2 : 3
        return CGFloat(actionCount) * swipeActionWidth
    }

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 18)
            .updating($dragWidth) { value, width, _ in
                guard showMenu,
                      abs(value.translation.width) > 16,
                      abs(value.translation.width) > abs(value.translation.height) else { return }
                width = value.translation.width
            }
            .onEnded { value in
                guard showMenu,
                      abs(value.translation.width) > abs(value.translation.height) else { return }
                swipeOpen = value.predictedEndTranslation.width < -40
                    || (swipeOffset < -availableSwipeWidth / 2 && value.translation.width <= 0)
            }
    }

    private func closeSwipeActions() {
        swipeOpen = false
    }
}

/// Shared song-list container used by every song browsing surface.
struct SongList: View {
    let songs: [Song]
    var context: [Song]?
    var showsIndex: Bool = false
    var showAlbum: Bool = true
    var showFavorite: Bool = false
    var showMenu: Bool = true
    var showDuration: Bool = true
    var playlistID: String?
    var density: SongRowDensity = .regular
    var onTap: ((Song) -> Void)?
    var accessory: ((Song) -> AnyView)?

    @Environment(\.colorScheme) private var scheme
    @Environment(AppModel.self) private var model

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                HStack(spacing: 0) {
                    SongRow(
                        song: song,
                        context: context ?? songs,
                        index: showsIndex ? index + 1 : nil,
                        showAlbum: showAlbum,
                        showFavorite: showFavorite,
                        showMenu: showMenu,
                        showDuration: showDuration,
                        playlistID: playlistID,
                        density: density,
                        onTap: onTap.map { action in { action(song) } }
                    )
                    if let accessory {
                        accessory(song)
                    }
                }
                .onAppear {
                    model.prefetchArtwork(songs.dropFirst(index + 1).prefix(3))
                }
                if index < songs.count - 1 {
                    Divider().overlay(AppTheme.separator(scheme))
                }
            }
        }
    }
}
