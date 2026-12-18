import SwiftUI
import SynoMusicCore

struct QueueView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showClearConfirmation = false

    private let background = Color(hex: 0x0D0D12)

    private var orderedSongs: [Song] {
        let queue = model.player.queue
        return queue.order.compactMap { index in
            queue.songs.indices.contains(index) ? queue.songs[index] : nil
        }
    }

    var body: some View {
        let songs = orderedSongs
        VStack(spacing: 0) {
            header
            GeometryReader { geometry in
                ScrollViewReader { proxy in
                    ScrollView {
                        if songs.isEmpty {
                            EmptyStateView(
                                icon: "music.note.list",
                                title: "The playback queue is empty",
                                message: "Select a song and the queue will appear here."
                            )
                            .padding(.top, 48)
                        } else {
                            LazyVStack(spacing: 0) {
                                ForEach(songs) { song in
                                    queueRow(song)
                                        .id(song.id)
                                        .draggable(song.id)
                                        .dropDestination(for: String.self) { songIDs, _ in
                                            guard let songID = songIDs.first,
                                                  songID != song.id else { return false }
                                            Haptics.tap()
                                            model.player.moveQueueItem(songID: songID, before: song.id)
                                            return true
                                        }
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .onAppear { scrollToCurrent(using: proxy, animated: false) }
                    .onChange(of: geometry.size.height) { _, _ in
                        scrollToCurrent(using: proxy, animated: false)
                    }
                    .onChange(of: model.player.queue.order) { _, _ in
                        scrollToCurrent(using: proxy, animated: false)
                    }
                    .onChange(of: model.player.currentSong?.id) { _, _ in
                        scrollToCurrent(using: proxy, animated: true)
                    }
                }
            }
            controls
        }
        .background(background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .presentationBackground(background)
        .presentationCornerRadius(24)
        .presentationDragIndicator(.visible)
        .presentationDetents([.fraction(0.72)])
        .presentationContentInteraction(.scrolls)
        .alert("Clear playback queue?", isPresented: $showClearConfirmation) {
            Button("Clear & Stop", role: .destructive) {
                model.player.stopAndClear()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The song currently playing will also stop.")
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 6) {
            Text("Now Playing")
                .font(.system(size: 22, weight: .semibold))
            Text(verbatim: "\(model.player.queue.count)")
                .font(.system(size: 15, weight: .medium))
                .alignmentGuide(VerticalAlignment.center) { $0[VerticalAlignment.center] + 3 }
            Spacer()
            Button {
                showClearConfirmation = true
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 20, weight: .regular))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(model.player.queue.isEmpty)
            .accessibilityLabel("Clear Playback Queue")
        }
        .foregroundStyle(.white.opacity(0.92))
        .buttonStyle(.plain)
        .padding(.leading, 20)
        .padding(.trailing, 10)
        .padding(.top, 24)
        .padding(.bottom, 6)
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 20)
                .onEnded { value in
                    if value.translation.height > 60,
                       value.translation.height > abs(value.translation.width) {
                        dismiss()
                    }
                }
        )
    }

    private func queueRow(_ song: Song) -> some View {
        let isCurrent = song.id == model.player.currentSong?.id
        let index = orderedSongs.firstIndex(where: { $0.id == song.id })
        return HStack(spacing: 0) {
            Button {
                guard !isCurrent else { return }
                Haptics.tap()
                model.player.jump(to: song.id)
            } label: {
                HStack(spacing: 8) {
                    if isCurrent {
                        Group {
                            if model.player.isPlaying && !reduceMotion {
                                EqualizerBars(color: AppTheme.accent)
                            } else {
                                Image(systemName: "waveform")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(AppTheme.accent)
                            }
                        }
                        .frame(width: 16, height: 16)
                        .accessibilityHidden(true)
                    }
                    (
                        Text(song.unknownSafeTitle)
                            .foregroundColor(isCurrent ? AppTheme.accent : .white.opacity(0.9))
                        + Text(verbatim: " · \(song.unknownSafeArtist)")
                            .foregroundColor(isCurrent ? AppTheme.accent : .white.opacity(0.42))
                    )
                    .font(.system(size: 16))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityValue(isCurrent ? Text("Now Playing") : Text(verbatim: ""))
            .accessibilityIdentifier("queueSong-\(song.id)")
            .accessibilityAction(named: "Move Forward") {
                guard let index, index > 0 else { return }
                let beforeID = orderedSongs[index - 1].id
                model.player.moveQueueItem(songID: song.id, before: beforeID)
            }
            .accessibilityAction(named: "Move Backward") {
                guard let index, index + 1 < orderedSongs.count else { return }
                let beforeID = index + 2 < orderedSongs.count ? orderedSongs[index + 2].id : nil
                model.player.moveQueueItem(songID: song.id, before: beforeID)
            }

            Button {
                model.removeFromQueue(song)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(.white.opacity(0.3))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Remove \(song.unknownSafeTitle)")
        }
        .buttonStyle(.plain)
        .padding(.leading, 20)
        .padding(.trailing, 6)
        .background(isCurrent ? Color.white.opacity(0.035) : .clear)
        .accessibilityHint("Touch and hold, then drag to adjust the playback order.")
    }

    private func scrollToCurrent(using proxy: ScrollViewProxy, animated: Bool) {
        guard let songID = model.player.currentSong?.id else { return }
        if animated {
            if reduceMotion {
                proxy.scrollTo(songID, anchor: .center)
            } else {
                withAnimation(.easeInOut(duration: 0.3)) {
                    proxy.scrollTo(songID, anchor: .center)
                }
            }
        } else {
            proxy.scrollTo(songID, anchor: .center)
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Button {
                Haptics.tap()
                model.player.cycleRepeatMode()
            } label: {
                Label(repeatLabel, systemImage: model.player.queue.repeatMode == .one ? "repeat.1" : "repeat")
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
            }
            Button {
                Haptics.tap()
                model.player.toggleShuffle()
            } label: {
                Label(model.player.queue.shuffleEnabled ? "Shuffle" : "Play in order", systemImage: model.player.queue.shuffleEnabled ? "shuffle" : "text.line.first.and.arrowtriangle.forward")
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
            }
        }
        .font(.system(size: 14, weight: .medium))
        .foregroundStyle(.white.opacity(0.9))
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(background)
    }

    private var repeatLabel: LocalizedStringKey {
        switch model.player.queue.repeatMode {
        case .off: return "No repeat"
        case .all: return "Repeat all"
        case .one: return "Repeat One"
        }
    }
}
