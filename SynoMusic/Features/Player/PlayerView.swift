import SwiftUI
import SynoMusicCore
import AVKit

struct PlayerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Layout {
        static let contentInset: CGFloat = 28
        static let controlsBottomInset: CGFloat = 20
    }

    @AppStorage("player.squareArtwork") private var squareArtwork = false
    @State private var showLyrics = false
    @State private var artwork: UIImage?
    @State private var artworkSongID: String?
    @State private var trackTransitionDirection: CGFloat = 1
    @GestureState private var cardDragOffset: CGFloat = 0
    @GestureState private var dismissDragOffset: CGFloat = 0

    var body: some View {
        @Bindable var model = model
        return ZStack {
            // The backdrop gets its own full-bleed reader so the gradient and
            // blurred artwork reach the status bar and the home-indicator strip
            // instead of stopping at the safe-area boundary.
            GeometryReader { fullGeometry in
                background(for: model.player.currentSong, size: fullGeometry.size)
            }
            .ignoresSafeArea()

            GeometryReader { geometry in
                let song = model.player.currentSong
                let artworkHeight = max(0, min(geometry.size.width - 64, geometry.size.height - 352, 340))
                ZStack {
                    if let song {
                        VStack(spacing: 0) {
                            topBar(song)
                                .padding(.horizontal, Layout.contentInset)
                                .padding(.top, 12)

                            Spacer(minLength: 10)

                            Group {
                                if showLyrics {
                                    LyricsPane(
                                        lyrics: model.currentLyrics,
                                        onlineLookupEnabled: model.onlineLyricsEnabled,
                                        isLoading: model.lyricsLoading,
                                        onSeek: { model.player.seek(to: $0) },
                                        onDismiss: { showLyrics = false }
                                    )
                                    .transition(.opacity.combined(with: .move(edge: .trailing)))
                                } else {
                                    artworkView(song: song, diameter: max(0, artworkHeight - 24))
                                        .contentShape(Rectangle())
                                        .onTapGesture { showLyrics = true }
                                        .accessibilityAddTraits(.isButton)
                                        .accessibilityLabel("显示歌词")
                                        .accessibilityIdentifier("vinylLyricsToggle")
                                        .transition(.opacity.combined(with: .move(edge: .leading)))
                                }
                            }
                            .id(song.id)
                            .frame(maxWidth: .infinity)
                            .frame(height: artworkHeight)
                            .contentShape(Rectangle())
                            .offset(x: cardDragOffset)
                            .scaleEffect(1 - min(abs(cardDragOffset) / max(geometry.size.width, 1) * 0.10, 0.05))
                            .rotation3DEffect(
                                .degrees(Double(cardDragOffset / max(geometry.size.width, 1)) * 4),
                                axis: (x: 0, y: 1, z: 0),
                                perspective: 0.25
                            )
                            .transition(trackCardTransition)
                            .simultaneousGesture(trackSwipeGesture)
                            .animation(.easeInOut(duration: 0.28), value: showLyrics)

                            Spacer(minLength: 8)

                            if !showLyrics {
                                PlayerLyricPreview {
                                    withAnimation(.easeInOut(duration: 0.25)) { showLyrics = true }
                                }
                                    .padding(.horizontal, Layout.contentInset)
                                    .padding(.bottom, 4)
                            }

                            songInfo(song)
                                .padding(.horizontal, Layout.contentInset)
                                .padding(.top, showLyrics ? 8 : 0)

                            PlayerProgressBar(song: song)
                                .padding(.horizontal, Layout.contentInset)
                                .padding(.top, 10)

                            controls
                                .padding(.horizontal, Layout.contentInset)
                                .padding(.top, 10)
                                .padding(.bottom, Layout.controlsBottomInset)
                        }
                        .overlay(alignment: .top) {
                            if case .failed(let message) = model.player.status {
                                errorBanner(message)
                                    .padding(.horizontal, Layout.contentInset)
                                    .padding(.top, 82)
                                    .transition(.move(edge: .top).combined(with: .opacity))
                            }
                        }
                        .animation(.easeInOut(duration: 0.22), value: model.player.status)
                    } else {
                        emptyState
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .offset(y: dismissDragOffset)
                .scaleEffect(1 - min(dismissDragOffset / max(geometry.size.height, 1), 0.06))
            }
        }
        .background(Color(hex: 0x050506))
        .animation(reduceMotion ? nil : .interactiveSpring(response: 0.28, dampingFraction: 0.9), value: dismissDragOffset)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $model.showQueue) {
            QueueView()
                .environment(model)
        }
        .task(id: "\(model.player.currentSong?.id ?? "")#\(model.artworkVersion(for: model.player.currentSong))") {
            await loadArtwork()
        }
        .simultaneousGesture(dismissGesture)
    }

    // MARK: - Background

    private func background(for song: Song?, size: CGSize) -> some View {
        let seed = song?.visualSeed ?? 0
        let palette = ArtworkPalette.palette(for: seed)
        return ZStack {
            // Opaque base so no window colour can peek through at the edges.
            Color(hex: 0x050506)

            LinearGradient(
                colors: [
                    Color(uiColor: palette.mid).opacity(0.55),
                    Color(hex: 0x0D0D10),
                    Color(hex: 0x050506)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            if let artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width * 1.35, height: size.height * 1.35)
                    .blur(radius: 70)
                    .opacity(0.36)
            }

            Circle()
                .fill(Color(uiColor: palette.start).opacity(0.18))
                .frame(width: size.width * 1.1, height: size.width * 1.1)
                .blur(radius: 90)
                .offset(y: -size.height * 0.35)

            LinearGradient(
                colors: [.clear, .black.opacity(0.48)],
                startPoint: .center,
                endPoint: .bottom
            )

            Color.black.opacity(0.20)
        }
    }

    // MARK: - Dismiss gesture

    /// Swipe down anywhere on the player to collapse it back into the mini
    /// player, matching the standard music-app interaction. Lyrics are excluded
    /// so their scroll view keeps its own vertical gesture.
    private var dismissGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .updating($dismissDragOffset) { value, offset, _ in
                guard !showLyrics else { return }
                let translation = value.translation
                guard translation.height > 0,
                      translation.height > abs(translation.width) * 1.2 else { return }
                offset = translation.height
            }
            .onEnded { value in
                guard !showLyrics else { return }
                let translation = value.translation
                guard translation.height > 0,
                      translation.height > abs(translation.width) * 1.2 else { return }
                let projected = value.predictedEndTranslation.height
                guard translation.height > 110 || projected > 220 else { return }
                Haptics.tap()
                dismiss()
            }
    }

    // MARK: - Top bar

    private func topBar(_ song: Song) -> some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.10))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭播放器")
            .accessibilityIdentifier("playerClose")

            VStack(spacing: 2) {
                Text("正在播放")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(.white.opacity(0.55))
                Text(sourceLabel)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.30))
                    .lineLimit(1)
                if let lyricsSourceLabel {
                    Text(lyricsSourceLabel)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.42))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)

            PlayerMoreMenu(song: song, showLyrics: $showLyrics)
                .equatable()
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 40).onEnded { value in
                // While lyrics are shown the global swipe-down handler is
                // disabled, so the top bar keeps its own collapse gesture.
                guard showLyrics else { return }
                if value.translation.height > 90, abs(value.translation.width) < 100 {
                    dismiss()
                }
            }
        )
    }

    // MARK: - Artwork

    /// How far the record travels while sliding out of / into the screen. It
    /// only needs to be wider than any iPhone so the card fully leaves view.
    private static let trackSlideDistance: CGFloat = 520

    private var trackSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($cardDragOffset) { value, offset, _ in
                let horizontal = value.translation.width
                let vertical = value.translation.height
                guard abs(horizontal) > 16, abs(horizontal) > abs(vertical) * 1.25 else { return }
                offset = max(-56, min(56, horizontal * 0.35))
            }
            .onEnded { value in
                let horizontal = value.translation.width
                let vertical = value.translation.height
                guard abs(horizontal) >= 52, abs(horizontal) > abs(vertical) * 1.25 else { return }
                Haptics.tap()
                switchTrack(forward: horizontal < 0)
            }
    }

    private var trackCardTransition: AnyTransition {
        let distance = Self.trackSlideDistance
        let insertionX = trackTransitionDirection > 0 ? distance : -distance
        return .asymmetric(
            insertion: .offset(x: insertionX),
            removal: .offset(x: -insertionX)
        )
    }

    /// Moves to the adjacent track and animates the record out in the swipe
    /// direction while the next record enters from the opposite edge.
    private func switchTrack(forward: Bool) {
        let canSwitch = forward ? model.player.hasNext : model.player.hasPrevious
        guard canSwitch else { return }
        trackTransitionDirection = forward ? 1 : -1
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            if forward {
                model.player.next()
            } else {
                model.player.skipToPrevious()
            }
        }
    }

    private func artworkView(song: Song, diameter: CGFloat) -> some View {
        Group {
            if squareArtwork {
                SongLeadingArtwork(song: song, cornerRadius: 16)
                    .frame(width: diameter, height: diameter)
                    .shadow(color: .black.opacity(0.32), radius: 16, y: 10)
            } else {
                VinylRecordView(song: song, diameter: diameter, isPlaying: model.player.isPlaying)
            }
        }
        .id(song.id)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 2)
    }

    // MARK: - Song info

    private func songInfo(_ song: Song) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(song.unknownSafeTitle)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                HStack(spacing: 7) {
                    Text(song.unknownSafeArtist)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.58))
                        .lineLimit(1)
                    if let badge = song.qualityBadge {
                        Text(badge)
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.white.opacity(0.35), lineWidth: 0.5))
                    }
                }
            }
            Spacer(minLength: 6)
            Button {
                Task { await model.toggleFavorite(song) }
            } label: {
                Image(systemName: model.isFavorite(song) ? "heart.fill" : "heart")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(model.isFavorite(song) ? AppTheme.accent : .white.opacity(0.85))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.10))
                    .clipShape(Circle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(model.isFavorite(song) ? "取消喜欢" : "喜欢")

        }
    }

    // MARK: - Controls

    private var playbackModeLabel: String {
        if model.player.queue.repeatMode == .one { return "单曲循环" }
        return model.player.queue.shuffleEnabled ? "随机播放" : "顺序播放"
    }

    private var playbackModeIcon: String {
        if model.player.queue.repeatMode == .one { return "repeat.1" }
        return model.player.queue.shuffleEnabled ? "shuffle" : "repeat"
    }

    private func cyclePlaybackMode() {
        if model.player.queue.repeatMode == .one {
            if model.player.queue.shuffleEnabled { model.player.toggleShuffle() }
            model.player.setRepeatMode(.off)
        } else if model.player.queue.shuffleEnabled {
            model.player.toggleShuffle()
            model.player.setRepeatMode(.one)
        } else {
            model.player.setRepeatMode(.off)
            model.player.toggleShuffle()
        }
    }

    private var controls: some View {
        HStack(spacing: 0) {
            Button {
                Haptics.tap()
                cyclePlaybackMode()
            } label: {
                Image(systemName: playbackModeIcon)
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle((model.player.queue.shuffleEnabled || model.player.queue.repeatMode == .one) ? AppTheme.accent : .white.opacity(0.68))
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("播放模式")
            .accessibilityValue(playbackModeLabel)
            .accessibilityHint("轻点切换顺序播放、随机播放或单曲循环")
            .accessibilityIdentifier("playbackModeButton")

            Button {
                Haptics.tap()
                if model.player.currentTime > 3 {
                    model.player.seek(to: 0)
                } else {
                    switchTrack(forward: false)
                }
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.white.opacity(0.88))
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("上一首")

            Button {
                Haptics.tap()
                model.player.togglePlayPause()
            } label: {
                Group {
                    if model.player.showsBufferingIndicator {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: model.player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 36, weight: .semibold))
                            .foregroundStyle(.white)
                            .offset(x: model.player.isPlaying ? 0 : 2)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(model.player.isPlaying ? "暂停" : "播放")
            .accessibilityIdentifier("playPauseButton")

            Button {
                Haptics.tap()
                switchTrack(forward: true)
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.white.opacity(0.88))
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("下一首")

            queueButton
        }
    }

    private var queueButton: some View {
        Button {
            Haptics.tap()
            model.showQueue = true
        } label: {
            Image(systemName: "list.bullet")
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(.white.opacity(0.68))
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("播放队列")
        .accessibilityValue("\(model.player.queue.count) 首歌曲")
        .accessibilityIdentifier("queueButton")
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(2)
                Spacer()
                Button("重试") {
                    Haptics.tap()
                    model.player.retryCurrent()
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        .background(.white.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "music.note")
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(.white.opacity(0.4))
            Text("还没有正在播放的歌曲")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
            Text("从推荐、歌单或歌手中选择一首歌开始吧。")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.4))
            Button("返回") { dismiss() }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 22)
                .frame(height: 38)
                .background(.white.opacity(0.12))
                .clipShape(Capsule())
                .padding(.top, 8)
        }
    }

    private var sourceLabel: String {
        if model.connection.isDemo { return "本地演示音频" }
        if case .connected = model.connection { return "来自群晖 NAS · 原始码流" }
        return "离线播放"
    }

    private var lyricsSourceLabel: String? {
        switch model.lyricsSource {
        case .audioStation:
            return model.connection.isDemo ? "歌词来自本地演示" : "歌词来自 Audio Station"
        case .lrclib:
            return "歌词来自 LRCLIB"
        case nil:
            return nil
        }
    }

    private func loadArtwork() async {
        guard let song = model.player.currentSong else {
            artwork = nil
            artworkSongID = nil
            return
        }
        if artworkSongID != song.id {
            artwork = nil
            artworkSongID = song.id
        }
        let candidate = await model.artworkImage(for: song)
        guard !Task.isCancelled else { return }
        artwork = candidate
    }
}

