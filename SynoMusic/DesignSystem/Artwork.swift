import SwiftUI
import SynoMusicCore
import UIKit

/// The one in-app representation of the app icon used by onboarding, About,
/// lock-screen fallback artwork, and the system Now Playing presentation.
enum AppBrandIcon {
    static let image: UIImage = {
        if let icon = UIImage(named: "AppIcon"),
           max(icon.size.width, icon.size.height) >= 512 {
            return icon
        }
        return renderFallback(size: CGSize(width: 1024, height: 1024))
    }()

    private static func renderFallback(size: CGSize) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            let bounds = CGRect(origin: .zero, size: size)
            let colors = [
                UIColor(red: 0.91, green: 0.35, blue: 0.40, alpha: 1).cgColor,
                UIColor(red: 0.53, green: 0.07, blue: 0.15, alpha: 1).cgColor
            ] as CFArray
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0, 1]
            )!
            context.cgContext.drawLinearGradient(
                gradient,
                start: .zero,
                end: CGPoint(x: size.width, y: size.height),
                options: []
            )

            let center = CGPoint(x: size.width * 0.55, y: size.height * 0.52)
            context.cgContext.setStrokeColor(UIColor.white.withAlphaComponent(0.10).cgColor)
            for factor in [0.18, 0.29, 0.40, 0.51] {
                let radius = size.width * factor
                context.cgContext.setLineWidth(max(1.5, size.width * 0.003))
                context.cgContext.strokeEllipse(
                    in: CGRect(
                        x: center.x - radius,
                        y: center.y - radius,
                        width: radius * 2,
                        height: radius * 2
                    )
                )
            }

            let bars: [(CGFloat, CGFloat)] = [
                (0.286, 0.155),
                (0.374, 0.220),
                (0.462, 0.440),
                (0.550, 0.320),
                (0.638, 0.160)
            ]
            let barWidth = size.width * 0.058
            let centerY = size.height * 0.505
            context.cgContext.setFillColor(
                UIColor(red: 1, green: 0.96, blue: 0.91, alpha: 1).cgColor
            )
            for (xFactor, heightFactor) in bars {
                let height = size.height * heightFactor
                let rect = CGRect(
                    x: size.width * xFactor - barWidth / 2,
                    y: centerY - height / 2,
                    width: barWidth,
                    height: height
                )
                UIBezierPath(roundedRect: rect, cornerRadius: barWidth / 2).fill()
            }

            context.cgContext.setStrokeColor(UIColor.black.withAlphaComponent(0.08).cgColor)
            context.cgContext.setLineWidth(3)
            context.cgContext.stroke(bounds.insetBy(dx: 1.5, dy: 1.5))
        }
    }
}

struct AppBrandIconView: View {
    var cornerRadius: CGFloat = 22

    var body: some View {
        Image(uiImage: AppBrandIcon.image)
            .resizable()
            .interpolation(.high)
            .scaledToFill()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct ArtworkPalette {
    let start: UIColor
    let mid: UIColor
    let end: UIColor

    static func palette(for seed: UInt64) -> ArtworkPalette {
        let hue = Double(seed % 360) / 360
        let secondHue = (hue + 0.10 + Double((seed >> 3) % 16) / 160).truncatingRemainder(dividingBy: 1)
        let thirdHue = (hue + 0.63 + Double((seed >> 9) % 12) / 120).truncatingRemainder(dividingBy: 1)
        let saturation = 0.48 + Double((seed >> 5) % 22) / 100
        let brightness = 0.62 + Double((seed >> 7) % 16) / 100

        return ArtworkPalette(
            start: UIColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1),
            mid: UIColor(hue: secondHue, saturation: min(0.9, saturation + 0.18), brightness: brightness * 0.68, alpha: 1),
            end: UIColor(hue: thirdHue, saturation: min(0.9, saturation + 0.05), brightness: brightness * 0.45, alpha: 1)
        )
    }
}

struct ArtworkTile: View {
    let seed: UInt64
    let title: String
    var image: UIImage?
    var cornerRadius: CGFloat = 12
    var showsTitle: Bool = true

