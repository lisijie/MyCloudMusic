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
    @AppStorage("player.levelEffectEnabled") private var levelEffectEnabled = true
    @AppStorage("player.levelEffectStyle") private var levelEffectStyleRaw = PlayerLevelEffectStyle.fluid.rawValue
    @State private var showLyrics = false
    @State private var showMoreMenu = false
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
                let levelStyle = PlayerLevelEffectStyle(rawValue: levelEffectStyleRaw) ?? .fluid
                let showsLevelEffect = levelEffectEnabled && !showLyrics
                let levelBandHeight: CGFloat = showsLevelEffect && levelStyle != .orbit ? 62 : 0
                let artworkHeight = max(
                    0,
                    min(geometry.size.width - 64, geometry.size.height - 352 - levelBandHeight, 340)
                )
                let artworkDiameter = max(
                    0,
                    artworkHeight - 24 - (showsLevelEffect && levelStyle == .orbit ? 30 : 0)
                )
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
                                    artworkView(song: song, diameter: artworkDiameter)
                                        .contentShape(Rectangle())
                                        .onTapGesture { showLyrics = true }
                                        .accessibilityAddTraits(.isButton)
                                        .accessibilityLabel("Show Lyrics")
                                        .accessibilityIdentifier("vinylLyricsToggle")
                                        .transition(.opacity.combined(with: .move(edge: .leading)))
                                }
                            }
                            .id(song.id)
                            .frame(maxWidth: .infinity)
                            .frame(height: artworkHeight)
                            .overlay {
                                if showsLevelEffect, levelStyle == .orbit {
                                    PlayerLevelEffect(
                                        style: .orbit,
                                        isPlaying: model.player.isPlaying,
                                        artworkDiameter: artworkDiameter,
                                        seed: song.visualSeed,
                                        levels: model.player.audioLevels,
                                        isSquareArtwork: squareArtwork
                                    )
                                }
                            }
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

                            if showsLevelEffect, levelStyle != .orbit {
                                PlayerLevelEffect(
                                    style: levelStyle,
                                    isPlaying: model.player.isPlaying,
                                    artworkDiameter: artworkDiameter,
                                    seed: song.visualSeed,
                                    levels: model.player.audioLevels,
                                    isSquareArtwork: squareArtwork
                                )
                                .frame(height: levelBandHeight)
                                .padding(.horizontal, Layout.contentInset)
                                .transition(.opacity)
                            }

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

                    if showMoreMenu, let song {
                        // Tap anywhere outside the compact menu to dismiss it.
                        Color.black.opacity(0.001)
                            .contentShape(Rectangle())
                            .ignoresSafeArea()
                            .onTapGesture { showMoreMenu = false }
                            .zIndex(30)

                        PlayerMoreMenuPanel(
                            song: song,
                            showLyrics: $showLyrics,
                            onDismiss: { showMoreMenu = false }
                        )
                        .padding(.top, 62)
                        .padding(.trailing, Layout.contentInset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .topTrailing)))
                        .zIndex(31)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .offset(y: dismissDragOffset)
                .scaleEffect(1 - min(dismissDragOffset / max(geometry.size.height, 1), 0.06))
                .animation(.easeOut(duration: 0.16), value: showMoreMenu)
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
                guard !showLyrics, !showMoreMenu else { return }
                let translation = value.translation
                guard translation.height > 0,
                      translation.height > abs(translation.width) * 1.2 else { return }
                offset = translation.height
            }
            .onEnded { value in
                guard !showLyrics, !showMoreMenu else { return }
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
            .accessibilityLabel("Close player")
            .accessibilityIdentifier("playerClose")

            VStack(spacing: 2) {
                Text("Now Playing")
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

            PlayerMoreMenuButton(isPresented: showMoreMenu) {
                showMoreMenu.toggle()
            }
            .equatable()
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 40).onEnded { value in
                // While lyrics are shown the global swipe-down handler is
                // disabled, so the top bar keeps its own collapse gesture.
                guard showLyrics, !showMoreMenu else { return }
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
            .accessibilityLabel(model.isFavorite(song) ? "Remove from Favorites" : "Like")

        }
    }

    // MARK: - Controls

    private var playbackModeLabel: LocalizedStringKey {
        if model.player.queue.repeatMode == .one { return "Repeat One" }
        return model.player.queue.shuffleEnabled ? "Shuffle" : "Play in order"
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
            .accessibilityLabel("Playback Mode")
            .accessibilityValue(playbackModeLabel)
            .accessibilityHint("Tap to switch between play in order, shuffle, and repeat one.")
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
            .accessibilityLabel("Previous")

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
            .accessibilityLabel(model.player.isPlaying ? "Pause" : "Play")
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
            .accessibilityLabel("Next")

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
        .accessibilityLabel("Playback queue")
        .accessibilityValue("\(model.player.queue.count) songs")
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
                Button("Retry") {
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
            Text("No song playing yet")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
            Text("Choose a song from recommendations, playlists, or artists to get started.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.4))
            Button("Back") { dismiss() }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 22)
                .frame(height: 38)
                .background(.white.opacity(0.12))
                .clipShape(Capsule())
                .padding(.top, 8)
        }
    }

    private var sourceLabel: LocalizedStringKey {
        if model.connection.isDemo { return "Local Demo Audio" }
        if case .connected = model.connection { return "From Synology NAS · Original Bitstream" }
        return "Offline playback"
    }

    private var lyricsSourceLabel: LocalizedStringKey? {
        switch model.lyricsSource {
        case .audioStation:
            return model.connection.isDemo ? "Lyrics from the local demo" : "Lyrics from Audio Station"
        case .lrclib:
            return "Lyrics from LRCLIB"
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
                Text("Loading lyrics…")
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
                Text(verbatim: " ")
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

/// The top-bar trigger for the compact player options panel. It is kept
/// separate from the panel so re-evaluating the player never rebuilds (or
/// flickers) a presented menu.
private struct PlayerMoreMenuButton: View, Equatable {
    let isPresented: Bool
    let action: () -> Void

    static func == (lhs: PlayerMoreMenuButton, rhs: PlayerMoreMenuButton) -> Bool {
        lhs.isPresented == rhs.isPresented
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white.opacity(isPresented ? 1 : 0.9))
                .frame(width: 44, height: 44)
                .background(.white.opacity(isPresented ? 0.18 : 0.10))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("More Playback Options")
        .accessibilityIdentifier("playerMoreButton")
    }
}

/// A compact, self-drawn menu. The system menu rendered its rows at the full
/// body text size, which looked oversized next to the small player controls.
private struct PlayerMoreMenuPanel: View {
    let song: Song
    @Binding var showLyrics: Bool
    let onDismiss: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("player.squareArtwork") private var squareArtwork = false
    @AppStorage("player.levelEffectEnabled") private var levelEffectEnabled = true
    @AppStorage("player.levelEffectStyle") private var levelEffectStyleRaw = PlayerLevelEffectStyle.fluid.rawValue
    @State private var expanded: ExpandableSection?

    private enum ExpandableSection {
        case style
        case timer
    }

    private var currentStyle: PlayerLevelEffectStyle {
        PlayerLevelEffectStyle(rawValue: levelEffectStyleRaw) ?? .fluid
    }

    private var sleepTimerDetail: String? {
        guard let end = model.sleepTimerEnd else { return nil }
        let remaining = end.timeIntervalSinceNow
        guard remaining > 0 else { return nil }
        return String(localized: "\(max(1, Int(ceil(remaining / 60)))) min")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            menuRow(
                title: squareArtwork ? "Switch to vinyl record" : "Switch to square cover",
                icon: squareArtwork ? "opticaldisc" : "photo"
            ) {
                squareArtwork.toggle()
                showLyrics = false
                onDismiss()
            }

            separator

            toggleRow

            expandableRow(
                title: "Level Style",
                icon: "slider.horizontal.3",
                detail: currentStyle.title,
                isExpanded: expanded == .style
            ) {
                toggleSection(.style)
            }
            if expanded == .style { stylePicker }

            expandableRow(
                title: "Sleep Timer",
                icon: "moon.zzz",
                detail: sleepTimerDetail,
                isExpanded: expanded == .timer
            ) {
                toggleSection(.timer)
            }
            if expanded == .timer { timerPicker }

            separator

            menuRow(title: "Stop playback", icon: "stop.fill", destructive: true) {
                model.player.stopAndClear()
                onDismiss()
                dismiss()
            }
        }
        .padding(6)
        .frame(width: 214)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 0.6)
        }
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        .accessibilityIdentifier("playerMoreMenu")
    }

    private var separator: some View {
        Rectangle()
            .fill(.white.opacity(0.08))
            .frame(height: 0.5)
            .padding(.vertical, 4)
            .padding(.horizontal, 4)
    }

    private func menuRow(
        title: LocalizedStringKey,
        icon: String,
        destructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(destructive ? Color(hex: 0xFF6B72) : AppTheme.accent)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(destructive ? Color(hex: 0xFF6B72) : Color.white.opacity(0.92))
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 9)
            .frame(height: 34)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var toggleRow: some View {
        HStack(spacing: 9) {
            Image(systemName: "waveform")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 16)
            Text("Level Effects")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
            Spacer(minLength: 4)
            Toggle("Level Effects", isOn: $levelEffectEnabled)
                .labelsHidden()
                .tint(AppTheme.accent)
                .scaleEffect(0.72, anchor: .trailing)
                .frame(width: 44, height: 22)
                .accessibilityLabel("Level Effects")
        }
        .padding(.horizontal, 9)
        .frame(height: 34)
    }

    private func expandableRow(
        title: LocalizedStringKey,
        icon: String,
        detail: String?,
        isExpanded: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                Spacer(minLength: 4)
                if let detail {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white.opacity(0.35))
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            .padding(.horizontal, 9)
            .frame(height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var stylePicker: some View {
        HStack(spacing: 6) {
            ForEach(PlayerLevelEffectStyle.allCases) { style in
                let isSelected = style == currentStyle
                Button {
                    levelEffectStyleRaw = style.rawValue
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: style.symbol)
                            .font(.system(size: 9, weight: .semibold))
                        Text(style.title)
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.6))
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                    .background {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isSelected ? AppTheme.accent.opacity(0.35) : Color.white.opacity(0.06))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(isSelected ? AppTheme.accent.opacity(0.85) : .clear, lineWidth: 0.8)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(style.title)
                .accessibilityValue(isSelected ? Text("Current style") : Text(verbatim: ""))
            }
        }
        .padding(.horizontal, 9)
        .padding(.bottom, 4)
    }

    private var timerPicker: some View {
        HStack(spacing: 5) {
            sleepButton(title: "Close") {
                model.cancelSleepTimer()
                onDismiss()
            }
            sleepButton(title: "15 min") {
                model.startSleepTimer(minutes: 15)
                onDismiss()
            }
            sleepButton(title: "30 min") {
                model.startSleepTimer(minutes: 30)
                onDismiss()
            }
            sleepButton(title: "60 min") {
                model.startSleepTimer(minutes: 60)
                onDismiss()
            }
        }
        .padding(.horizontal, 9)
        .padding(.bottom, 4)
    }

    private func sleepButton(title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
                .frame(maxWidth: .infinity)
                .frame(height: 27)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func toggleSection(_ section: ExpandableSection) {
        withAnimation(.easeOut(duration: 0.16)) {
            expanded = expanded == section ? nil : section
        }
    }
}