// MARK: - Playback-clock views

/// The lyric preview and the progress bar are the only parts of the player
/// that read `PlayerEngine.currentTime`, which ticks four times a second.
/// Keeping that dependency inside these small subviews stops the whole player
/// (and the open `Menu` in its top bar) from being rebuilt on every tick.
private struct PlayerLyricPreview: View {
    @Environment(AppModel.self) private var model
    var onOpen: () -> Void

    var body: some View {
        Group {
            if model.lyricsLoading {
                Text("歌词加载中…")
            } else if let lyric = currentLyricText {
                Button(action: onOpen) {
                    Text(lyric)
                        .lineLimit(1)
                        .foregroundStyle(.white.opacity(0.64))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Text(" ")
            }
        }
        .font(.system(size: 16))
        .frame(height: 44)
        .frame(maxWidth: .infinity)
    }

    private var currentLyricText: String? {
        guard let lyrics = model.currentLyrics, lyrics.isSynced,
              let index = lyrics.index(at: model.player.currentTime),
              lyrics.lines.indices.contains(index) else { return nil }
        let text = lyrics.lines[index].text.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }
}

private struct PlayerProgressBar: View {
    let song: Song
    @Environment(AppModel.self) private var model
    @State private var isScrubbing = false
    @State private var scrubFraction: Double = 0

