import SwiftUI
import SynoMusicCore

/// A slowly rotating vinyl record using the same artwork as song-list rows.
/// Rotation is driven by TimelineView and freezes when playback is paused.
struct VinylRecordView: View {
    static let discRatio: CGFloat = 0.922
    let song: Song
    let diameter: CGFloat
    let isPlaying: Bool
    var showsAmbientEffects: Bool = true

    @State private var baseAngle: Double = 0
    @State private var spinStartedAt: Date = Date()

    private let degreesPerSecond: Double = 18 // one revolution every 20 seconds

    var body: some View {
        ZStack {
            if showsAmbientEffects {
                vinylSurface
            }

            // The 44pt mini-player copy rotates at half the frame rate of the
            // full-screen record: it looks the same at that size and leaves
            // more frame budget for scrolling the page underneath.
            TimelineView(.animation(minimumInterval: showsAmbientEffects ? 1.0 / 30.0 : 1.0 / 15.0, paused: !isPlaying)) { context in
                let elapsed = isPlaying ? max(0, context.date.timeIntervalSince(spinStartedAt)) : 0
                let angle = (baseAngle + elapsed * degreesPerSecond).truncatingRemainder(dividingBy: 360)
                if showsAmbientEffects {
                    let size = diameter * 0.63
                    SongLeadingArtwork(song: song, cornerRadius: size / 2)
                        .frame(width: size, height: size)
                        .clipShape(Circle())
                        .rotationEffect(.degrees(angle))
                } else {
                    miniRecord.rotationEffect(.degrees(angle))
                }
            }
            .frame(width: diameter, height: diameter)
            .shadow(
                color: showsAmbientEffects ? .clear : .black.opacity(0.2),
                radius: 2, y: 1
            )

            // Static sheen, so the light source does not rotate with the record.
            if !showsAmbientEffects {
                miniSheen
            }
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

    private var vinylSurface: some View {
        let disc = diameter * Self.discRatio
        let dark = Color(white: 0.018)
        let mid = Color(white: 0.075)
        let light = Color(white: 0.19)
        return ZStack {
            Circle()
                .fill(AngularGradient(
                    colors: [dark, mid, light, mid, dark, mid, light, mid, dark],
                    center: .center
                ))

            // Soft concentric grooves stay stationary under the fixed light.
            ForEach(0..<10, id: \.self) { index in
                Circle()
                    .inset(by: disc * (0.013 + CGFloat(index) * 0.014))
                    .stroke(.white.opacity(0.018), lineWidth: disc * 0.006)
            }
            .blur(radius: disc * 0.0025)

            Circle()
                .fill(.black.opacity(0.55))
                .frame(width: diameter * 0.657, height: diameter * 0.657)
        }
        .frame(width: disc, height: disc)
        .overlay(Circle().strokeBorder(.black, lineWidth: disc * 0.003))
        .shadow(color: .black.opacity(0.48), radius: disc * 0.014, y: 1)
    }

    private var miniSheen: some View {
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

    private var miniRecord: some View {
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