// MARK: - Level effects

enum PlayerLevelEffectStyle: String, CaseIterable, Identifiable {
    /// The raw value stays "wave" so previously saved preferences map onto
    /// the fluid sound-wave style.
    case fluid = "wave"
    case bars
    case orbit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fluid: return String(localized: "Fluid")
        case .bars: return String(localized: "Bars")
        case .orbit: return String(localized: "Surround")
        }
    }

    /// Symbol shown in the style picker for the unselected options.
    var symbol: String {
        switch self {
        case .fluid: return "water.waves"
        case .bars: return "chart.bar.fill"
        case .orbit: return "record.circle"
        }
    }
}

/// Real-time audio level visualizer powered by `AudioLevelMonitor`.
///
/// The monitor publishes FFT band levels and a down-sampled waveform from the
/// decoded PCM of the current player item. They are read inside the
/// `TimelineView`/`Canvas` draw pass, so level updates never invalidate the
/// surrounding `PlayerView`. Colors follow the song's background palette.
private struct PlayerLevelEffect: View {
    let style: PlayerLevelEffectStyle
    let isPlaying: Bool
    let artworkDiameter: CGFloat
    let seed: UInt64
    let levels: AudioLevelMonitor
    var isSquareArtwork = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private var isRefreshing: Bool {
        isPlaying && scenePhase == .active
    }

