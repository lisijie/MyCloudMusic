import SwiftUI
import SynoMusicCore

struct QueueView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var showClearConfirmation = false

    private var upcoming: [Song] { model.player.queue.upcoming }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if let song = model.player.currentSong {
                        currentCard(song)
                    } else {
                        EmptyStateView(
                            icon: "music.note.list",
                            title: "播放队列是空的",
                            message: "选择一首歌曲后，队列会出现在这里。"
                        )
                    }

                    if !upcoming.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("接下来")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(AppTheme.primaryText(scheme))
                                Text("\(upcoming.count) 首")
                                    .font(.system(size: 11))
                                    .foregroundStyle(AppTheme.tertiaryText(scheme))
                                Spacer()
                            }
                            .padding(.horizontal, 2)

                            ForEach(Array(upcoming.enumerated()), id: \.element.id) { index, song in
                                upcomingRow(song, index: index)
                                if song.id != upcoming.last?.id {
                                    Divider().overlay(AppTheme.separator(scheme)).padding(.leading, 56)
                                }
                            }
                        }
                    } else if model.player.currentSong != nil {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle")
                                .font(.system(size: 12))
                            Text(model.player.queue.repeatMode == .off ? "队列已播放结束" : "即将从头循环")
                                .font(.system(size: 11))
                        }
                        .foregroundStyle(AppTheme.tertiaryText(scheme))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 90)
            }
            .scrollIndicators(.hidden)
            .background(AppTheme.background(scheme).ignoresSafeArea())
            .navigationTitle("播放队列")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AppTheme.accent)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                controls
            }
            .alert("清空播放队列？", isPresented: $showClearConfirmation) {
                Button("清空并停止", role: .destructive) {
                    model.player.stopAndClear()
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("正在播放的歌曲也会停止。")
            }
        }
        .presentationDragIndicator(.visible)
        .presentationDetents([.medium, .large])
    }

    private func currentCard(_ song: Song) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                SongArtwork(song: song, cornerRadius: 10)
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("正在播放")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(AppTheme.accent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(AppTheme.accent.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                        EqualizerBars(color: model.player.isPlaying ? AppTheme.accent : AppTheme.tertiaryText(scheme))
                    }
                    Text(song.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText(scheme))
                        .lineLimit(1)
                    Text(song.unknownSafeArtist)
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    model.player.togglePlayPause()
                } label: {
                    Image(systemName: model.player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText(scheme))
                        .frame(width: 38, height: 38)
                        .background(AppTheme.elevated(scheme))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }

            GeometryReader { geometry in
                let duration = max(model.player.duration, song.duration)
                Capsule()
                    .fill(AppTheme.accent)
                    .frame(
                        width: duration > 0 ? geometry.size.width * min(max(model.player.currentTime / duration, 0), 1) : 0,
                        height: 2
                    )
            }
            .frame(height: 2)
            .background(AppTheme.elevated(scheme).clipShape(Capsule()))
        }
        .padding(14)
        .cardStyle(scheme, radius: 18)
    }

    private func upcomingRow(_ song: Song, index: Int) -> some View {
        HStack(spacing: 10) {
            Text("\(index + 1)")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.tertiaryText(scheme))
                .frame(width: 18)
            SongArtwork(song: song, cornerRadius: 7)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                    .lineLimit(1)
                Text(song.unknownSafeArtist)
                    .font(.system(size: 10))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(song.durationText)
                .font(.system(size: 10, design: .rounded).monospacedDigit())
                .foregroundStyle(AppTheme.tertiaryText(scheme))
            Button {
                model.removeFromQueue(song)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture {
            Haptics.tap()
            model.player.jump(to: song.id)
        }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            Divider().overlay(AppTheme.separator(scheme))
            HStack(spacing: 14) {
                Button {
                    Haptics.tap()
                    model.player.toggleShuffle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "shuffle").font(.system(size: 13, weight: .medium))
                        Text("随机").font(.system(size: 12))
                    }
                    .foregroundStyle(model.player.queue.shuffleEnabled ? AppTheme.accent : AppTheme.secondaryText(scheme))
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(AppTheme.elevated(scheme))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    Haptics.tap()
                    model.player.cycleRepeatMode()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: model.player.queue.repeatMode == .one ? "repeat.1" : "repeat")
                            .font(.system(size: 13, weight: .medium))
                        Text(repeatLabel)
                            .font(.system(size: 12))
                    }
                    .foregroundStyle(model.player.queue.repeatMode == .off ? AppTheme.secondaryText(scheme) : AppTheme.accent)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(AppTheme.elevated(scheme))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    showClearConfirmation = true
                } label: {
                    Text("清空")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppTheme.accent)
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                }
                .buttonStyle(.plain)
                .disabled(model.player.queue.count == 0)
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 6)
        }
        .background(.bar)
    }

    private var repeatLabel: String {
        switch model.player.queue.repeatMode {
        case .off: return "不循环"
        case .all: return "列表循环"
        case .one: return "单曲循环"
        }
    }
}
