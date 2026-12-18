import SwiftUI
import SynoMusicCore

struct FavoritesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""

    private var filtered: [Song] {
        guard !query.isEmpty else { return model.favorites }
        return model.favorites.filter { $0.matches(query) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                PageTitle(title: "Favorites", subtitle: "\(model.favorites.count) songs · Saved only on this device")
                    .padding(.top, 8)

                if model.favorites.isEmpty {
                    EmptyStateView(
                        icon: "heart",
                        title: "No favorite songs yet",
                        message: "Add favorites from a song menu or the player to collect the songs you love here.",
                        actionTitle: "Discover Music",
                        action: { withAnimation(.easeOut(duration: 0.2)) { model.selectedTab = .home } }
                    )
                    .padding(.top, 20)
                } else {
                    heroCard
                    if model.favorites.count > 8 {
                        InlineSearchField(text: $query, placeholder: "Search in Favorites")
                    }
                    songList
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private var heroCard: some View {
        ZStack(alignment: .leading) {
            LinearGradient(
                colors: [Color(hex: 0xF05561), Color(hex: 0xB41636), Color(hex: 0x760B22)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
                .frame(width: 190, height: 190)
                .offset(x: 240, y: -38)
            Image(systemName: "heart.fill")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.22))
                .offset(x: 268, y: 32)

            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("My Collection")
                        .font(.system(size: 10, weight: .heavy))
                        .tracking(2)
                        .foregroundStyle(.white.opacity(0.55))
                    Text("My favorite music")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                    Text("\(model.favorites.count) songs · \(TimeFormatting.totalDuration(model.favorites.totalDuration))")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.65))
                    HStack(spacing: 10) {
                        Button {
                            model.playAll(model.favorites)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "play.fill").font(.system(size: 9, weight: .bold))
                                Text("Play all").font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(Color(hex: 0xA81432))
                            .padding(.horizontal, 13)
                            .frame(height: 30)
                            .background(.white)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(PressableButtonStyle())

                        Button {
                            model.playAll(model.favorites, shuffled: true)
                        } label: {
                            Image(systemName: "shuffle")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(.white.opacity(0.16))
                                .clipShape(Circle())
                        }
                        .buttonStyle(PressableButtonStyle())
                    }
                    .padding(.top, 4)
                }
                Spacer()
            }
            .padding(20)
        }
        .frame(height: 166)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: Color(hex: 0x9A102B).opacity(0.25), radius: 18, y: 8)
    }

    private var songList: some View {
        SongList(songs: filtered, showAlbum: true)
            .padding(.vertical, 2)
    }
}