    var body: some View {
        let palette = ArtworkPalette.palette(for: seed)
        TimelineView(.animation(
            minimumInterval: reduceMotion ? 0.5 : 1.0 / 24.0,
            paused: !isRefreshing
        )) { timeline in
            Canvas { context, size in
                let frame = isPlaying ? levels.snapshot() : .empty
                let time = (isRefreshing && !reduceMotion)
                    ? timeline.date.timeIntervalSinceReferenceDate : 0
                switch style {
                case .fluid:
                    drawFluid(&context, size: size, frame: frame, palette: palette, time: time)
                case .bars:
                    drawBars(&context, size: size, frame: frame, palette: palette)
                case .orbit:
                    drawOrbit(&context, size: size, frame: frame, palette: palette)
                }
            }
        }
        .id(isPlaying)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Colors

    private func adjustedColor(
        _ color: UIColor,
        saturationDelta: CGFloat = 0,
        brightnessDelta: CGFloat = 0
    ) -> Color {
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        guard color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else {
            return Color(uiColor: color)
        }
        return Color(uiColor: UIColor(
            hue: hue,
            saturation: min(1, max(0, saturation + saturationDelta)),
            brightness: min(1, max(0, brightness + brightnessDelta)),
            alpha: 1
        ))
    }

    private func interpolatedBand(_ bands: [Float], at position: CGFloat) -> Double {
        guard !bands.isEmpty else { return 0 }
        let clamped = min(max(position, 0), 1)
        let scaled = Double(clamped) * Double(bands.count - 1)
        let lower = Int(scaled)
        let upper = min(bands.count - 1, lower + 1)
        let fraction = Float(scaled - Double(lower))
        return Double(bands[lower] * (1 - fraction) + bands[upper] * fraction)
    }

    private func fractionalNoise(_ seed: UInt64, _ index: Int) -> Double {
        let value = sin(Double((seed & 0xFFFF) + UInt64(index) * 7919) * 12.9898) * 43758.5453
        return value - floor(value)
    }

    // MARK: Fluid sound waves

    /// Layered translucent ribbons that undulate like a liquid sound wave.
    /// Their vertical spread follows the live FFT band levels and overall
    /// RMS, while the slow horizontal flow comes from the playback clock.
    private func drawFluid(
        _ context: inout GraphicsContext,
        size: CGSize,
        frame: AudioLevelFrame,
        palette: ArtworkPalette,
        time: Double
    ) {
        guard size.width > 1, size.height > 1 else { return }
        let bands = frame.bands
        let energy = min(1, max(0, Double(frame.level)))
        let energyScale = 0.65 + 0.35 * energy

        let ribbons = [
            adjustedColor(palette.start, saturationDelta: 0.18, brightnessDelta: 0.10),
            adjustedColor(palette.mid, saturationDelta: 0.20, brightnessDelta: 0.16),
            adjustedColor(palette.end, saturationDelta: 0.22, brightnessDelta: 0.30),
            adjustedColor(palette.start, saturationDelta: -0.05, brightnessDelta: 0.22),
            adjustedColor(palette.mid, saturationDelta: 0.15, brightnessDelta: 0.25)
        ]

        let seedPhase = Double(seed % 997) / 997 * 2 * .pi
        let centerY = size.height * 0.5
        let sampleCount = 72
        let previousBlendMode = context.blendMode
        context.blendMode = .screen

        // Suspended specks, like the reference artwork.
        for index in 0..<16 {
            let h1 = fractionalNoise(seed, index * 3)
            let h2 = fractionalNoise(seed, index * 3 + 1)
            let h3 = fractionalNoise(seed, index * 3 + 2)
            let x = CGFloat((h1 + time * 0.006 * (0.35 + h3)).truncatingRemainder(dividingBy: 1)) * size.width
            let y = CGFloat(0.12 + h2 * 0.76) * size.height
            let radius = CGFloat(0.7 + h3 * 1.2)
            let twinkle = 0.5 + 0.5 * sin(time * (0.4 + h3) + Double(index))
            context.fill(
                Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                with: .color(ribbons[index % ribbons.count].opacity((0.16 + 0.32 * twinkle) * (0.5 + 0.5 * energy)))
            )
        }

        let availableAmplitude = Double(size.height) * 0.5 - 10

        for index in 0..<5 {
            let i = Double(index)
            let amplitude = availableAmplitude
                * (0.62 + 0.14 * Double((index * 2) % 3))
                * energyScale
            let cycles = 1.0 + i * 0.18
            let speed = 0.75 + i * 0.23
            let phase = seedPhase + i * 1.31
            let yShift = (i - 2) * Double(size.height) * 0.09

            var points: [CGPoint] = []
            points.reserveCapacity(sampleCount + 1)
            for sample in 0...sampleCount {
                let t = Double(sample) / Double(sampleCount)
                let local = 0.65 + 0.65 * interpolatedBand(bands, at: CGFloat(t))
                let mainWave = sin(t * cycles * 2 * .pi + time * speed + phase)
                let secondaryWave = sin(t * cycles * 1.62 * 2 * .pi - time * speed * 0.64 + phase * 1.7)
                let y = centerY
                    + CGFloat(yShift)
                    + CGFloat((mainWave * 0.74 + secondaryWave * 0.26) * amplitude * local)
                points.append(CGPoint(x: CGFloat(t) * size.width, y: y))
            }

            // Catmull-Rom spline through the sampled wave for a smooth,
            // liquid ribbon edge instead of a polyline.
            var path = Path()
            path.move(to: points[0])
            for sample in 0..<(points.count - 1) {
                let p0 = points[max(0, sample - 1)]
                let p1 = points[sample]
                let p2 = points[sample + 1]
                let p3 = points[min(points.count - 1, sample + 2)]
                let control1 = CGPoint(
                    x: p1.x + (p2.x - p0.x) / 6,
                    y: p1.y + (p2.y - p0.y) / 6
                )
                let control2 = CGPoint(
                    x: p2.x - (p3.x - p1.x) / 6,
                    y: p2.y - (p3.y - p1.y) / 6
                )
                path.addCurve(to: p2, control1: control1, control2: control2)
            }

            let startColor = ribbons[index % ribbons.count]
            let endColor = ribbons[(index + 1) % ribbons.count]

            func shading(_ alpha: Double) -> GraphicsContext.Shading {
                .linearGradient(
                    Gradient(stops: [
                        .init(color: startColor.opacity(0), location: 0),
                        .init(color: startColor.opacity(alpha), location: 0.16),
                        .init(color: endColor.opacity(alpha), location: 0.5),
                        .init(color: startColor.opacity(alpha * 0.9), location: 0.84),
                        .init(color: startColor.opacity(0), location: 1)
                    ]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: size.width, y: 0)
                )
            }

            let thickness = CGFloat(Double(size.height) * (0.15 + 0.03 * Double(index % 3)))
            context.stroke(
                path,
                with: shading(0.20),
                style: StrokeStyle(lineWidth: thickness * 2.6, lineCap: .round, lineJoin: .round)
            )
            context.stroke(
                path,
                with: shading(0.36),
                style: StrokeStyle(lineWidth: thickness, lineCap: .round, lineJoin: .round)
            )
            context.stroke(
                path,
                with: shading(0.62),
                style: StrokeStyle(lineWidth: max(1.2, thickness * 0.3), lineCap: .round, lineJoin: .round)
            )
        }

        context.blendMode = previousBlendMode
    }

    // MARK: Bars

    /// Vertical bars for each log-spaced FFT band.
    private func drawBars(
        _ context: inout GraphicsContext,
        size: CGSize,
        frame: AudioLevelFrame,
        palette: ArtworkPalette
    ) {
        guard size.width > 1, size.height > 1 else { return }
        let bands = frame.bands
        guard !bands.isEmpty else { return }

        let bright = Color(uiColor: palette.start)
        let deep = Color(uiColor: palette.mid)
        let count = bands.count
        let inset: CGFloat = 4
        let step = (size.width - inset * 2) / CGFloat(count)
        let barWidth = max(2, step * 0.56)
        let maxHeight = size.height - 4
        var bars = Path()

        for index in 0..<count {
            let height = max(2, CGFloat(bands[index]) * maxHeight)
            let rect = CGRect(
                x: inset + CGFloat(index) * step + (step - barWidth) / 2,
                y: size.height - 2 - height,
                width: barWidth,
                height: height
            )
            bars.addRoundedRect(in: rect, cornerSize: CGSize(width: barWidth / 2, height: barWidth / 2))
        }
        context.fill(
            bars,
            with: .linearGradient(
                Gradient(colors: [bright, deep, bright.opacity(0.35)]),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: 0, y: size.height)
            )
        )
    }

