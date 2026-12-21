import SwiftUI
import SynoMusicCore
import UIKit

/// The one in-app representation of the app icon used by onboarding, About,
/// lock-screen fallback artwork, and the system Now Playing presentation.
enum AppBrandIcon {
    static let image: UIImage = {
        guard let icon = UIImage(named: "AppBrandMark") else {
            preconditionFailure("AppBrandMark image asset is missing")
        }
        return icon
    }()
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

    var body: some View {
        Group {
            if let image {
                Color.clear.overlay {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            } else {
                placeholder
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
        )
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        GeometryReader { geometry in
            let palette = ArtworkPalette.palette(for: seed)
            let side = min(geometry.size.width, geometry.size.height)
            ZStack {
                LinearGradient(
                    colors: [Color(uiColor: palette.start), Color(uiColor: palette.mid), Color(uiColor: palette.end)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                // A radial gradient produces the same soft highlight as the
                // old blurred circle without an offscreen blur pass per cell.
                // Artwork tiles are repeated in every list row, so those blur
                // passes were the main GPU cost while scrolling.
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color.white.opacity(0.14),
                                Color.white.opacity(0.06),
                                Color.white.opacity(0)
                            ],
                            center: .center,
                            startRadius: 0,
                            endRadius: side * 0.525
                        )
                    )
                    .frame(width: side * 1.05, height: side * 1.05)
                    .offset(x: -side * 0.34, y: -side * 0.38)

                Circle()
                    .stroke(Color.white.opacity(0.12), lineWidth: max(1, side * 0.01))
                    .frame(width: side * 0.62, height: side * 0.62)
                    .offset(x: side * 0.28, y: side * 0.25)

                Image(systemName: "waveform")
                    .font(.system(size: side * 0.16, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.20))
                    .offset(x: side * 0.26, y: -side * 0.26)

                if showsTitle {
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
    @Environment(\.displayScale) private var scale
    @State private var pixels = 0

    var body: some View {
        ArtworkTile(
            seed: song.visualSeed,
            title: song.unknownSafeTitle,
            image: image,
            cornerRadius: cornerRadius,
            showsTitle: showsTitle
        )
        .onGeometryChange(for: Int.self) { proxy in
            Int(ceil(max(proxy.size.width, proxy.size.height) * scale / 32)) * 32
        } action: { pixels = $0 }
        .task(id: "\(song.id)#\(model.artworkVersion(for: song))#\(pixels)") {
            guard pixels > 0 else { return }
            if loadedSongID != song.id {
                image = nil
                loadedSongID = song.id
            }
            let candidate = await model.artworkImage(for: song, pixels: pixels)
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
    @Environment(\.displayScale) private var scale
    @State private var pixels = 0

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
        .onGeometryChange(for: Int.self) { proxy in
            Int(ceil(max(proxy.size.width, proxy.size.height) * scale / 32)) * 32
        } action: { pixels = $0 }
        .task(id: "\(song.id)#\(model.artworkVersion(for: song))#\(pixels)") {
            guard pixels > 0 else { return }
            if loadedSongID != song.id {
                image = nil
                loadedSongID = song.id
            }
            let candidate = await model.artworkImage(for: song, pixels: pixels)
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
                    .fill(
                        RadialGradient(
                            colors: [
                                Color.white.opacity(0.16),
                                Color.white.opacity(0.08),
                                Color.white.opacity(0)
                            ],
                            center: .center,
                            startRadius: 0,
                            endRadius: side * 0.45
                        )
                    )
                    .frame(width: side * 0.9, height: side * 0.9)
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
