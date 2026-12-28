import SwiftUI
import SynoMusicCore

struct RetroCDPlayer<Disc: View>: View {
    let side: CGFloat
    let page: Int
    @ViewBuilder let disc: () -> Disc
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let ivory = LinearGradient(
        colors: [Color(hex: 0xFFFFF8), Color(hex: 0xDAD8C9), Color(hex: 0xF2EFE4)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    var body: some View {
        let shell = RoundedRectangle(cornerRadius: side * 0.17, style: .continuous)
        VStack(spacing: 0) {
            ZStack {
                shell.fill(ivory)
                    .overlay(grille.clipShape(shell.inset(by: side * 0.015)))
                    .overlay(shell.strokeBorder(.white.opacity(0.52), lineWidth: 1))
                    .shadow(color: .black.opacity(0.3), radius: 12, y: 8)
                Circle()
                    .fill(LinearGradient(colors: [Color(hex: 0xB2B0A1), Color(hex: 0xF7F5EB)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .leading) {
                        Rectangle().fill(Color(white: 0.16))
                            .frame(width: side * 0.09, height: side * 0.29)
                    }
                    .clipShape(Circle())
                    .frame(width: side * 0.79, height: side * 0.79)
                disc()
                    .frame(width: side * 0.71, height: side * 0.71)
                    .clipShape(Circle())
                    .shadow(color: .black.opacity(0.27), radius: 4, y: 2)
            }
            .frame(width: side, height: side)

            Color.clear.frame(width: side, height: side * 0.23)
                .overlay(alignment: .top) {
                    Color.clear.keyframeAnimator(initialValue: CGFloat.zero, trigger: page) { _, pull in
                        VStack(spacing: -1) {
                            Rectangle().fill(ivory)
                                .frame(width: side * 0.012, height: side * (0.118 + (reduceMotion ? 0 : pull)))
                            Capsule().fill(ivory)
                                .frame(width: side * 0.036, height: side * 0.045)
                        }
                        .shadow(color: .black.opacity(0.28), radius: 2, y: 2)
                        .frame(maxHeight: .infinity, alignment: .top)
                    } keyframes: { _ in
                        CubicKeyframe(0.064, duration: 0.13)
                        CubicKeyframe(0, duration: 0.23)
                    }
                }
        }
    }

    private var grille: some View {
        Canvas { context, size in
            let unit = size.width
            var holes = Path()
            for index in 0..<192 {
                let angle = CGFloat(index) * .pi / 96
                let dx = cos(angle) * unit
                let dy = sin(angle) * unit
                for row in 0..<19 {
                    let radius = 0.407 + CGFloat(row) * 0.014
                    let x = unit / 2 + radius * dx
                    let y = unit / 2 + radius * dy
                    guard x > 0, y > 0, x < unit, y < unit else { break }
                    let r = unit * 0.0037
                    holes.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
                }
            }
            context.fill(holes, with: .color(.black.opacity(0.25)))
        }
    }
}

/// A slowly rotating vinyl record using the same artwork as song-list rows.
/// Rotation is driven by TimelineView and freezes when playback is paused.
struct VinylRecordView: View {
    static let discRatio: CGFloat = 0.922
    let song: Song
    let diameter: CGFloat
    let isPlaying: Bool
    var showsAmbientEffects: Bool = true
    var isCD = false

    @State private var baseAngle: Double = 0
    @State private var spinStartedAt: Date = Date()

    private let degreesPerSecond: Double = 18 // one revolution every 20 seconds

    var body: some View {
        ZStack {
            if showsAmbientEffects && !isCD {
                vinylSurface
            }

            // The 44pt mini-player copy rotates at half the frame rate of the
            // full-screen record: it looks the same at that size and leaves
            // more frame budget for scrolling the page underneath.
            TimelineView(.animation(minimumInterval: showsAmbientEffects ? 1.0 / 30.0 : 1.0 / 15.0, paused: !isPlaying)) { context in
                let elapsed = isPlaying ? max(0, context.date.timeIntervalSince(spinStartedAt)) : 0
                let angle = (baseAngle + elapsed * degreesPerSecond).truncatingRemainder(dividingBy: 360)
                if showsAmbientEffects {
                    let size = diameter * (isCD ? 0.96 : 0.63)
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
            if isCD {
                cdFinish
            } else if !showsAmbientEffects {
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

    private var cdFinish: some View {
        let silver = AngularGradient(
            colors: [.white, Color(hex: 0xABC4BF), .white, Color(hex: 0xBEB8CC),
                     .white, Color(hex: 0xD6C8AB), .white],
            center: .center
        )
        return ZStack {
            Circle().fill(silver.opacity(0.18))
            Circle().strokeBorder(silver, lineWidth: diameter * 0.023)
            Circle().strokeBorder(.white.opacity(0.86), lineWidth: 1)
            Circle().fill(silver)
                .overlay(Circle().strokeBorder(.white, lineWidth: 1))
                .frame(width: diameter * 0.31, height: diameter * 0.31)
                .shadow(color: .black.opacity(0.28), radius: 2)
            Circle().fill(Color(white: 0.97))
                .frame(width: diameter * 0.26, height: diameter * 0.26)
            Circle().fill(silver)
                .overlay(Circle().fill(.black.opacity(0.77)))
                .frame(width: diameter * 0.12, height: diameter * 0.12)
            Circle().fill(silver)
                .frame(width: diameter * 0.032, height: diameter * 0.032)
        }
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
