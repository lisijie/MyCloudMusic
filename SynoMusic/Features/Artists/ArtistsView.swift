import SwiftUI
import SynoMusicCore

struct ArtistsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""

    private var filteredArtists: [Artist] {
        let artists = model.artistSections.flatMap(\.artists)
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return artists }
        return artists.filter { $0.name.localizedStandardContains(needle) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16, pinnedViews: []) {
                header
                InlineSearchField(text: $query, placeholder: "搜索歌手")

                if !query.isEmpty {
                    resultCount
                }

                if model.artists.isEmpty {
                    EmptyStateView(
                        icon: "person.wave.2",
                        title: "还没有歌手",
                        message: model.connection.isConnected
                            ? "同步音乐后，这里会展示所有歌手。"
                            : "连接群晖 NAS 后，你的歌手会出现在这里。",
                        actionTitle: model.connection.isConnected ? "重新同步" : "连接 NAS",
                        action: {
                            if model.connection.isConnected {
                                Task { await model.refresh() }
                            } else {
                                model.showLogin = true
                            }
                        }
                    )
                    .padding(.top, 26)
                } else {
                    LazyVGrid(
                        columns: [GridItem(.flexible()), GridItem(.flexible())],
                        alignment: .leading,
                        spacing: 24
                    ) {
                        ForEach(filteredArtists) { artist in
                            artistCard(artist)
                        }
                    }
                    .padding(.top, 6)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await model.refresh() }
    }

    private var header: some View {
        HStack(alignment: .top) {
            PageTitle(title: "歌手", subtitle: "\(model.artists.count) 位歌手 · 按曲库自动归档")
            Spacer()
            Button {
                model.showSearch = true
            } label: {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                    .frame(width: 36, height: 36)
                    .background(AppTheme.elevated(scheme))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("搜索歌手")
            .accessibilityIdentifier("artistsSearch")
        }
        .padding(.top, 4)
    }

    private var resultCount: some View {
        Text(filteredArtists.isEmpty ? "没有找到相关歌手" : "找到 \(filteredArtists.count) 位歌手")
            .font(.system(size: 11))
            .foregroundStyle(AppTheme.tertiaryText(scheme))
            .padding(.leading, 4)
    }

    private func artistCard(_ artist: Artist) -> some View {
        NavigationLink(value: Route.artist(artist)) {
            VStack(alignment: .leading, spacing: 8) {
                GeometryReader { geometry in
                    ArtistAvatar(artist: artist, size: geometry.size.width)
                }
                .aspectRatio(1, contentMode: .fit)

                Text(artist.displayName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                    .lineLimit(1)
                Text("\(artist.songCount) 首歌曲")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("artistRow-\(artist.id)")
        .overlay(alignment: .top) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay(alignment: .bottomTrailing) {
                    Button {
                        model.playArtist(artist)
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(AppTheme.accent)
                            .clipShape(Circle())
                    }
                    .buttonStyle(PressableButtonStyle())
                    .accessibilityLabel("播放\(artist.displayName)的歌曲")
                    .accessibilityIdentifier("artistPlay-\(artist.id)")
                    .padding(6)
                }
                .allowsHitTesting(true)
        }
        .padding(.trailing, 16)
    }
}
