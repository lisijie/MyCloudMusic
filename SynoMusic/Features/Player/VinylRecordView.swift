import SwiftUI
import SynoMusicCore

/// A slowly rotating vinyl record using the same artwork as song-list rows.
/// Rotation is driven by TimelineView and freezes when playback is paused.
struct VinylRecordView: View {
    let song: Song
    let diameter: CGFloat
    let isPlaying: Bool
    var showsAmbientEffects: Bool = true

    @State private var baseAngle: Double = 0
    @State private var spinStartedAt: Date = Date()

    private let degreesPerSecond: Double = 18 // one revolution every 20 seconds

    var body: some View {
        ZStack {
            // Ambient glow in the artwork's palette.
            if showsAmbientEffects {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(uiColor: ArtworkPalette.palette(for: song.visualSeed).start).opacity(0.28),
                                Color(uiColor: ArtworkPalette.palette(for: song.visualSeed).start).opacity(0)
                            ],
                            center: .center,
                            startRadius: diameter * 0.2,
                            endRadius: diameter * 0.65
                        )
                    )
                    .frame(width: diameter * 1.3, height: diameter * 1.3)
            }

            // The 44pt mini-player copy rotates at half the frame rate of the
            // full-screen record: it looks the same at that size and leaves
            // more frame budget for scrolling the page underneath.
            TimelineView(.animation(minimumInterval: showsAmbientEffects ? 1.0 / 30.0 : 1.0 / 15.0, paused: !isPlaying)) { context in
                let elapsed = isPlaying ? max(0, context.date.timeIntervalSince(spinStartedAt)) : 0
                let angle = (baseAngle + elapsed * degreesPerSecond).truncatingRemainder(dividingBy: 360)
                record
                    .rotationEffect(.degrees(angle))
            }
            .frame(width: diameter, height: diameter)
            .shadow(
                color: .black.opacity(showsAmbientEffects ? 0.5 : 0.2),
                radius: showsAmbientEffects ? 32 : 2,
                y: showsAmbientEffects ? 24 : 1
            )

            // Static sheen, so the light source does not rotate with the record.
            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.07),
                            .white.opacity(0.015),
                            .clear,
                            .black.opacity(0.12)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: diameter, height: diameter)
                .blendMode(.screen)
                .allowsHitTesting(false)
        }
        .frame(width: diameter, height: diameter)
        .onChange(of: isPlaying) { _, playing in
            let now = Date()
            if playing {
                spinStartedAt = now
            } else {
                let elapsed = max(0, now.timeIntervalSince(spinStartedAt))
                baseAngle = (baseAngle + elapsed * degreesPerSecond).truncatingRemainder(dividingBy: 360)
                spinStartedAt = now
            }
        }
        .onChange(of: song.id) { _, _ in
            baseAngle = 0
            spinStartedAt = Date()
        }
        .accessibilityHidden(true)
    }

    private var record: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(hex: 0x2B2B30),
                            Color(hex: 0x161618),
                            Color(hex: 0x0A0A0C),
                            Color(hex: 0x050506)
                        ],
                        center: UnitPoint(x: 0.36, y: 0.30),
                        startRadius: 2,
                        endRadius: diameter * 0.54
                    )
                )

            // Fine, low-contrast grooves keep the record tactile without
            // competing with the artwork label.
            ForEach(Array(stride(from: 0.97, through: 0.57, by: -0.032)), id: \.self) { ratio in
                Circle()
                    .strokeBorder(Color.white.opacity(ratio > 0.9 ? 0.055 : 0.028), lineWidth: 0.45)
                    .frame(width: diameter * ratio, height: diameter * ratio)
            }

            // A faint groove highlight catches the light.
            Circle()
                .trim(from: 0.06, to: 0.34)
                .stroke(
                    LinearGradient(
                        colors: [.white.opacity(0.09), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    style: StrokeStyle(lineWidth: 1.2, lineCap: .round)
                )
                .frame(width: diameter * 0.90, height: diameter * 0.90)
                .rotationEffect(.degrees(-32))
                .blur(radius: 0.3)

            Circle()
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
                .frame(width: diameter * 0.66, height: diameter * 0.66)

            centerLabel
        }
        .frame(width: diameter, height: diameter)
        .overlay(
            Circle().strokeBorder(
                LinearGradient(
                    colors: [.white.opacity(0.28), .white.opacity(0.03), .white.opacity(0.14)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1
            )
        )
    }

    private var centerLabel: some View {
        let labelSize = diameter * 0.64
        return ZStack {
            SongLeadingArtwork(
                song: song,
                cornerRadius: labelSize / 2
            )

            Circle()
                .strokeBorder(Color.black.opacity(0.42), lineWidth: diameter * 0.012)
                .padding(-diameter * 0.012)

            Circle()
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.7)
        }
        .frame(width: labelSize, height: labelSize)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.42), radius: 10, y: 3)
    }
}
