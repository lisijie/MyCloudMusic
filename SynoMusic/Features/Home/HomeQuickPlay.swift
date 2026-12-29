import SwiftUI

/// The four quick-play actions on the home screen.
enum HomeQuickPlayKind {
    case daily
    case favorites
    case shuffle
    case recent
}

private struct HomeQuickPalette {
    let kind: HomeQuickPlayKind
    let scheme: ColorScheme

    var isDark: Bool { scheme == .dark }

    /// A restrained accent used for the soft corner wash and the icon tile.
    var tint: Color {
        switch kind {
        case .daily: return Color(hex: 0x4F9BA8)
        case .favorites: return Color(hex: 0xEA4769)
        case .shuffle: return Color(hex: 0x7B6BF0)
        case .recent: return Color(hex: 0x2E9FB1)
        }
    }

    var washOpacity: Double {
        switch kind {
        case .daily: return isDark ? 0.12 : 0.055
        case .favorites: return isDark ? 0.11 : 0.055
        case .shuffle: return isDark ? 0.13 : 0.06
        case .recent: return isDark ? 0.11 : 0.055
        }
    }
}

/// A compact quick-play tile built from the app's existing card and text
/// palette: a muted surface, a colourful icon tile, and two lines of copy.
struct HomeQuickPlayCard<Icon: View>: View {
    let kind: HomeQuickPlayKind
    let title: Text
    let subtitle: Text
    @ViewBuilder var icon: Icon

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = HomeQuickPalette(kind: kind, scheme: scheme)
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        ZStack {
            shape.fill(AppTheme.card(scheme))

            shape.fill(
                LinearGradient(
                    colors: [palette.tint.opacity(palette.washOpacity), palette.tint.opacity(0)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )

            HStack(alignment: .center, spacing: 10) {
                icon
                    .frame(width: 42, height: 42)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    title
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText(scheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    subtitle
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.64)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
            }
            .padding(.leading, 11)
            .padding(.trailing, 10)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 72)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(AppTheme.separator(scheme), lineWidth: 0.8)
        }
        .shadow(color: .black.opacity(scheme == .dark ? 0.18 : 0.045), radius: 8, y: 3)
        .contentShape(shape)
    }
}

// MARK: - Icon tiles

struct HomeDailyIconTile: View {
    var body: some View {
        HomeQuickIconTile(
            colors: [Color(hex: 0x54C6BC), Color(hex: 0x287D97)],
            shadow: Color(hex: 0x287D97)
        ) {
            Image(systemName: "calendar")
                .font(.system(size: 22, weight: .semibold))
        }
    }
}

struct HomeFavoritesIconTile: View {
    var body: some View {
        HomeQuickIconTile(
            colors: [Color(hex: 0xFF7B90), Color(hex: 0xEB3A60)],
            shadow: Color(hex: 0xE8385C)
        ) {
            Image(systemName: "heart.fill")
                .font(.system(size: 21, weight: .bold))
        }
    }
}

struct HomeRoamIconTile: View {
    var body: some View {
        HomeQuickIconTile(
            colors: [Color(hex: 0x9B82FA), Color(hex: 0x5A6CEC)],
            shadow: Color(hex: 0x6B62E8)
        ) {
            Image(systemName: "shuffle")
                .font(.system(size: 20, weight: .semibold))
        }
    }
}

struct HomeRecentIconTile: View {
    var body: some View {
        HomeQuickIconTile(
            colors: [Color(hex: 0x55C6CB), Color(hex: 0x268EA7)],
            shadow: Color(hex: 0x2B98AC)
        ) {
            Image(systemName: "sparkles")
                .font(.system(size: 20, weight: .semibold))
        }
    }
}

/// Small play glyph overlaid on every quick-play icon so each card clearly
/// reads as a play action.
struct HomeQuickPlayBadge: View {
    var body: some View {
        Image(systemName: "play.fill")
            .font(.system(size: 7, weight: .heavy))
            .foregroundStyle(Color(hex: 0x1A1A1D))
            .offset(x: 0.5)
            .frame(width: 17, height: 17)
            .background {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.white, Color(hex: 0xE8E8EC)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: .black.opacity(0.22), radius: 2, y: 1)
            }
            .overlay {
                Circle().strokeBorder(Color.white.opacity(0.75), lineWidth: 0.8)
            }
    }
}

/// Shared 40 pt rounded tile for the quick-play glyphs.
private struct HomeQuickIconTile<Glyph: View>: View {
    let colors: [Color]
    let shadow: Color
    @ViewBuilder var glyph: Glyph

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        ZStack {
            shape.fill(
                LinearGradient(
                    colors: colors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            shape.fill(
                LinearGradient(
                    colors: [Color.white.opacity(0.22), Color.white.opacity(0)],
                    startPoint: .top,
                    endPoint: .center
                )
            )
            glyph
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.16), radius: 1.5, y: 1)
            shape.strokeBorder(
                LinearGradient(
                    colors: [Color.white.opacity(0.5), Color.white.opacity(0.08)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1
            )
        }
        .frame(width: 42, height: 42)
        .overlay(alignment: .bottomTrailing) {
            HomeQuickPlayBadge()
                .offset(x: 3, y: 3)
        }
        .shadow(color: shadow.opacity(0.28), radius: 7, y: 3)
    }
}
