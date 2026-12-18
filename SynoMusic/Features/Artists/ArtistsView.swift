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

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 16), count: 3)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16, pinnedViews: []) {
                header
                InlineSearchField(text: $query, placeholder: "Search artists")

                if !query.isEmpty {
                    resultCount
                }

                if model.artists.isEmpty {
                    EmptyStateView(
                        icon: "person.wave.2",
                        title: "No artists yet",
                        message: model.connection.isConnected
                            ? "After you sync music, all artists will appear here."
                            : "Connect to your Synology NAS and your artists will appear here.",
                        actionTitle: model.connection.isConnected ? "Resync" : "Connect to NAS",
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
                    artistList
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
            PageTitle(title: "Artists", subtitle: "\(model.artists.count) artists · Grouped automatically from your library")
            Spacer()
            Button {
                Haptics.tap()
                let next: ArtistLayout = model.artistLayout == .grid ? .list : .grid
                withAnimation(.easeInOut(duration: 0.22)) {
                    model.setArtistLayout(next)
                }
            } label: {
                Image(systemName: model.artistLayout == .grid ? "list.bullet" : "square.grid.2x2.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                    .frame(width: 36, height: 36)
                    .background(AppTheme.elevated(scheme))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.artistLayout == .grid ? "Switch to list view" : "Switch to grid view")
            .accessibilityValue(model.artistLayout == .grid ? "Grid" : "List")
            .accessibilityIdentifier("artistLayoutToggle")
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private var artistList: some View {
        if model.artistLayout == .grid {
            LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 24) {
                ForEach(filteredArtists) { artist in
                    artistCard(artist)
                }
            }
            .transition(.opacity)
        } else {
            LazyVStack(spacing: 10) {
                ForEach(filteredArtists) { artist in
                    artistRow(artist)
                }
            }
            .transition(.opacity)
        }
    }

    private var resultCount: some View {
        Text(filteredArtists.isEmpty ? "No related artists found" : "\(filteredArtists.count) artists found")
            .font(.system(size: 11))
            .foregroundStyle(AppTheme.tertiaryText(scheme))
            .padding(.leading, 4)
    }

    private func artistCard(_ artist: Artist) -> some View {
        NavigationLink(value: Route.artist(artist)) {
            VStack(alignment: .center, spacing: 8) {
                GeometryReader { geometry in
                    ArtistAvatar(artist: artist, size: geometry.size.width)
                }
                .aspectRatio(1, contentMode: .fit)

                Text(artist.displayName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                    .lineLimit(1)
                Text("\(artist.songCount) songs")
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
                    .accessibilityLabel("Play songs by \(artist.displayName)")
                    .accessibilityIdentifier("artistPlay-\(artist.id)")
                    .padding(6)
                }
                .allowsHitTesting(true)
        }
    }

    private func artistRow(_ artist: Artist) -> some View {
        NavigationLink(value: Route.artist(artist)) {
            HStack(spacing: 12) {
                ArtistAvatar(artist: artist, size: 48)

                VStack(alignment: .leading, spacing: 4) {
                    Text(artist.displayName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText(scheme))
                        .lineLimit(1)
                    Text("\(artist.songCount) songs")
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                        .lineLimit(1)
                }

                Spacer(minLength: 48)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
            .cardStyle(scheme, radius: 16)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("artistRow-\(artist.id)")
        .overlay(alignment: .trailing) {
            Button {
                model.playArtist(artist)
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 34, height: 34)
                    .background(AppTheme.accent.opacity(0.10))
                    .clipShape(Circle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("Play songs by \(artist.displayName)")
            .accessibilityIdentifier("artistListPlay-\(artist.id)")
            .padding(.trailing, 12)
        }
    }
}
