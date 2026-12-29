import SwiftUI
import SynoMusicCore

extension EnvironmentValues {
    @Entry var searchHighlight = ""
}

func highlightedSearchText(_ title: String, query: String) -> Text {
    guard !query.isEmpty else { return Text(title) }
    var text = AttributedString(title)
    if let match = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) {
        text[match].foregroundColor = AppTheme.accent
    }
    return Text(text)
}

private enum SearchCategory: String, CaseIterable {
    case all
    case songs
    case artists
    case albums
    case playlists

    var title: String {
        switch self {
        case .all: return String(localized: "All")
        case .songs: return String(localized: "Songs")
        case .artists: return String(localized: "Artists")
        case .albums: return String(localized: "Albums")
        case .playlists: return String(localized: "Playlists")
        }
    }

    func includes(_ category: Self) -> Bool {
        self == .all || self == category
    }
}

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""
    @State private var results = SearchResults()
    @State private var isSearching = false
    @State private var category = SearchCategory.all
    @State private var songLimit = 40
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                searchBar

                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    recentSearches
                } else if isSearching {
                    ProgressView("Searching…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if results.isEmpty {
                    EmptyStateView(
                        icon: "magnifyingglass",
                        title: "No results for “\(query)”",
                        message: "Try a song, artist, or album name."
                    )
                    Spacer()
                } else {
                    Picker("Search categories", selection: $category) {
                        ForEach(SearchCategory.allCases, id: \.self) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 18)
                    resultsList
                        .environment(\.searchHighlight, query.trimmingCharacters(in: .whitespacesAndNewlines))
                        .id(category)
                }
            }
            .padding(.top, 8)
            .background(AppTheme.background(scheme).ignoresSafeArea())
            .navigationTitle(Text(verbatim: ""))
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: query) {
                songLimit = 40
                if query.isEmpty { category = .all }
            }
            .navigationDestination(for: Route.self) { route in
                RouteView(route: route)
            }
            .task {
                try? await Task.sleep(nanoseconds: 350_000_000)
                focused = true
            }
            .task(id: SearchTaskID(
                query: query,
                libraryRevision: model.libraryRevision,
                playlistCount: model.playlists.count
            )) {
                let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else {
                    results = SearchResults()
                    isSearching = false
                    return
                }
                isSearching = true
                do {
                    try await Task.sleep(for: .milliseconds(200))
                    let newResults = try await model.searchResults(for: trimmed)
                    try Task.checkCancellation()
                    results = newResults
                    isSearching = false
                } catch is CancellationError {
                    // A newer query owns the visible loading state.
                } catch {
                    results = SearchResults()
                    isSearching = false
                }
            }
        }
        .presentationDragIndicator(.visible)
        .dismissKeyboardOnTapOutside()
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
                TextField("Search music, artists, playlists", text: $query)
                    .focused($focused)
                    .accessibilityIdentifier("searchField")
                    .font(.system(size: 15))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit {
                        model.addSearchTerm(query)
                        focused = false
                    }
                if !query.isEmpty {
                    Button {
                        let keepFocus = focused
                        query = ""
                        if keepFocus { focused = true }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(AppTheme.tertiaryText(scheme))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 13)
            .frame(height: 40)
            .background(AppTheme.elevated(scheme))
            .clipShape(Capsule())

            Button("Cancel") { close() }
                .font(.system(size: 14))
                .foregroundStyle(AppTheme.secondaryText(scheme))
        }
        .padding(.horizontal, 18)
    }

    private var recentSearches: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !model.searchHistory.isEmpty {
                    HStack {
                        Text("Recent Searches")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AppTheme.primaryText(scheme))
                        Spacer()
                        Button {
                            model.clearSearchHistory()
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 12))
                                .foregroundStyle(AppTheme.tertiaryText(scheme))
                        }
                    }

                    FlowLayout(spacing: 8) {
                        ForEach(model.searchHistory, id: \.self) { term in
                            Button {
                                query = term
                                model.addSearchTerm(term)
                            } label: {
                                Text(term)
                                    .font(.system(size: 13))
                                    .foregroundStyle(AppTheme.primaryText(scheme))
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 8)
                                    .background(AppTheme.elevated(scheme))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Explore your library")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText(scheme))
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button {
                            query = suggestion
                            model.addSearchTerm(suggestion)
                        } label: {
                            HStack {
                                Image(systemName: "music.note")
                                    .font(.system(size: 12))
                                    .foregroundStyle(AppTheme.accent)
                                    .frame(width: 28, height: 28)
                                    .background(AppTheme.accent.opacity(0.10))
                                    .clipShape(Circle())
                                Text(suggestion)
                                    .font(.system(size: 14))
                                    .foregroundStyle(AppTheme.primaryText(scheme))
                                Spacer()
                                Image(systemName: "arrow.up.left")
                                    .font(.system(size: 11))
                                    .foregroundStyle(AppTheme.tertiaryText(scheme))
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Spacer(minLength: 20)
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
        }
    }

    private var resultsList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                if category.includes(.songs), !results.songs.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        resultHeader("Songs", count: results.songs.count)
                        if category == .songs {
                            HStack(spacing: 10) {
                                PlayAllButton { model.playAll(results.songs, origin: .init(.search)) }
                                ShuffleButton { model.playAll(results.songs, shuffled: true, origin: .init(.search)) }
                            }
                        }
                        SongList(
                            songs: Array(results.songs.prefix(visibleSongCount)),
                            context: results.songs,
                            origin: .init(.search),
                            showsIndex: false,
                            showAlbum: true,
                            showDuration: false
                        )
                        if results.songs.count > visibleSongCount {
                            Button {
                                if category == .all {
                                    category = .songs
                                } else {
                                    songLimit += 40
                                }
                            } label: {
                                HStack {
                                    Text(category == .all ? "View All \(results.songs.count) Songs" : "Load More Songs")
                                    Spacer()
                                    Image(systemName: category == .all ? "chevron.right" : "chevron.down")
                                }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(AppTheme.accent)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if category.includes(.artists), !results.artists.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        resultHeader("Artists", count: results.artists.count)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 16) {
                                ForEach(results.artists) { artist in
                                    NavigationLink(value: Route.artist(artist)) {
                                        ArtistCircleCard(artist: artist, size: 62)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                if category.includes(.albums), !results.albums.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        resultHeader("Albums", count: results.albums.count)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 14) {
                                ForEach(results.albums) { album in
                                    NavigationLink(value: Route.album(album)) {
                                        AlbumCard(album: album, width: 122)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                if category.includes(.playlists), !results.playlists.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        resultHeader("Playlists", count: results.playlists.count)
                        ForEach(results.playlists) { playlist in
                            NavigationLink(value: Route.playlist(playlist)) {
                                HStack(spacing: 12) {
                                    PlaylistCoverArt(playlist: playlist, size: 50, cornerRadius: 10)
                                    VStack(alignment: .leading, spacing: 3) {
                                        highlightedSearchText(playlist.displayName, query: query.trimmingCharacters(in: .whitespacesAndNewlines))
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(AppTheme.primaryText(scheme))
                                        Text("\(playlist.songCount) songs · Playlist")
                                            .font(.system(size: 11))
                                            .foregroundStyle(AppTheme.secondaryText(scheme))
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(AppTheme.tertiaryText(scheme))
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if categoryIsEmpty {
                    EmptyStateView(
                        icon: "magnifyingglass",
                        title: "No matching \(category.title)",
                        message: "Try another category or keyword."
                    )
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var visibleSongCount: Int {
        category == .all ? 5 : songLimit
    }

    private var categoryIsEmpty: Bool {
        switch category {
        case .all: results.isEmpty
        case .songs: results.songs.isEmpty
        case .artists: results.artists.isEmpty
        case .albums: results.albums.isEmpty
        case .playlists: results.playlists.isEmpty
        }
    }

    private func resultHeader(_ title: LocalizedStringKey, count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(AppTheme.primaryText(scheme))
            Text(verbatim: "\(count)")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(AppTheme.tertiaryText(scheme))
        }
    }

    private var suggestions: [String] {
        var items: [String] = []
        if let artist = model.popularArtists.first { items.append(artist.displayName) }
        if let album = model.albums.first { items.append(album.displayName) }
        if let song = model.songs.first { items.append(song.unknownSafeTitle) }
        if let genre = model.songs.compactMap({ $0.genre.isEmpty ? nil : $0.genre }).first {
            items.append(genre)
        }
        return Array(Set(items)).sorted()
    }

    private func close() {
        model.addSearchTerm(query)
        focused = false
        dismiss()
    }
}

private struct SearchTaskID: Hashable {
    let query: String
    let libraryRevision: Int
    let playlistCount: Int
}

/// A simple wrapping layout for recent-search chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth.isFinite ? maxWidth : x, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