    private var palette: ArtworkPalette { .palette(for: seed) }

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            ZStack {
                LinearGradient(
                    colors: [Color(uiColor: palette.start), Color(uiColor: palette.mid), Color(uiColor: palette.end)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: side * 1.05, height: side * 1.05)
                    .blur(radius: side * 0.14)
                    .offset(x: -side * 0.34, y: -side * 0.38)

                Circle()
                    .stroke(Color.white.opacity(0.12), lineWidth: max(1, side * 0.01))
                    .frame(width: side * 0.62, height: side * 0.62)
                    .offset(x: side * 0.28, y: side * 0.25)

                Image(systemName: "waveform")
                    .font(.system(size: side * 0.16, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.20))
                    .offset(x: side * 0.26, y: -side * 0.26)

                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                } else if showsTitle {
                    Text(monogram)
                        .font(.system(size: side * 0.30, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.86))
                        .shadow(color: .black.opacity(0.18), radius: side * 0.03, y: side * 0.01)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(side * 0.08)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
        )
        .accessibilityHidden(true)
    }

    private var monogram: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "♪" }
        return String(first).uppercased()
    }
}

struct SongArtwork: View {
    let song: Song
    var cornerRadius: CGFloat = 12
    var showsTitle: Bool = true

    @Environment(AppModel.self) private var model
    @State private var image: UIImage?
    @State private var loadedSongID: String?

    var body: some View {
        ArtworkTile(
            seed: song.visualSeed,
            title: song.unknownSafeTitle,
            image: image,
            cornerRadius: cornerRadius,
            showsTitle: showsTitle
        )
        .task(id: "\(song.id)#\(model.artworkRevision)") {
            if loadedSongID != song.id {
                image = nil
                loadedSongID = song.id
            }
            let candidate = await model.artworkImage(for: song)
            guard !Task.isCancelled else { return }
            image = candidate
        }
    }
}

/// Shared leading artwork for song lists and the vinyl centre label.
/// Resolution order: embedded song image, album cover, artist photo, artist name.
struct SongLeadingArtwork: View {
    let song: Song
    var cornerRadius: CGFloat = 12

    @Environment(AppModel.self) private var model
    @State private var image: UIImage?
    @State private var loadedSongID: String?

    var body: some View {
        ArtworkTile(
            seed: StableHash.seed(song.unknownSafeArtist),
            title: song.unknownSafeArtist,
            image: image,
            cornerRadius: cornerRadius,
            showsTitle: false
        )
        .overlay {
            if image == nil {
                GeometryReader { geometry in
                    let side = min(geometry.size.width, geometry.size.height)
                    Text(song.unknownSafeArtist)
                        .font(.system(size: min(max(9, side * 0.18), 22), weight: .bold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.55)
                        .foregroundStyle(.white.opacity(0.94))
                        .shadow(color: .black.opacity(0.30), radius: 2, y: 1)
                        .padding(side * 0.08)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
        }
        .accessibilityHidden(true)
        .task(id: "\(song.id)#\(model.artworkRevision)") {
            if loadedSongID != song.id {
                image = nil
                loadedSongID = song.id
            }
            let candidate = await model.artworkImage(for: song)
            guard !Task.isCancelled else { return }
            image = candidate
        }
    }
}

struct StaticArtwork: View {
    let seed: UInt64
    let title: String
    var cornerRadius: CGFloat = 12

    var body: some View {
        ArtworkTile(seed: seed, title: title, image: nil, cornerRadius: cornerRadius)
    }
}

/// Circular fallback for artists without a cover. The monogram is centered in
/// the circle so it stays readable at every avatar size instead of being
/// clipped at the bottom-leading corner.
struct ArtistMonogramArtwork: View {
    let seed: UInt64
    let title: String

    private var palette: ArtworkPalette { .palette(for: seed) }

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            ZStack {
                LinearGradient(
                    colors: [
                        Color(uiColor: palette.start),
                        Color(uiColor: palette.mid),
                        Color(uiColor: palette.end)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: side * 0.9, height: side * 0.9)
                    .blur(radius: side * 0.18)
                    .offset(x: -side * 0.24, y: -side * 0.28)

                Circle()
                    .stroke(Color.white.opacity(0.14), lineWidth: max(1, side * 0.012))
                    .frame(width: side * 0.62, height: side * 0.62)
                    .offset(x: side * 0.25, y: side * 0.23)

                Text(monogram)
                    .font(.system(size: side * 0.34, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .shadow(color: .black.opacity(0.22), radius: side * 0.03, y: side * 0.012)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private var monogram: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "♪" }
        let words = trimmed.split(whereSeparator: { $0.isWhitespace })
        if words.count > 1,
           let first = words[0].first,
           first.isASCII,
           let second = words[1].first,
           second.isASCII {
            return "\(first)\(second)".uppercased()
        }
        return String(trimmed.prefix(1)).uppercased()
    }
}

/// Lock-screen and Dynamic Island fallback used when the NAS has no artwork.
enum ArtworkRenderer {
    static var appIcon: UIImage { AppBrandIcon.image }
}
