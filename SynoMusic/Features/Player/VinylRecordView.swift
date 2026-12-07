import SwiftUI
import SynoMusicCore

/// A slowly rotating vinyl record with the album artwork in its centre label.
/// Rotation is driven by TimelineView and freezes when playback is paused.
struct VinylRecordView: View {
    let song: Song
    let artwork: UIImage?
    let diameter: CGFloat
    let isPlaying: Bool

    @State private var baseAngle: Double = 0
    @State private var spinStartedAt: Date = Date()

    private let degreesPerSecond: Double = 18 // one revolution every 20 seconds

    var body: some View {
        ZStack {
            // Ambient glow in the artwork's palette.
            Circle()
                .fill(Color(uiColor: ArtworkPalette.palette(for: song.visualSeed).start).opacity(0.28))
                .frame(width: diameter * 0.92, height: diameter * 0.92)
                .blur(radius: 38)

            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPlaying)) { context in
                let elapsed = isPlaying ? max(0, context.date.timeIntervalSince(spinStartedAt)) : 0
                let angle = (baseAngle + elapsed * degreesPerSecond).truncatingRemainder(dividingBy: 360)
                record
                    .rotationEffect(.degrees(angle))
            }
            .frame(width: diameter, height: diameter)
            .shadow(color: .black.opacity(0.5), radius: 32, y: 24)

            // Static sheen, so the light source does not rotate with the record.
            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            .white.opacity(0.13),
                            .white.opacity(0.02),
                            .clear,
                            .black.opacity(0.16)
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

            // Grooves.
            ForEach(Array(stride(from: 0.96, through: 0.54, by: -0.042)), id: \.self) { ratio in
                Circle()
                    .strokeBorder(Color.white.opacity(ratio > 0.9 ? 0.08 : 0.045), lineWidth: 0.6)
                    .frame(width: diameter * ratio, height: diameter * ratio)
            }

            // A faint groove highlight catches the light.
            Circle()
                .trim(from: 0.06, to: 0.34)
                .stroke(
                    LinearGradient(
                        colors: [.white.opacity(0.16), .clear],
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
                .frame(width: diameter * 0.50, height: diameter * 0.50)

            centerLabel
            spindleHole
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
        let labelSize = diameter * 0.47
        let palette = ArtworkPalette.palette(for: song.visualSeed)
        return ZStack {
            if let artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(
                    colors: [Color(uiColor: palette.start), Color(uiColor: palette.mid), Color(uiColor: palette.end)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Color.white.opacity(0.06)
                    .blendMode(.overlay)
                Text(monogram)
                    .font(.system(size: labelSize * 0.32, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.88))
                    .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
            }

            Circle()
                .strokeBorder(Color.black.opacity(0.35), lineWidth: diameter * 0.012)
                .padding(-diameter * 0.018)

            Circle()
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.7)
        }
        .frame(width: labelSize, height: labelSize)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.white.opacity(0.20), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
    }

    private var spindleHole: some View {
        Circle()
            .fill(Color(hex: 0x070708))
            .frame(width: diameter * 0.026, height: diameter * 0.026)
            .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.6))
    }

    private var monogram: String {
        let trimmed = song.unknownSafeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "♪" }
        return String(first).uppercased()
    }
}
