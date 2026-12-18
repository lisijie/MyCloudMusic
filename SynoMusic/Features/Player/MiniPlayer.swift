import SwiftUI
import SynoMusicCore

struct MiniPlayer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var showQueue = false

    var body: some View {
        if let song = model.player.currentSong {
            HStack(spacing: 8) {
                Button {
                    model.showPlayer = true
                } label: {
                    HStack(spacing: 10) {
                        VinylRecordView(
                            song: song,
                            diameter: 44,
                            isPlaying: model.player.isPlaying && !model.player.isBuffering
                                && !reduceMotion && scenePhase == .active,
                            showsAmbientEffects: false
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.unknownSafeTitle)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AppTheme.primaryText(scheme))
                                .lineLimit(1)
                            HStack(spacing: 4) {
                                if model.player.showsBufferingIndicator {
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
                .accessibilityLabel("Open player: \(song.unknownSafeTitle)")

                Button {
                    Haptics.tap()
                    if case .failed = model.player.status {
                        model.player.retryCurrent()
                    } else {
                        model.player.togglePlayPause()
                    }
                } label: {
                    Image(systemName: miniPlayerControlIcon)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText(scheme))
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("miniPlayerPlay")
                .accessibilityLabel(miniPlayerControlLabel)

                Button {
                    Haptics.tap()
                    showQueue = true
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
                MiniPlayerProgressBar()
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
                    Label(model.isFavorite(song) ? "Remove from Favorites" : "Add to Favorites", systemImage: "heart")
                }
                Button(role: .destructive) {
                    model.player.stopAndClear()
                } label: {
                    Label("Stop playback", systemImage: "stop.fill")
                }
            }
            .sheet(isPresented: $showQueue) {
                QueueView()
                    .environment(model)
            }
        }
    }

    private func subtitle(for song: Song) -> String {
        if case .failed(let message) = model.player.status {
            return message
        }
        return song.unknownSafeArtist
    }

    private var miniPlayerControlIcon: String {
        if case .failed = model.player.status { return "arrow.clockwise" }
        return model.player.isPlaying ? "pause.fill" : "play.fill"
    }

    private var miniPlayerControlLabel: LocalizedStringKey {
        if case .failed = model.player.status { return "Retry playback" }
        return model.player.isPlaying ? "Pause" : "Play"
    }
}

/// Reads the playback clock in its own tiny view so the 4 Hz progress updates
/// do not rebuild the whole mini player (material, controls, context menu)
/// while the page underneath is scrolling.
private struct MiniPlayerProgressBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        GeometryReader { geometry in
            let progress = model.player.duration > 0
                ? min(max(model.player.currentTime / model.player.duration, 0), 1)
                : 0
            Capsule()
                .fill(AppTheme.accent)
                .frame(width: max(0, geometry.size.width * progress), height: 2)
                .offset(y: -0.5)
        }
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

    var body: some View {
        CustomTabBar(selection: $selection)
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, -4)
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
