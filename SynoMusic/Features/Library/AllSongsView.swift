import SwiftUI
import SynoMusicCore

struct AllSongsView: View {
    enum SortOption: String, CaseIterable, Identifiable {
        case `default` = "默认顺序"
        case title = "按标题"
        case artist = "按歌手"
        case album = "按专辑"
        case duration = "按时长"

        var id: String { rawValue }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""
    @State private var sortOption: SortOption = .default

    private var songs: [Song] {
        var result = model.songs
        if !query.isEmpty {
            result = result.filter { $0.matches(query) }
        }
        switch sortOption {
        case .default:
            break
        case .title:
            result.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .artist:
            result.sort {
                if $0.artist == $1.artist {
                    return $0.album.localizedStandardCompare($1.album) == .orderedAscending
                }
                return $0.artist.localizedStandardCompare($1.artist) == .orderedAscending
            }
        case .album:
            result.sort {
                if $0.albumKey == $1.albumKey { return $0.trackNumber < $1.trackNumber }
                return $0.album.localizedStandardCompare($1.album) == .orderedAscending
            }
        case .duration:
            result.sort { $0.duration < $1.duration }
        }
        return result
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(model.songs.count) 首歌曲")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(AppTheme.primaryText(scheme))
                        Text(TimeFormatting.totalDuration(model.songs.totalDuration))
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.tertiaryText(scheme))
                    }
                    Spacer()
                    Menu {
                        ForEach(SortOption.allCases) { option in
                            Button {
                                sortOption = option
                            } label: {
                                if sortOption == option {
                                    Label(option.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(option.rawValue)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: 11, weight: .semibold))
                            Text(sortOption.rawValue)
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                        .background(AppTheme.elevated(scheme))
                        .clipShape(Capsule())
                    }
                }
                .padding(.top, 6)

                InlineSearchField(text: $query, placeholder: "搜索歌曲、歌手或专辑")

                HStack(spacing: 10) {
                    PlayAllButton { model.playAll(songs) }
                    ShuffleButton { model.playAll(songs, shuffled: true) }
                    Spacer()
                    if !query.isEmpty {
                        Text("\(songs.count) 个结果")
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.tertiaryText(scheme))
                    }
                }

                if songs.isEmpty {
                    EmptyStateView(
                        icon: "magnifyingglass",
                        title: query.isEmpty ? "还没有歌曲" : "没有找到相关歌曲",
                        message: query.isEmpty ? "连接 NAS 并同步后，这里会显示全部歌曲。" : "换个关键词试试。"
                    )
                    .padding(.top, 24)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                            SongRow(
                                song: song,
                                context: songs,
                                index: index + 1,
                                showCover: false,
                                showAlbum: true
                            )
                            if song.id != songs.last?.id {
                                Divider().overlay(AppTheme.separator(scheme))
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .navigationTitle("全部歌曲")
        .navigationBarTitleDisplayMode(.inline)
    }
}
