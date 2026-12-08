import SwiftUI
import SynoMusicCore
import UIKit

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

    var body: some View {
        ArtworkTile(
            seed: song.visualSeed,
            title: song.unknownSafeTitle,
            image: image,
            cornerRadius: cornerRadius,
            showsTitle: showsTitle
        )
        .task(id: song.id) {
            image = nil
            guard let url = await model.coverURL(for: song) else { return }
            image = await CoverImageCache.shared.image(for: url)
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
        .task(id: song.id) {
            image = nil
            let urls = await model.artistArtworkURLs(for: song)
            for url in urls {
                guard !Task.isCancelled else { return }
                if let candidate = await CoverImageCache.shared.image(for: url) {
                    guard !Task.isCancelled else { return }
                    image = candidate
                    return
                }
            }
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

@MainActor
final class CoverImageCache {
    static let shared = CoverImageCache()

    private let cache = NSCache<NSURL, UIImage>()
    private let session: URLSession

    private init() {
        cache.countLimit = 300
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 20
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.urlCache = URLCache(memoryCapacity: 30 * 1024 * 1024, diskCapacity: 150 * 1024 * 1024)
        session = URLSession(configuration: configuration)
    }

    func image(for url: URL) async -> UIImage? {
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let image = UIImage(data: data) else { return nil }
            cache.setObject(image, forKey: url as NSURL)
            return image
        } catch {
            return nil
        }
    }
}

/// Renders a gradient cover for the lock screen when the NAS has no artwork.
enum ArtworkRenderer {
    static func placeholder(seed: UInt64, title: String) -> UIImage {
        let palette = ArtworkPalette.palette(for: seed)
        let size = CGSize(width: 600, height: 600)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            let colors = [palette.start.cgColor, palette.mid.cgColor, palette.end.cgColor] as CFArray
            let space = CGColorSpaceCreateDeviceRGB()
            if let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 0.55, 1]) {
                context.cgContext.drawLinearGradient(
                    gradient,
                    start: .zero,
                    end: CGPoint(x: size.width, y: size.height),
                    options: []
                )
            }
            context.cgContext.setFillColor(UIColor.white.withAlphaComponent(0.16).cgColor)
            context.cgContext.fillEllipse(in: CGRect(x: -140, y: -180, width: 520, height: 520))

            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .left
            let initial = title.trimmingCharacters(in: .whitespacesAndNewlines).first.map(String.init) ?? "♪"
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 210, weight: .bold),
                .foregroundColor: UIColor.white.withAlphaComponent(0.9),
                .paragraphStyle: paragraph
            ]
            let textSize = (initial as NSString).size(withAttributes: attributes)
            (initial as NSString).draw(
                at: CGPoint(x: 56, y: size.height - textSize.height - 40),
                withAttributes: attributes
            )
        }
    }
}
