import SwiftUI
import SynoMusicCore

struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @State private var isStartingDemo = false
    @State private var appeared = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x2A080D), Color(hex: 0x130B12), Color(hex: 0x0B0B0D)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            Circle()
                .fill(AppTheme.accent.opacity(0.35))
                .frame(width: 420, height: 420)
                .blur(radius: 120)
                .offset(x: -120, y: -280)
                .opacity(appeared ? 1 : 0.4)

            Circle()
                .fill(Color(hex: 0x7A4DFF).opacity(0.20))
                .frame(width: 380, height: 380)
                .blur(radius: 130)
                .offset(x: 150, y: 300)

            VStack(spacing: 0) {
                Spacer(minLength: 40)

                VStack(spacing: 12) {
                    AppBrandIconView(cornerRadius: 26)
                        .frame(width: 112, height: 112)
                        .shadow(color: AppTheme.accent.opacity(0.28), radius: 24, y: 12)

                    Text("NanoMusic")
                        .font(.system(size: 27, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
                .scaleEffect(appeared ? 1 : 0.92)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("NanoMusic")

                Text("Your Synology music, in your pocket")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
                    .padding(.top, 8)

                VStack(alignment: .leading, spacing: 16) {
                    feature(icon: "music.note.list", title: "Full Sync with Audio Station", detail: "Playlists, artists, albums, and favorites—all in one place")
                    feature(icon: "waveform.badge.magnifyingglass", title: "Stream original quality directly", detail: "FLAC / ALAC / MP3, from the NAS to your ears")
                    feature(icon: "lock.shield", title: "Your data belongs to you", detail: "Audio does not pass through third-party servers")
                }
                .padding(.top, 34)
                .padding(.horizontal, 36)

                Spacer(minLength: 30)

                VStack(spacing: 12) {
                    Button {
                        Haptics.tap()
                        model.showOnboarding = false
                        Task {
                            try? await Task.sleep(nanoseconds: 320_000_000)
                            model.showLogin = true
                        }
                    } label: {
                        Text("Connect to my Synology")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(AppTheme.accent)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(PressableButtonStyle())

                    Button {
                        Haptics.tap()
                        isStartingDemo = true
                        Task {
                            await model.startDemo()
                            isStartingDemo = false
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if isStartingDemo {
                                ProgressView().tint(.white)
                            }
                            Text("Try the demo first")
                                .font(.system(size: 15, weight: .medium))
                        }
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 1))
                    }
                    .buttonStyle(PressableButtonStyle())
                    .disabled(isStartingDemo)

                    Button("Maybe later") {
                        model.completeOnboarding()
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.38))
                    .padding(.top, 2)
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
            }
            .padding(.top, 20)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.8)) {
                appeared = true
            }
        }
        .interactiveDismissDisabled()
        .preferredColorScheme(.dark)
    }

    private func feature(icon: String, title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 38, height: 38)
                .background(.white.opacity(0.07))
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
    }
}
