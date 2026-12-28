import SwiftUI
import SynoMusicCore
import AVKit

private enum PlayerArtworkStyle: String {
    case vinyl, square, cd

    static let initial: Self = UserDefaults.standard.bool(forKey: "player.squareArtwork") ? .square : .vinyl
}

struct PlayerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Layout {
        static let contentInset: CGFloat = 28
        static let controlsBottomInset: CGFloat = 20
    }

    @AppStorage("player.artworkStyle") private var artworkStyle = PlayerArtworkStyle.initial
    @State private var showLyrics = false
    @State private var showMoreMenu = false
    @State private var artwork: UIImage?
    @State private var coverTint: Color?
    @State private var artworkSongID: String?
    @State private var trackPage = 0
    @GestureState(resetTransaction: Transaction(animation: .easeOut(duration: 0.32)))
    private var cardDragOffset: CGFloat = 0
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
                let artworkHeight = max(
                    0,
                    min(geometry.size.width - 64, geometry.size.height - 352, 340)
                )
                let artworkDiameter = max(0, artworkHeight - 24)
                ZStack {
                    if let song {
                        VStack(spacing: 0) {
                            topBar(song)
                                .padding(.horizontal, Layout.contentInset)
                                .padding(.top, 12)

                            Spacer(minLength: 10)

                            ZStack {
                                if !showLyrics && artworkStyle == .vinyl {
                                    Circle()
                                        .fill(.white.opacity(0.055))
                                        .overlay(Circle().fill(.black.opacity(0.13)).scaleEffect(VinylRecordView.discRatio))
                                        .overlay(Circle().strokeBorder(.white.opacity(0.09), lineWidth: 1))
                                        .frame(width: artworkDiameter, height: artworkDiameter)
                                        .allowsHitTesting(false)
                                        .accessibilityHidden(true)
                                }

                                if showLyrics {
                                    LyricsPane(
                                        lyrics: model.currentLyrics,
                                        onlineLookupEnabled: model.onlineLyricsEnabled,
                                        isLoading: model.lyricsLoading,
                                        onSeek: { time in
                                            model.player.seek(to: time)
                                            if model.player.status == .paused { model.player.resume() }
                                        },
                                        onDismiss: { showLyrics = false }
                                    )
                                    .transition(.opacity)
                                    .id(song.id)
                                } else {
                                    playerArtwork(diameter: artworkDiameter, width: geometry.size.width)
                                        .contentShape(Rectangle())
                                        .onTapGesture { showLyrics = true }
                                        .accessibilityAddTraits(.isButton)
                                        .accessibilityLabel("Show Lyrics")
                                        .accessibilityIdentifier("vinylLyricsToggle")
                                        .simultaneousGesture(trackSwipeGesture(width: geometry.size.width))
                                        .transition(.opacity)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: artworkHeight)
                            .contentShape(Rectangle())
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
                    coverTint?.opacity(0.78) ?? Color(uiColor: palette.mid).opacity(0.55),
                    coverTint?.opacity(0.32) ?? Color(hex: 0x0D0D10),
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
                    .opacity(coverTint == nil ? 0.36 : 0.23)
            }

            Circle()
                .fill((coverTint ?? Color(uiColor: palette.start)).opacity(0.18))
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

    private func trackSwipeGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($cardDragOffset) { value, offset, _ in
                let horizontal = value.translation.width
                let vertical = value.translation.height
                guard abs(horizontal) > 16, abs(horizontal) > abs(vertical) * 1.25 else { return }
                guard horizontal < 0 ? model.player.hasNext : model.player.hasPrevious else { return }
                offset = max(-width, min(width, horizontal))
            }
            .onEnded { value in
                let horizontal = value.translation.width
                let vertical = value.translation.height
                guard abs(horizontal) >= 52, abs(horizontal) > abs(vertical) * 1.25 else { return }
                switchTrack(forward: horizontal < 0)
            }
    }

    /// Moves to the adjacent track and animates the record out in the swipe
    /// direction while the next record enters from the opposite edge.
    private func switchTrack(forward: Bool) {
        let canSwitch = forward ? model.player.hasNext : model.player.hasPrevious
        guard canSwitch else { return }
        withAnimation(.easeOut(duration: 0.32)) {
            trackPage += forward ? 1 : -1
            if forward {
                model.player.next()
            } else {
                model.player.skipToPrevious()
            }
        }
    }

    @ViewBuilder
    private func playerArtwork(diameter: CGFloat, width: CGFloat) -> some View {
        if artworkStyle == .cd {
            let side = diameter * 0.84
            RetroCDPlayer(side: side, page: trackPage) {
                artworkView(diameter: side * 0.71, width: width)
            }
        } else {
            artworkView(diameter: diameter, width: width)
        }
    }

    private func artworkView(diameter: CGFloat, width: CGFloat) -> some View {
        let center = trackPage
        var previous = model.player.queue
        var next = previous
        let songs = [previous.previous(), model.player.currentSong, next.advance(userInitiated: true)]
        // Stable page IDs keep both records on screen through a change of direction.
        return ZStack {
            ForEach((center - 1)..<(center + 2), id: \.self) { page in
                let position = page - center
                if let song = songs[position + 1] {
                    Group {
                        if artworkStyle == .square {
                            SongLeadingArtwork(song: song, cornerRadius: 16)
                                .frame(width: diameter, height: diameter)
                                .shadow(color: .black.opacity(0.32), radius: 16, y: 10)
                        } else {
                            VinylRecordView(song: song, diameter: diameter,
                                            isPlaying: position == 0 && model.player.isPlaying,
                                            isCD: artworkStyle == .cd)
                        }
                    }
                    .id(song.id)
                    .offset(x: (CGFloat(position) * width + cardDragOffset)
                        * (artworkStyle == .cd ? diameter / max(width, 1) : 1))
                    .transition(.identity)
                    .accessibilityHidden(position != 0)
                }
            }
        }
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
            coverTint = nil
            artwork = nil
            artworkSongID = nil
            return
        }
        if artworkSongID != song.id {
            coverTint = nil
            artwork = nil
            artworkSongID = song.id
        }
        let candidate = await model.artworkImage(for: song)
        guard !Task.isCancelled else { return }
        let tint = candidate.flatMap(Self.dominantTint)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.45)) {
            coverTint = tint
            artwork = candidate
        }
    }

    private static func dominantTint(_ image: UIImage) -> Color? {
        guard let source = image.cgImage else { return nil }
        let side = 32
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        guard bytes.withUnsafeMutableBytes({ buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }) else { return nil }

        // Group similar hues together, keeping grayscale covers neutral.
        var bins = Array(repeating: SIMD4<Double>.zero, count: 25)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let alpha = Double(bytes[i + 3])
            guard alpha >= 128 else { continue }
            let rgb = SIMD3(Double(bytes[i]), Double(bytes[i+1]), Double(bytes[i+2])) / alpha
            var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
            UIColor(red: rgb.x, green: rgb.y, blue: rgb.z, alpha: 1)
                .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
            let index = saturation < 0.12 ? 24 : Int((hue * 24).rounded()) % 24
            let weight = (0.12 + Double(saturation)) * max(0.08, Double(brightness))
            bins[index] += SIMD4(rgb, 1) * weight
        }
        guard let best = bins.max(by: { $0.w < $1.w }), best.w > 0 else { return nil }
        let rgb = best / best.w
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
        UIColor(red: rgb.x, green: rgb.y, blue: rgb.z, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        return Color(hue: hue, saturation: min(0.82, saturation),
                     brightness: min(0.72, max(0.32, brightness)))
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
                        .font(.system(size: 19))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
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
    @AppStorage("player.artworkStyle") private var artworkStyle = PlayerArtworkStyle.initial
    @State private var isTimerExpanded = false

    private var sleepTimerDetail: String? {
        guard let end = model.sleepTimerEnd else { return nil }
        let remaining = end.timeIntervalSinceNow
        guard remaining > 0 else { return nil }
        return String(localized: "\(max(1, Int(ceil(remaining / 60)))) min")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if artworkStyle != .vinyl {
                menuRow(title: "Switch to vinyl record", icon: "opticaldisc") {
                    artworkStyle = .vinyl
                    showLyrics = false
                    onDismiss()
                }
            }

            if artworkStyle != .square {
                menuRow(title: "Switch to square cover", icon: "photo") {
                    artworkStyle = .square
                    showLyrics = false
                    onDismiss()
                }
            }

            if artworkStyle != .cd {
                menuRow(title: "Switch to vintage CD player", icon: "opticaldiscdrive") {
                    artworkStyle = .cd
                    showLyrics = false
                    onDismiss()
                }
            }

            separator

            expandableRow(
                title: "Sleep Timer",
                icon: "moon.zzz",
                detail: sleepTimerDetail,
                isExpanded: isTimerExpanded
            ) {
                withAnimation(.easeOut(duration: 0.16)) { isTimerExpanded.toggle() }
            }
            if isTimerExpanded { timerPicker }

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
}

// MARK: - Lyrics

private struct LyricCenters: PreferenceKey {
    static let defaultValue: [CGFloat] = []

    static func reduce(value: inout [CGFloat], nextValue: () -> [CGFloat]) {
        value.append(contentsOf: nextValue())
    }
}

private struct LyricSnap: ScrollTargetBehavior {
    let centers: [CGFloat]

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let halfHeight = context.containerSize.height / 2
        let projected = target.rect.minY + halfHeight
        guard let nearest = centers.min(by: { abs($0 - projected) < abs($1 - projected) }) else { return }
        target.rect.origin.y = nearest - halfHeight
    }
}