    // MARK: Orbit

    private func drawOrbit(
        _ context: inout GraphicsContext,
        size: CGSize,
        frame: AudioLevelFrame,
        palette: ArtworkPalette
    ) {
        guard size.width > 1, size.height > 1, !frame.bands.isEmpty else { return }
        if isSquareArtwork {
            drawSquareOrbit(&context, size: size, frame: frame, palette: palette)
        } else {
            drawRingOrbit(&context, size: size, frame: frame, palette: palette)
        }
    }

    /// The original understated ring: simple radial spectrum bars in the
    /// song's palette color.
    private func drawRingOrbit(
        _ context: inout GraphicsContext,
        size: CGSize,
        frame: AudioLevelFrame,
        palette: ArtworkPalette
    ) {
        let bands = frame.bands
        let bright = Color(uiColor: palette.start)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let innerRadius = max(1, artworkDiameter / 2 + 5)
        let count = 76

        let guide = CGRect(
            x: center.x - innerRadius,
            y: center.y - innerRadius,
            width: innerRadius * 2,
            height: innerRadius * 2
        )
        context.stroke(Path(ellipseIn: guide), with: .color(bright.opacity(0.14)), lineWidth: 0.7)

        for index in 0..<count {
            let angle = Double(index) / Double(count) * 2 * .pi
            let position = (1 - cos(angle)) * 0.5
            let bandIndex = min(bands.count - 1, Int(position * Double(bands.count - 1)))
            let level = Double(bands[bandIndex])
            let length = 2.5 + CGFloat(level) * 18
            let start = CGPoint(
                x: center.x + CGFloat(cos(angle)) * innerRadius,
                y: center.y + CGFloat(sin(angle)) * innerRadius
            )
            let end = CGPoint(
                x: center.x + CGFloat(cos(angle)) * (innerRadius + length),
                y: center.y + CGFloat(sin(angle)) * (innerRadius + length)
            )
            var bar = Path()
            bar.move(to: start)
            bar.addLine(to: end)
            context.stroke(
                bar,
                with: .color(bright.opacity(0.22 + level * 0.7)),
                style: StrokeStyle(lineWidth: 2, lineCap: .round)
            )
        }
    }

