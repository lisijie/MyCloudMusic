import SwiftUI
import SynoMusicCore
import AVKit

struct PlayerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    private enum Layout {
        static let contentInset: CGFloat = 28
        static let navigationInset: CGFloat = 40
        static let controlInset: CGFloat = 36
        static let bottomBarInset: CGFloat = 40
        static let bottomBarBottomInset: CGFloat = 20
    }

    @State private var showLyrics = false
    @State private var artwork: UIImage?
    @State private var isScrubbing = false
    @State private var scrubFraction: Double = 0
    @State private var trackTransitionDirection: CGFloat = 1
    @GestureState private var cardDragOffset: CGFloat = 0

    var body: some View {
        @Bindable var model = model
        return GeometryReader { geometry in
            let song = model.player.currentSong
            ZStack {
                background(for: song, size: geometry.size)

                if let song {
                    VStack(spacing: 0) {
                        topBar(song)
                            .padding(.horizontal, Layout.navigationInset)
                            .padding(.top, 12)

                        Spacer(minLength: 10)

                        Group {
                            if showLyrics {
                                LyricsPane(
                                    lyrics: model.currentLyrics,
                                    source: model.lyricsSource,
                                    onlineLookupEnabled: model.onlineLyricsEnabled,
                                    isLoading: model.lyricsLoading,
                                    currentTime: model.player.currentTime,
                                    onSeek: { model.player.seek(to: $0) }
                                )
                                .transition(.opacity.combined(with: .move(edge: .trailing)))
                            } else {
                                artworkView(song: song, size: geometry.size)
                                    .transition(.opacity.combined(with: .move(edge: .leading)))
                            }
                        }
                        .id(song.id)
                        .frame(maxWidth: .infinity)
                        .frame(height: max(0, min(geometry.size.width - 64, 340)))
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
                            currentLyricLine
                                .padding(.horizontal, Layout.contentInset)
                                .padding(.bottom, 4)
                        }

                        songInfo(song)
                            .padding(.horizontal, Layout.contentInset)
                            .padding(.top, showLyrics ? 8 : 0)

                        progressBar(song)
                            .padding(.horizontal, Layout.contentInset)
                            .padding(.top, 10)

                        controls
                            .padding(.horizontal, Layout.controlInset)
                            .padding(.top, 10)

                        bottomBar
                            .padding(.horizontal, Layout.bottomBarInset)
                            .padding(.top, 16)
                            .padding(.bottom, Layout.bottomBarBottomInset)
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
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $model.showQueue) {
            QueueView()
                .environment(model)
        }
        .task(id: model.player.currentSong?.id) {
            await loadArtwork()
        }
        .onChange(of: model.player.currentSong?.id) { _, _ in
            isScrubbing = false
            scrubFraction = 0
        }
    }

    // MARK: - Background

    private func background(for song: Song?, size: CGSize) -> some View {
        let seed = song?.visualSeed ?? 0
        let palette = ArtworkPalette.palette(for: seed)
        return ZStack {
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
                    .frame(width: size.width * 1.08, height: size.height * 1.08)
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
        .ignoresSafeArea()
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
                    .frame(width: 38, height: 38)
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
            }
            .frame(maxWidth: .infinity)

            Menu {
                Button {
                    Task { await model.toggleFavorite(song) }
                } label: {
                    Label(model.isFavorite(song) ? "取消喜欢" : "添加到我喜欢", systemImage: model.isFavorite(song) ? "heart.slash" : "heart")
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
                    .frame(width: 38, height: 38)
                    .background(.white.opacity(0.10))
                    .clipShape(Circle())
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 40).onEnded { value in
                if value.translation.height > 90, abs(value.translation.width) < 100 {
                    dismiss()
                }
            }
        )
    }

    // MARK: - Artwork

    private var trackSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($cardDragOffset) { value, offset, _ in
                let horizontal = value.translation.width
                let vertical = value.translation.height
                guard abs(horizontal) > 16, abs(horizontal) > abs(vertical) * 1.25 else { return }
                offset = max(-28, min(28, horizontal * 0.18))
            }
            .onEnded { value in
                let horizontal = value.translation.width
                let vertical = value.translation.height
                guard abs(horizontal) >= 52, abs(horizontal) > abs(vertical) * 1.25 else { return }
                Haptics.tap()
                let movesForward = horizontal < 0
                trackTransitionDirection = movesForward ? 1 : -1
                withAnimation(.spring(response: 0.44, dampingFraction: 0.86)) {
                    if movesForward {
                        model.player.next()
                    } else {
                        model.player.skipToPrevious()
                    }
                }
            }
    }

    private var trackCardTransition: AnyTransition {
        let distance: CGFloat = 36
        let insertionX = trackTransitionDirection > 0 ? distance : -distance
        return .asymmetric(
            insertion: .offset(x: insertionX)
                .combined(with: .opacity)
                .combined(with: .scale(scale: 0.96)),
            removal: .offset(x: -insertionX)
                .combined(with: .opacity)
                .combined(with: .scale(scale: 0.96))
        )
    }

    private func artworkView(song: Song, size: CGSize) -> some View {
        let diameter = max(170, min(size.width - 88, 312))
        return VinylRecordView(
            song: song,
            diameter: diameter,
            isPlaying: model.player.isPlaying
        )
        .id(song.id)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 2)
    }

    // MARK: - Song info

    private func songInfo(_ song: Song) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(song.title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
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
                    .frame(width: 42, height: 42)
                    .background(.white.opacity(0.10))
                    .clipShape(Circle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(model.isFavorite(song) ? "取消喜欢" : "喜欢")
        }
    }

    private var currentLyricLine: some View {
        Group {
            if model.lyricsLoading {
                Text("歌词加载中…")
            } else if let lyric = currentLyricText {
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) { showLyrics = true }
                } label: {
                    Text(lyric)
                        .lineLimit(1)
                        .foregroundStyle(.white.opacity(0.42))
                }
                .buttonStyle(.plain)
            } else {
                Text(" ")
            }
        }
        .font(.system(size: 12))
        .frame(height: 18)
        .frame(maxWidth: .infinity)
    }

    private var currentLyricText: String? {
        guard let lyrics = model.currentLyrics, lyrics.isSynced,
              let index = lyrics.index(at: model.player.currentTime),
              lyrics.lines.indices.contains(index) else { return nil }
        let text = lyrics.lines[index].text.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }

    // MARK: - Progress

    private func progressBar(_ song: Song) -> some View {
        let duration = max(model.player.duration, song.duration)
        let rawFraction = isScrubbing
            ? scrubFraction
            : (duration > 0 && duration.isFinite ? min(max(model.player.currentTime / duration, 0), 1) : 0)
        let fraction = rawFraction.isFinite ? rawFraction : 0
        let displayedTime = isScrubbing ? (scrubFraction * duration).isFinite ? scrubFraction * duration : 0 : (model.player.currentTime.isFinite ? model.player.currentTime : 0)

        return VStack(spacing: 3) {
            GeometryReader { geometry in
                let width = geometry.size.width
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.16))
                        .frame(height: 3.5)
                    Capsule()
                        .fill(.white)
                        .frame(width: max(0, width * fraction), height: 3.5)
                    Circle()
                        .fill(.white)
                        .frame(width: 13, height: 13)
                        .shadow(color: .black.opacity(0.25), radius: 3)
                        .offset(x: max(0, min(width - 13, width * fraction - 6.5)))
                        .scaleEffect(isScrubbing ? 1.15 : 1)
                }
                .frame(height: 22)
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
            .frame(height: 22)

            HStack {
                Text(isScrubbing ? TimeFormatting.duration(displayedTime) : TimeFormatting.duration(model.player.currentTime))
                Spacer()
                Text(TimeFormatting.duration(duration))
            }
            .font(.system(size: 10, weight: .medium, design: .rounded).monospacedDigit())
            .foregroundStyle(.white.opacity(0.38))
        }
    }

    // MARK: - Controls

    private var controls: some View {
        HStack(spacing: 0) {
            Button {
                Haptics.tap()
                model.player.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(model.player.queue.shuffleEnabled ? AppTheme.accent : .white.opacity(0.45))
                    .frame(width: 48, height: 48)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("随机播放")

            Spacer()

            Button {
                Haptics.tap()
                model.player.previous()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("上一首")

            Spacer()

            Button {
                Haptics.tap()
                model.player.togglePlayPause()
            } label: {
                ZStack {
                    Circle()
                        .fill(.white)
                        .frame(width: 70, height: 70)
                        .shadow(color: .white.opacity(0.12), radius: 16, y: 4)
                    if model.player.isBuffering || model.player.status.isLoading {
                        ProgressView()
                            .tint(.black)
                    } else {
                        Image(systemName: model.player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(Color(hex: 0x101012))
                            .offset(x: model.player.isPlaying ? 0 : 2)
                    }
                }
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(model.player.isPlaying ? "暂停" : "播放")
            .accessibilityIdentifier("playPauseButton")

            Spacer()

            Button {
                Haptics.tap()
                model.player.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("下一首")

            Spacer()

            Button {
                Haptics.tap()
                model.player.cycleRepeatMode()
            } label: {
                Image(systemName: model.player.queue.repeatMode == .one ? "repeat.1" : "repeat")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(model.player.queue.repeatMode == .off ? .white.opacity(0.45) : AppTheme.accent)
                    .frame(width: 48, height: 48)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("循环模式")
        }
    }

    // MARK: - Bottom bar

    private var bottomBar: some View {
        HStack(spacing: 24) {
            Button {
                model.showQueue = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                    Text("\(model.player.queue.count)")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 3.5)
                        .padding(.vertical, 1)
                        .background(.white.opacity(0.9))
                        .clipShape(Capsule())
                        .offset(x: 8, y: -6)
                }
                .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("播放队列")
            .accessibilityIdentifier("queueButton")

            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    showLyrics.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 15, weight: .medium))
                    Text(showLyrics ? "封面" : "歌词")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(showLyrics ? AppTheme.accent : .white.opacity(0.65))
                .frame(height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("lyricsToggle")

            AirPlayRouteButton()
                .frame(width: 30, height: 30)
                .opacity(0.75)

            Spacer()

            if model.sleepTimerEnd != nil {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(sleepLabel)
                        .font(.system(size: 9, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.55))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.white.opacity(0.08))
                        .clipShape(Capsule())
                }
            }

            Menu {
                Button {
                    Task { await model.toggleFavoriteForCurrent() }
                } label: {
                    Label(model.player.currentSong.map { model.isFavorite($0) } == true ? "取消喜欢" : "添加到我喜欢", systemImage: "heart")
                }
                Button {
                    if let song = model.player.currentSong {
                        model.playNext(song)
                    }
                } label: {
                    Label("下一首播放", systemImage: "text.line.first.and.arrowtriangle.forward")
                }
                Divider()
                Button("关闭播放器") { dismiss() }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 30, height: 36)
            }
        }
        .frame(height: 38)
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
                    model.player.togglePlayPause()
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

    private var sleepLabel: String {
        guard let end = model.sleepTimerEnd else { return "" }
        let remaining = max(0, Int(end.timeIntervalSinceNow))
        return String(format: "⏱ %d:%02d", remaining / 60, remaining % 60)
    }

    private func loadArtwork() async {
        guard let song = model.player.currentSong else {
            artwork = nil
            return
        }
        artwork = nil
        guard let url = await model.coverURL(for: song) else { return }
        artwork = await CoverImageCache.shared.image(for: url)
    }
}

// MARK: - Lyrics

struct LyricsPane: View {
    let lyrics: Lyrics?
    let source: AppModel.LyricsSource?
    let onlineLookupEnabled: Bool
    let isLoading: Bool
    let currentTime: TimeInterval
    var onSeek: (TimeInterval) -> Void

    private var currentIndex: Int? {
        lyrics?.index(at: currentTime)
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
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineSpacing(10)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 60)
                        .padding(.horizontal, 6)
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "quote.bubble")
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
        .overlay(alignment: .topTrailing) {
            if source == .lrclib, !isLoading {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.down.circle")
                    Text("歌词来自 LRCLIB · 已缓存")
                }
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.white.opacity(0.34))
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(.white.opacity(0.06))
                .clipShape(Capsule())
                .padding(.top, 4)
                .padding(.trailing, 4)
            }
        }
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
                            .font(.system(size: isCurrent ? 17 : 14, weight: isCurrent ? .semibold : .regular))
                            .foregroundStyle(.white.opacity(isCurrent ? 0.95 : 0.34))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .scaleEffect(isCurrent ? 1.02 : 1)
                            .animation(.easeInOut(duration: 0.25), value: isCurrent)
                            .id(line.id)
                            .onTapGesture { onSeek(line.time) }
                    }
                }
                .padding(.vertical, 120)
                .padding(.horizontal, 8)
            }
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
                guard let index else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(index, anchor: .center)
                }
            }
            .onAppear {
                guard let index = currentIndex else { return }
                proxy.scrollTo(index, anchor: .center)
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