struct LyricsPane: View {
    let lyrics: Lyrics?
    let onlineLookupEnabled: Bool
    let isLoading: Bool
    var onSeek: (TimeInterval) -> Void
    var onDismiss: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var followsCurrentLine = true
    @State private var centeredLine: Int?
    @State private var rowCenters: [CGFloat] = []
    private let highlightHeight: CGFloat = 68
    private let compactLineHeight: CGFloat = 54
    @State private var resumeFollowingTask: Task<Void, Never>?

    private var currentIndex: Int? {
        guard let lyrics, let index = lyrics.index(at: model.player.currentTime) else { return nil }
        return lyrics.lines[index].id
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
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineSpacing(10)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 60)
                        .padding(.horizontal, 28)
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
        .onTapGesture {
            if isLoading || lyrics?.isSynced != true { onDismiss() }
        }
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
        GeometryReader { geometry in
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(lyrics.lines) { line in
                        lyricRow(line)
                            .background {
                                GeometryReader { row in
                                    Color.clear.preference(key: LyricCenters.self, value: [
                                        row.frame(in: .named("lyricsContent")).midY
                                    ])
                                }
                            }
                    }
                }
                .scrollTargetLayout()
                .padding(.vertical, max(0, (geometry.size.height - compactLineHeight) / 2))
                .padding(.horizontal, 12)
                .coordinateSpace(name: "lyricsContent")
                .onPreferenceChange(LyricCenters.self) { rowCenters = $0 }
                .background(Color.clear.contentShape(Rectangle()).onTapGesture { onDismiss() })
            }
            .scrollPosition(id: $centeredLine, anchor: .center)
            .scrollTargetBehavior(LyricSnap(centers: rowCenters))
            .background {
                if !followsCurrentLine {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(.white.opacity(0.09))
                        .frame(height: highlightHeight)
                        .padding(.horizontal, 12)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .trailing) {
                if !followsCurrentLine, let line = lyrics.lines.first(where: { $0.id == centeredLine }) {
                    playLineButton(line)
                        .padding(.trailing, 12)
                }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        if abs(value.translation.height) > abs(value.translation.width) {
                            pauseAutomaticFollowing()
                        }
                    }
                    .onEnded { _ in
                        if !followsCurrentLine { scheduleFollowingResume() }
                    }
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
            .onChange(of: currentIndex) { _, _ in
                if followsCurrentLine { followPlayback() }
            }
            .onAppear {
                centeredLine = currentIndex ?? lyrics.lines.first?.id
            }
        }
    }

    private func lyricRow(_ line: LyricLine) -> some View {
        let isCurrent = line.id == currentIndex
        let selected = followsCurrentLine ? isCurrent : line.id == centeredLine
        return Text(line.text.isEmpty ? "♪" : line.text)
            .font(.system(size: isCurrent ? 25 : 20, weight: .semibold))
            .foregroundStyle(.white.opacity(selected ? 0.96 : 0.43))
            .multilineTextAlignment(.leading)
            .lineSpacing(isCurrent ? 6 : 4)
            .padding(.vertical, isCurrent ? 12 : 8)
            .padding(.leading, 16)
            .padding(.trailing, 54)
            .frame(maxWidth: .infinity, minHeight: isCurrent ? highlightHeight : compactLineHeight, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { onDismiss() }
    }

    private func playLineButton(_ line: LyricLine) -> some View {
        Button {
            resumeFollowingTask?.cancel()
            centeredLine = line.id
            onSeek(line.time)
            followsCurrentLine = true
        } label: {
            VStack(spacing: 3) {
                Image(systemName: "play.fill").font(.system(size: 13))
                Text(TimeFormatting.duration(line.time)).font(.caption2.monospacedDigit())
            }
            .foregroundStyle(.white.opacity(0.82))
            .frame(width: 54, height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("playLyricLine")
    }

    private func followPlayback() {
        followsCurrentLine = true
        guard let currentIndex, centeredLine != currentIndex else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
            centeredLine = currentIndex
        }
    }

    private func pauseAutomaticFollowing() {
        resumeFollowingTask?.cancel()
        followsCurrentLine = false
    }

    private func scheduleFollowingResume() {
        resumeFollowingTask?.cancel()
        resumeFollowingTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            followPlayback()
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
