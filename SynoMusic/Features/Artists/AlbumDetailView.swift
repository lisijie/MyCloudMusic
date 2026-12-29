import SwiftUI
import SynoMusicCore

struct AlbumDetailView: View {
    let album: Album

    @State private var showingPlaylistCreator = false
    @State private var playlistName = ""
    @State private var isCreatingPlaylist = false

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    private var songs: [Song] { model.albumSongs(album) }
    private var artist: Artist? {
        model.artists.first {
            $0.name.compare(album.displayArtist, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) == .orderedSame
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                actions
                songList
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .background(DetailBackdrop(seed: StableHash.seed(album.name + album.artist)))
        .navigationTitle(Text(verbatim: ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    playlistName = album.displayName
                    showingPlaylistCreator = true
                } label: {
                    Label("Create as playlist", systemImage: "text.badge.plus")
                }
                .foregroundStyle(AppTheme.primaryText(scheme))
                .tint(AppTheme.primaryText(scheme))
                .disabled(songs.isEmpty || isCreatingPlaylist)
                .accessibilityIdentifier("createPlaylistFromAlbum")
            }
        }
        .alert("Create Playlist from Album", isPresented: $showingPlaylistCreator) {
            TextField("Playlist Name", text: $playlistName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let name = playlistName
                let albumSongs = songs
                isCreatingPlaylist = true
                Task {
                    await model.createPlaylist(named: name, songs: albumSongs)
                    isCreatingPlaylist = false
                }
            }
            .disabled(playlistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("Add all \(songs.count) songs in album order.")
        }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 16) {
            Group {
                if let song = model.representativeSong(for: album) {
                    SongArtwork(song: song, cornerRadius: 18)
                } else {
                    StaticArtwork(seed: StableHash.seed(album.name), title: album.name, cornerRadius: 18)
                }
            }
            .frame(width: 140, height: 140)
            .shadow(color: .black.opacity(0.22), radius: 18, y: 8)

            VStack(alignment: .leading, spacing: 7) {
                Text(album.displayName)
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                if let artist {
                    NavigationLink(value: Route.artist(artist)) {
                        HStack(spacing: 4) {
                            Text(artist.name)
                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(album.displayArtist)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                }
                Text(albumInfo)
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
            }
            .padding(.bottom, 4)
        }
        .padding(.top, 8)
    }

    private var actions: some View {
        HStack(spacing: 10) {
            PlayAllButton { model.playAlbum(album) }
            ShuffleButton { model.playAlbum(album, shuffled: true) }
            Spacer()
            if let genre = songs.compactMap(\.genre).first, !genre.isEmpty {
                Text(genre)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(AppTheme.elevated(scheme))
                    .clipShape(Capsule())
            }
        }
    }

    private var songList: some View {
        SongList(songs: songs, origin: .init(.album, id: album.id), showAlbum: false)
    }

    private var albumInfo: String {
        var parts: [String] = [String(localized: "\(songs.count) songs")]
        if let year = album.year { parts.append(String(year)) }
        parts.append(TimeFormatting.totalDuration(songs.totalDuration))
        return parts.joined(separator: " · ")
    }
}
