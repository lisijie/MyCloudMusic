import SwiftUI
import SynoMusicCore

struct SongRow: View {
    let song: Song
    var context: [Song]?
    var index: Int?
    var showCover: Bool = true
    var showAlbum: Bool = false
    var showFavorite: Bool = false
    var showMenu: Bool = true
    var showDuration: Bool = true
    var playlistID: String?

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    private var isCurrent: Bool { model.player.currentSong?.id == song.id }
    private var isFavorite: Bool { model.isFavorite(song) }

    var body: some View {
        HStack(spacing: 12) {
            if let index {
                Text(String(format: "%02d", index))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(isCurrent ? AppTheme.accent : AppTheme.tertiaryText(scheme))
                    .frame(width: 22, alignment: .center)
            }

            if showCover {
                SongArtwork(song: song, cornerRadius: 12)
                    .frame(width: 48, height: 48)
                    .overlay(alignment: .bottomTrailing) {
                        if isCurrent {
                            Image(systemName: model.player.isPlaying ? "waveform" : "pause.fill")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 20, height: 20)
                                .background(AppTheme.accent, in: Circle())
                                .padding(3)
                        }
                    }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(song.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isCurrent ? AppTheme.accent : AppTheme.primaryText(scheme))
                        .lineLimit(1)
                    if let badge = song.qualityBadge {
                        TagChip(text: badge, color: song.isLikelyLossless ? Color(hex: 0xD4A64A) : AppTheme.accent)
                    }
                }
                HStack(spacing: 5) {
                    Text(song.unknownSafeArtist)
                        .lineLimit(1)
                    if showAlbum {
                        Text("·")
                        Text(song.unknownSafeAlbum)
                            .lineLimit(1)
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.secondaryText(scheme))
            }
            .layoutPriority(1)

            Spacer(minLength: 4)

            if showDuration {
                Text(song.durationText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
                    .frame(width: 36, alignment: .trailing)
            }

            if isCurrent && !showCover {
                EqualizerBars(color: model.player.isPlaying ? AppTheme.accent : AppTheme.tertiaryText(scheme))
            }

            if showFavorite {
                Button {
                    Task { await model.toggleFavorite(song) }
                } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isFavorite ? AppTheme.accent : AppTheme.tertiaryText(scheme))
                        .frame(width: 30, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isFavorite ? "取消喜欢" : "喜欢")
            }

            if showMenu {
                Menu {
                    Button {
                        model.playNext(song)
                    } label: {
                        Label("下一首播放", systemImage: "text.line.first.and.arrowtriangle.forward")
                    }
                    Button {
                        model.addToQueue([song])
                    } label: {
                        Label("加入播放队列", systemImage: "text.badge.plus")
                    }
                    if !model.localPlaylists.isEmpty {
                        Menu {
                            ForEach(model.localPlaylists) { playlist in
                                Button {
                                    Task { await model.add(song, to: playlist) }
                                } label: {
                                    if model.playlistSongsCache[playlist.id]?.contains(where: { $0.id == song.id }) == true {
                                        Label(playlist.displayName, systemImage: "checkmark")
                                    } else {
                                        Text(playlist.displayName)
                                    }
                                }
                            }
                        } label: {
                            Label("加入歌单", systemImage: "music.note.list")
                        }
                    }
                    Divider()
                    Button {
                        Task { await model.toggleFavorite(song) }
                    } label: {
                        Label(isFavorite ? "取消喜欢" : "添加到我喜欢", systemImage: isFavorite ? "heart.slash" : "heart")
                    }
                    if let playlistID,
                       let playlist = model.playlist(withID: playlistID),
                       playlist.isLocal {
                        Divider()
                        Button(role: .destructive) {
                            Task { await model.remove(song, from: playlist) }
                        } label: {
                            Label("从歌单移除", systemImage: "minus.circle")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppTheme.tertiaryText(scheme))
                        .frame(width: 30, height: 36)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("更多操作")
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 7)
        .background {
            if isCurrent {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                AppTheme.accent.opacity(0.10),
                                AppTheme.accent.opacity(0.035)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            Haptics.tap()
            model.play(song, context: context)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(song.title)，\(song.unknownSafeArtist)")
        .accessibilityHint("轻点播放，更多操作可用于加入喜欢、歌单或播放队列")
        .accessibilityIdentifier("songRow-\(song.id)")
        .accessibilityAddTraits(.isButton)
    }
}

struct CompactSongRow: View {
    let song: Song
    var context: [Song]?
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 10) {
            SongArtwork(song: song, cornerRadius: 8)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(song.title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(model.player.currentSong?.id == song.id ? AppTheme.accent : AppTheme.primaryText(scheme))
                    .lineLimit(1)
                Text(song.unknownSafeArtist)
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { model.play(song, context: context) }
    }
}
