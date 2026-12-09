import SwiftUI
import SynoMusicCore

struct MiniPlayer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let song = model.player.currentSong {
            let progress = model.player.duration > 0
                ? min(max(model.player.currentTime / model.player.duration, 0), 1)
                : 0

            HStack(spacing: 8) {
                Button {
                    model.showPlayer = true
                } label: {
                    HStack(spacing: 10) {
                        SongLeadingArtwork(song: song, cornerRadius: 11)
                            .frame(width: 44, height: 44)
                            .overlay(alignment: .bottomTrailing) {
                                MiniPlayerSpectrum(isPlaying: model.player.isPlaying && !model.player.isBuffering)
                                    .foregroundStyle(.white)
                                    .padding(5)
                                    .background(AppTheme.accent)
                                    .clipShape(Circle())
                                    .offset(x: 4, y: 3)
                            }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AppTheme.primaryText(scheme))
                                .lineLimit(1)
                            HStack(spacing: 4) {
                                if model.player.isBuffering {
                                    ProgressView()
                                        .controlSize(.mini)
                                }
                                Text(subtitle(for: song))
                                    .font(.system(size: 10))
                                    .foregroundStyle(AppTheme.secondaryText(scheme))
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("openPlayerButton")
                .accessibilityLabel("打开播放器：\(song.title)")

                Button {
                    model.player.togglePlayPause()
                } label: {
                    Image(systemName: model.player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText(scheme))
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("miniPlayerPlay")

                Button {
                    model.showPlayer = true
                    Task {
                        try? await Task.sleep(nanoseconds: 350_000_000)
                        model.showQueue = true
                    }
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText(scheme))
                        .frame(width: 38, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("miniPlayerQueue")
            }
            .padding(.leading, 8)
            .padding(.trailing, 8)
            .padding(.vertical, 7)
            .floatingGlass(
                in: RoundedRectangle(cornerRadius: 20, style: .continuous),
                scheme: scheme
            )
            .overlay(alignment: .bottomLeading) {
                GeometryReader { geometry in
                    Capsule()
                        .fill(AppTheme.accent)
                        .frame(width: max(0, geometry.size.width * progress), height: 2)
                        .offset(y: -0.5)
                }
                .frame(height: 2)
                .padding(.horizontal, 14)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                model.showPlayer = true
            }
            .contextMenu {
                Button {
                    Task { await model.toggleFavorite(song) }
                } label: {
                    Label(model.isFavorite(song) ? "取消喜欢" : "添加到我喜欢", systemImage: "heart")
                }
                Button(role: .destructive) {
                    model.player.stopAndClear()
                } label: {
                    Label("停止播放", systemImage: "stop.fill")
                }
            }
        }
    }

    private func subtitle(for song: Song) -> String {
        if case .failed(let message) = model.player.status {
            return message
        }
        return song.unknownSafeArtist
    }
}

private struct MiniPlayerSpectrum: View {
    let isPlaying: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private var isAnimating: Bool {
        isPlaying && !reduceMotion && scenePhase == .active
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isAnimating)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 1) {
                ForEach(0..<4) { index in
                    Capsule()
                        .frame(width: 1.5, height: barHeight(index: index, time: time))
                }
            }
            .frame(width: 9, height: 9)
        }
        .accessibilityHidden(true)
    }

    private func barHeight(index: Int, time: TimeInterval) -> CGFloat {
        guard isAnimating else { return [3, 7, 5, 3][index] }
        let wave = (sin(time * (5 + Double(index) * 0.7) + Double(index) * 1.8) + 1) / 2
        return 2 + 7 * wave
    }
}

struct CustomTabBar: View {
    @Binding var selection: AppModel.Tab
    @Environment(\.colorScheme) private var scheme
    @Namespace private var selectionNamespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(AppModel.Tab.allCases, id: \.self) { tab in
                Button {
                    if selection == tab {
                        Haptics.tap()
                        selection = tab
                    } else {
                        Haptics.tap()
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                            selection = tab
                        }
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: selection == tab ? tab.selectedIcon : tab.icon)
                            .font(.system(size: 21, weight: selection == tab ? .semibold : .medium))
                            .frame(height: 24)
                        Text(tab.title)
                            .font(.system(size: 11, weight: selection == tab ? .semibold : .medium))
                    }
                    .foregroundStyle(selection == tab ? AppTheme.accent : AppTheme.secondaryText(scheme))
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background {
                        if selection == tab {
                            Capsule()
                                .fill(
                                    AppTheme.accent.opacity(scheme == .dark ? 0.20 : 0.10)
                                )
                                .overlay {
                                    Capsule()
                                        .strokeBorder(
                                            scheme == .dark
                                                ? Color.white.opacity(0.08)
                                                : Color.white.opacity(0.55),
                                            lineWidth: 0.7
                                        )
                                }
                                .matchedGeometryEffect(id: "selectedTab", in: selectionNamespace)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityIdentifier("tab-\(tab.rawValue)")
                .accessibilityAddTraits(selection == tab ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(5)
        .floatingGlass(in: Capsule(), scheme: scheme)
    }
}

struct BottomChrome: View {
    @Binding var selection: AppModel.Tab
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 8) {
            if model.player.currentSong != nil {
                MiniPlayer()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            CustomTabBar(selection: $selection)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, -4)
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: model.player.currentSong?.id)
    }
}

private struct FloatingGlassModifier<Shape: InsettableShape>: ViewModifier {
    let shape: Shape
    let scheme: ColorScheme

    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: shape)
            .background(
                (scheme == .dark ? Color.black.opacity(0.18) : Color.white.opacity(0.50)),
                in: shape
            )
            .overlay {
                shape.strokeBorder(
                    scheme == .dark
                        ? Color.white.opacity(0.14)
                        : Color.white.opacity(0.82),
                    lineWidth: 0.8
                )
            }
            .shadow(
                color: Color.black.opacity(scheme == .dark ? 0.28 : 0.12),
                radius: 18,
                y: 8
            )
    }
}

private extension View {
    func floatingGlass<Shape: InsettableShape>(
        in shape: Shape,
        scheme: ColorScheme
    ) -> some View {
        modifier(FloatingGlassModifier(shape: shape, scheme: scheme))
    }
}

struct ToastOverlay: View {
    let toast: ToastMessage
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: toast.icon)
                .foregroundStyle(AppTheme.accent)
            Text(toast.text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppTheme.primaryText(scheme))
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.15), radius: 16, y: 6)
        .padding(.top, 8)
    }
}