    /// The same simple radial-bar idea for square covers: bars follow the
    /// rounded square's edges instead of a circle so they never cross it.
    private func drawSquareOrbit(
        _ context: inout GraphicsContext,
        size: CGSize,
        frame: AudioLevelFrame,
        palette: ArtworkPalette
    ) {
        let bands = frame.bands
        let bright = Color(uiColor: palette.start)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let half = max(1, artworkDiameter / 2)
        let inset: CGFloat = 6
        let frameRect = CGRect(
            x: center.x - half - inset,
            y: center.y - half - inset,
            width: (half + inset) * 2,
            height: (half + inset) * 2
        )
        let cornerRadius = 16 + inset
        context.stroke(
            Path(roundedRect: frameRect, cornerRadius: cornerRadius, style: .continuous),
            with: .color(bright.opacity(0.14)),
            lineWidth: 0.7
        )

        let perSide = 11
        let horizontalStart = frameRect.minX + 22
        let horizontalEnd = frameRect.maxX - 22
        let verticalStart = frameRect.minY + 22
        let verticalEnd = frameRect.maxY - 22

        for index in 0..<perSide {
            let t = (CGFloat(index) + 0.5) / CGFloat(perSide)
            let level = interpolatedBand(bands, at: t)
            let length = 2 + CGFloat(level) * 15
            let color = bright.opacity(0.22 + level * 0.7)

            let x = horizontalStart + t * (horizontalEnd - horizontalStart)
            strokeOrbitBar(&context, from: CGPoint(x: x, y: frameRect.minY - 2),
                           to: CGPoint(x: x, y: frameRect.minY - 2 - length), color: color)

            let mirroredX = horizontalEnd - t * (horizontalEnd - horizontalStart)
            strokeOrbitBar(&context, from: CGPoint(x: mirroredX, y: frameRect.maxY + 2),
                           to: CGPoint(x: mirroredX, y: frameRect.maxY + 2 + length), color: color)

            let y = verticalStart + t * (verticalEnd - verticalStart)
            strokeOrbitBar(&context, from: CGPoint(x: frameRect.minX - 2, y: y),
                           to: CGPoint(x: frameRect.minX - 2 - length, y: y), color: color)
            strokeOrbitBar(&context, from: CGPoint(x: frameRect.maxX + 2, y: y),
                           to: CGPoint(x: frameRect.maxX + 2 + length, y: y), color: color)
        }
    }

    private func strokeOrbitBar(
        _ context: inout GraphicsContext,
        from start: CGPoint,
        to end: CGPoint,
        color: Color
    ) {
        var bar = Path()
        bar.move(to: start)
        bar.addLine(to: end)
        context.stroke(bar, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round))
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
                    Text("Loading lyrics…")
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
                    Text("No Lyrics")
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

    private var emptyStateDetail: LocalizedStringKey {
        if onlineLookupEnabled {
            return "No lyrics matched in Audio Station or LRCLIB"
        }
        return "No lyrics matched in Audio Station; online completion is off"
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