    var body: some View {
        let duration = max(model.player.duration, song.duration)
        let rawFraction = isScrubbing
            ? scrubFraction
            : (duration > 0 && duration.isFinite ? min(max(model.player.currentTime / duration, 0), 1) : 0)
        let fraction = rawFraction.isFinite ? rawFraction : 0
        let displayedTime = isScrubbing ? fraction * duration : model.player.currentTime
        let thickness: CGFloat = isScrubbing ? 6 : 3.5
        let thumb: CGFloat = isScrubbing ? 20 : 13

        VStack(spacing: 3) {
            GeometryReader { geometry in
                let width = geometry.size.width
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.16))
                        .frame(height: thickness)
                    Capsule()
                        .fill(.white)
                        .frame(width: max(0, width * fraction), height: thickness)
                    Circle()
                        .fill(.white)
                        .frame(width: thumb, height: thumb)
                        .shadow(color: .black.opacity(0.25), radius: 3)
                        .offset(x: max(0, min(width - thumb, width * fraction - thumb / 2)))
                }
                .frame(height: 44)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !isScrubbing {
                                isScrubbing = true
                                model.player.isScrubbing = true
                            }
                            scrubFraction = min(max(value.location.x / max(width, 1), 0), 1)
                        }
                        .onEnded { _ in
                            let target = scrubFraction * duration
                            model.player.seek(to: target)
                            model.player.isScrubbing = false
                            isScrubbing = false
                            model.playerDidChange()
                        }
                )
            }
            .frame(height: 44)

            HStack {
                Text(TimeFormatting.duration(displayedTime.isFinite ? displayedTime : 0))
                    .foregroundStyle(.white.opacity(isScrubbing ? 1 : 0.65))
                    .scaleEffect(isScrubbing ? 1.25 : 1, anchor: .leading)
                Spacer()
                Text(TimeFormatting.duration(duration))
            }
            .font(.system(size: 12, weight: .medium, design: .rounded).monospacedDigit())
            .foregroundStyle(.white.opacity(0.65))
        }
        .onChange(of: song.id) { _, _ in
            if isScrubbing { model.player.isScrubbing = false }
            isScrubbing = false
            scrubFraction = 0
        }
    }
}

