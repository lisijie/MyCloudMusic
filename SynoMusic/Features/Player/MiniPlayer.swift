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
                        SongArtwork(song: song, cornerRadius: 9)
                            .frame(width: 42, height: 42)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "waveform")
                                    .font(.system(size: 8, weight: .bold))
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
                        .frame(width: 38, height: 38)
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
                        .frame(width: 34, height: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("miniPlayerQueue")
            }
            .padding(.leading, 8)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
            )
            .overlay(alignment: .bottomLeading) {
                GeometryReader { geometry in
                    Capsule()
                        .fill(AppTheme.accent)
                        .frame(width: max(0, geometry.size.width * progress), height: 2)
                        .offset(y: -1)
                }
                .frame(height: 2)
                .padding(.horizontal, 12)
            }
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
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

struct CustomTabBar: View {
    @Binding var selection: AppModel.Tab
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppModel.Tab.allCases, id: \.self) { tab in
                Button {
                    if selection == tab {
                        Haptics.tap()
                    } else {
                        Haptics.tap()
                        withAnimation(.easeOut(duration: 0.18)) {
                            selection = tab
                        }
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: selection == tab ? tab.selectedIcon : tab.icon)
                            .font(.system(size: 19, weight: selection == tab ? .semibold : .regular))
                            .frame(height: 22)
                        Text(tab.title)
                            .font(.system(size: 10, weight: selection == tab ? .semibold : .regular))
                    }
                    .foregroundStyle(selection == tab ? AppTheme.accent : AppTheme.secondaryText(scheme))
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityIdentifier("tab-\(tab.rawValue)")
                .accessibilityAddTraits(selection == tab ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(.top, 7)
        .padding(.bottom, 2)
        .frame(height: 52)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(AppTheme.separator(scheme))
                .frame(height: 0.5)
        }
    }
}

struct BottomChrome: View {
    @Binding var selection: AppModel.Tab
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 6) {
            if model.player.currentSong != nil {
                MiniPlayer()
                    .padding(.horizontal, 10)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            CustomTabBar(selection: $selection)
        }
        .padding(.top, 6)
        .background {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Rectangle().fill(AppTheme.background(scheme).opacity(scheme == .dark ? 0.78 : 0.62))
            }
            .ignoresSafeArea(edges: .bottom)
        }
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
