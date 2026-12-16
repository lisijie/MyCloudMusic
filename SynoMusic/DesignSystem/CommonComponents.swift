import SwiftUI
import SynoMusicCore
import UIKit

struct SectionHeader: View {
    let title: String
    var subtitle: String?
    var actionTitle: String?
    /// Glyph shown after the action title; the default is a chevron.
    var actionIcon: String?
    var action: (() -> Void)?
    var actionAccessibilityIdentifier: String?

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.tertiaryText(scheme))
                }
            }
            Spacer()
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 4) {
                        Text(actionTitle)
                        Image(systemName: actionIcon ?? "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(actionAccessibilityIdentifier ?? actionTitle)
            }
        }
    }
}

struct SearchEntryButton: View {
    var placeholder: String = "搜索音乐、歌手、歌单"
    var action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                Text(placeholder)
                    .font(.system(size: 14))
                Spacer()
            }
            .foregroundStyle(AppTheme.tertiaryText(scheme))
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background(AppTheme.elevated(scheme))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct InlineSearchField: View {
    @Binding var text: String
    var placeholder: String = "搜索"
    var onSubmit: (() -> Void)?

    @Environment(\.colorScheme) private var scheme
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(AppTheme.tertiaryText(scheme))
            TextField(placeholder, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 15))
                .focused($focused)
                .submitLabel(.search)
                .onSubmit { onSubmit?() }
            if !text.isEmpty {
                Button {
                    let keepFocus = focused
                    text = ""
                    if keepFocus { focused = true }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(AppTheme.tertiaryText(scheme))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .background(AppTheme.elevated(scheme))
        .clipShape(Capsule())
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    var message: String?
    var actionTitle: String?
    var action: (() -> Void)?

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(AppTheme.accent.opacity(0.85))
                .padding(.bottom, 2)
            Text(title)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText(scheme))
            if let message {
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .padding(.horizontal, 30)
            }
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 24)
                        .frame(height: 40)
                        .background(AppTheme.accent)
                        .clipShape(Capsule())
                }
                .buttonStyle(PressableButtonStyle())
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
    }
}

struct SyncBanner: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if model.isSyncing {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(AppTheme.accent)
                    .scaleEffect(0.8)
                Text(model.syncProgress.isEmpty ? "正在同步音乐库…" : model.syncProgress)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(AppTheme.elevated(scheme))
            .clipShape(Capsule())
        } else if let error = model.syncError {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
                    .lineLimit(2)
                Spacer(minLength: 0)
                Button("重试") {
                    Task { await model.refresh() }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color.orange.opacity(0.10))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

struct TagChip: View {
    let text: String
    var color: Color = AppTheme.accent

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .overlay(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .strokeBorder(color.opacity(0.55), lineWidth: 0.5)
            )
    }
}

struct CountLabel: View {
    let count: Int
    var suffix: String = "首"
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "music.note")
                .font(.system(size: 9, weight: .bold))
            Text("\(count)\(suffix)")
                .font(.system(size: 10, weight: .medium))
        }
        .foregroundStyle(AppTheme.secondaryText(scheme))
    }
}

struct PlayAllButton: View {
    var title: String = "播放全部"
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "play.fill")
                    .font(.system(size: 12, weight: .bold))
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(height: 38)
            .background(AppTheme.accent)
            .clipShape(Capsule())
        }
        .buttonStyle(PressableButtonStyle())
    }
}

struct ShuffleButton: View {
    var action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Image(systemName: "shuffle")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 38, height: 38)
                .background(AppTheme.elevated(scheme))
                .clipShape(Circle())
        }
        .buttonStyle(PressableButtonStyle())
    }
}

struct EqualizerBars: View {
    var color: Color = AppTheme.accent
    @State private var animate = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(color)
                    .frame(width: 2.5, height: animate ? heights[index] : 4)
                    .animation(
                        .easeInOut(duration: 0.45)
                            .repeatForever(autoreverses: true)
                            .delay(Double(index) * 0.12),
                        value: animate
                    )
            }
        }
        .frame(width: 12, height: 14)
        .onAppear { animate = true }
    }

    private var heights: [CGFloat] {
        [8, 14, 10]
    }
}

struct PageTitle: View {
    let title: String
    var subtitle: String?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(AppTheme.primaryText(scheme))
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
            }
        }
    }
}

struct PlaybackSpectrum: View {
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

// MARK: - Keyboard dismissal

/// Resigns the keyboard when the user taps anywhere outside a text input.
///
/// SwiftUI text fields don't lose focus on an outside tap by default. A plain
/// `.onTapGesture` on a container would also fire when tapping the field
/// itself, so this installs a non-blocking tap recognizer on the hosting window
/// and skips touches that land on a text input.
struct KeyboardDismissObserver: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> HostView {
        let view = HostView()
        view.isUserInteractionEnabled = false
        context.coordinator.hostView = view
        view.onWindowChange = { [weak view, weak coordinator = context.coordinator] in
            guard let view, let coordinator else { return }
            coordinator.install(on: view.window)
        }
        return view
    }

    func updateUIView(_ uiView: HostView, context: Context) {
        context.coordinator.hostView = uiView
        context.coordinator.install(on: uiView.window)
    }

    static func dismantleUIView(_ uiView: HostView, coordinator: Coordinator) {
        coordinator.removeRecognizer()
    }

    final class HostView: UIView {
        var onWindowChange: (() -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onWindowChange?()
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var hostView: UIView?
        private weak var installedWindow: UIWindow?
        private var recognizer: UITapGestureRecognizer?

        func install(on window: UIWindow?) {
            guard let window else { return }
            if installedWindow === window, recognizer?.view === window { return }
            removeRecognizer()
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            tap.cancelsTouchesInView = false
            tap.delegate = self
            window.addGestureRecognizer(tap)
            installedWindow = window
            recognizer = tap
        }

        func removeRecognizer() {
            if let recognizer {
                recognizer.view?.removeGestureRecognizer(recognizer)
            }
            recognizer = nil
            installedWindow = nil
        }

        @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let window = gesture.view else { return }
            let location = gesture.location(in: window)
            if let hit = window.hitTest(location, with: nil), Self.isTextInput(hit) {
                return
            }
            window.endEditing(true)
        }

        private static func isTextInput(_ view: UIView) -> Bool {
            var candidate: UIView? = view
            while let current = candidate {
                if current is UITextField || current is UITextView || current is UISearchBar {
                    return true
                }
                candidate = current.superview
            }
            return false
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

extension View {
    /// Dismisses the keyboard when tapping anywhere outside an input field.
    func dismissKeyboardOnTapOutside() -> some View {
        background(KeyboardDismissObserver())
    }
}