/// Isolated, equatable so unrelated player updates never rebuild the presented
/// `Menu` (which made UIKit dismiss/re-present it in a visible flash).
private struct PlayerMoreMenu: View, Equatable {
    let song: Song
    @Binding var showLyrics: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("player.squareArtwork") private var squareArtwork = false

    static func == (lhs: PlayerMoreMenu, rhs: PlayerMoreMenu) -> Bool {
        lhs.song.id == rhs.song.id
    }

    var body: some View {
        Menu {
            Button {
                squareArtwork.toggle()
                showLyrics = false
            } label: {
                Label(squareArtwork ? "切换到黑胶唱片" : "切换到方形封面", systemImage: squareArtwork ? "opticaldisc" : "photo")
            }
            Divider()
            Menu {
                Button("关闭定时") { model.cancelSleepTimer() }
                Button("15 分钟") { model.startSleepTimer(minutes: 15) }
                Button("30 分钟") { model.startSleepTimer(minutes: 30) }
                Button("60 分钟") { model.startSleepTimer(minutes: 60) }
            } label: {
                Label("睡眠定时", systemImage: "moon.zzz")
            }
            Divider()
            Button(role: .destructive) {
                model.player.stopAndClear()
                dismiss()
            } label: {
                Label("停止播放", systemImage: "stop.fill")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.10))
                .clipShape(Circle())
        }
        .accessibilityLabel("更多播放选项")
    }
}

