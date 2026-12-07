import SwiftUI
import SynoMusicCore

struct ArtistsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""

    private var filteredSections: [(key: String, artists: [Artist])] {
        guard !query.isEmpty else { return model.artistSections }
        let needle = query.lowercased()
        let matches = model.artists.filter { $0.name.lowercased().contains(needle) }
        return matches.isEmpty ? [] : [("#", matches.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })]
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16, pinnedViews: []) {
                header
                if model.artists.count > 6 {
                    InlineSearchField(text: $query, placeholder: "搜索歌手")
                }

                if !query.isEmpty {
                    resultCount
                }

                if model.artists.isEmpty {
                    EmptyStateView(
                        icon: "person.wave.2",
                        title: "还没有歌手",
                        message: model.connection.isConnected
                            ? "同步音乐后，这里会按首字母展示所有歌手。"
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
                    ForEach(filteredSections, id: \.key) { section in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(section.key)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(AppTheme.secondaryText(scheme))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 6)
                            ForEach(section.artists) { artist in
                                NavigationLink(value: Route.artist(artist)) {
                                    artistRow(artist)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("artistRow-\(artist.id)")
                                if artist.id != section.artists.last?.id {
                                    Divider().overlay(AppTheme.separator(scheme)).padding(.leading, 66)
                                }
                            }
                        }
                        .padding(.bottom, 6)
                    }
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
            PageTitle(title: "歌手", subtitle: "\(model.artists.count) 位歌手")
            Spacer()
            Button {
                model.showSearch = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                    .frame(width: 36, height: 36)
                    .background(AppTheme.elevated(scheme))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("artistsSearch")
        }
        .padding(.top, 4)
    }

    private var resultCount: some View {
        Text(filteredSections.first?.artists.count ?? 0 == 0 ? "没有找到相关歌手" : "找到 \(filteredSections.first?.artists.count ?? 0) 位歌手")
            .font(.system(size: 11))
            .foregroundStyle(AppTheme.tertiaryText(scheme))
            .padding(.leading, 4)
    }

    private func artistRow(_ artist: Artist) -> some View {
        HStack(spacing: 12) {
            ArtistAvatar(artist: artist, size: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(artist.displayName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                    .lineLimit(1)
                Text("\(artist.songCount) 首歌曲 · \(artist.albumCount) 张专辑")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
                    .lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AppTheme.tertiaryText(scheme))
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}