// MARK: - Lyrics

struct LyricsPane: View {
    let lyrics: Lyrics?
    let onlineLookupEnabled: Bool
    let isLoading: Bool
    var onSeek: (TimeInterval) -> Void
    var onDismiss: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var followsCurrentLine = true
    @State private var resumeFollowingTask: Task<Void, Never>?

    private var currentIndex: Int? {
        lyrics?.index(at: model.player.currentTime)
    }

    var body: some View {
        Group {
            if isLoading {
                VStack(spacing: 12) {
                    ProgressView().tint(.white.opacity(0.7))
                    Text("正在加载歌词…")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.4))
                }
            } else if let lyrics, lyrics.isSynced {
                syncedLyrics(lyrics)
            } else if let plain = lyrics?.plainText, !plain.isEmpty {
                ScrollView(showsIndicators: false) {
                    Text(plain)
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineSpacing(10)
                        .multilineTextAlignment(.center)
                        .onTapGesture { }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 60)
                        .padding(.horizontal, 6)
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "text.alignleft")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(.white.opacity(0.25))
                    Text("暂无歌词")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                    Text(emptyStateDetail)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.3))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { onDismiss() }
        .accessibilityIdentifier("lyricsPane")
        .onDisappear { resumeFollowingTask?.cancel() }
    }

    private var emptyStateDetail: String {
        if onlineLookupEnabled {
            return "Audio Station 与 LRCLIB 都没有匹配到歌词"
        }
        return "Audio Station 没有匹配到歌词，在线补全已关闭"
    }

    private func syncedLyrics(_ lyrics: Lyrics) -> some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    ForEach(lyrics.lines) { line in
                        let isCurrent = line.id == currentIndex
                        Text(line.text.isEmpty ? "♪" : line.text)
                            .font(.system(size: isCurrent ? 18 : 15, weight: isCurrent ? .semibold : .regular))
                            .foregroundStyle(.white.opacity(isCurrent ? 0.95 : 0.34))
                            .multilineTextAlignment(.center)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    onDismiss()
                                } else {
                                    onSeek(line.time)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .scaleEffect(isCurrent ? 1.02 : 1)
                            .animation(.easeInOut(duration: 0.25), value: isCurrent)
                            .id(line.id)
                    }
                }
                .padding(.vertical, 120)
                .padding(.horizontal, 8)
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { _ in pauseAutomaticFollowing() }
                    .onEnded { _ in scheduleFollowingResume(using: proxy) }
            )
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.18),
                        .init(color: .black, location: 0.82),
                        .init(color: .clear, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .onChange(of: currentIndex) { _, index in
                guard followsCurrentLine, let index else { return }
                if reduceMotion {
                    proxy.scrollTo(index, anchor: .center)
                } else {
                    withAnimation(.easeInOut(duration: 0.35)) {
                        proxy.scrollTo(index, anchor: .center)
                    }
                }
            }
            .onAppear {
                guard let index = currentIndex else { return }
                proxy.scrollTo(index, anchor: .center)
            }
        }
    }

    private func pauseAutomaticFollowing() {
        resumeFollowingTask?.cancel()
        followsCurrentLine = false
    }

    private func scheduleFollowingResume(using proxy: ScrollViewProxy) {
        resumeFollowingTask?.cancel()
        resumeFollowingTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            followsCurrentLine = true
            guard let index = currentIndex else { return }
            if reduceMotion {
                proxy.scrollTo(index, anchor: .center)
            } else {
                withAnimation(.easeInOut(duration: 0.3)) {
                    proxy.scrollTo(index, anchor: .center)
                }
            }
        }
    }
}

// MARK: - AirPlay

struct AirPlayRouteButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor.white.withAlphaComponent(0.8)
        view.activeTintColor = UIColor(AppTheme.accent)
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
