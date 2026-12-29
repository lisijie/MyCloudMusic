import Foundation

public enum RepeatMode: String, Codable, CaseIterable, Sendable {
    case off
    case all
    case one

    public func next() -> RepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

/// Pure, testable playback order management. The engine owns one of these.
public struct PlaybackQueue: Codable, Sendable, Equatable {
    public private(set) var songs: [Song]
    public private(set) var order: [Int]
    public private(set) var cursor: Int?
    public private(set) var shuffleEnabled: Bool
    public private(set) var repeatMode: RepeatMode

    public init(
        songs: [Song] = [],
        startingAt index: Int? = nil,
        shuffle: Bool = false,
        repeatMode: RepeatMode = .off
    ) {
        self.songs = songs
        self.shuffleEnabled = shuffle
        self.repeatMode = repeatMode
        self.order = Array(songs.indices)
        self.cursor = nil
        if shuffle {
            self.order.shuffle()
        }
        if let index, songs.indices.contains(index) {
            if shuffle {
                if let position = order.firstIndex(of: index) {
                    order.swapAt(0, position)
                }
                cursor = 0
            } else {
                cursor = index
            }
        }
    }

    public var current: Song? {
        guard let cursor, order.indices.contains(cursor) else { return nil }
        let songIndex = order[cursor]
        guard songs.indices.contains(songIndex) else { return nil }
        return songs[songIndex]
    }

    public var currentSongID: String? { current?.id }
    public var isEmpty: Bool { songs.isEmpty }
    public var count: Int { songs.count }
    public var currentPosition: Int? {
        guard let cursor else { return nil }
        return cursor + 1
    }

    public var upcoming: [Song] {
        guard let cursor else { return [] }
        return order.dropFirst(cursor + 1).compactMap { index in
            songs.indices.contains(index) ? songs[index] : nil
        }
    }

    public mutating func setQueue(_ newSongs: [Song], startingAt index: Int?, shuffle: Bool? = nil) {
        songs = newSongs
        if let shuffle { shuffleEnabled = shuffle }
        order = Array(newSongs.indices)
        if shuffleEnabled { order.shuffle() }
        cursor = nil
        guard let index, newSongs.indices.contains(index) else { return }
        if shuffleEnabled {
            if let position = order.firstIndex(of: index) {
                order.swapAt(0, position)
            }
            cursor = 0
        } else {
            cursor = index
        }
    }

    public mutating func jump(toSongID id: String) -> Bool {
        guard let songIndex = songs.firstIndex(where: { $0.id == id }),
              let position = order.firstIndex(of: songIndex) else { return false }
        cursor = position
        return true
    }

    public mutating func jump(toIndex index: Int) -> Bool {
        guard let position = order.firstIndex(of: index) else { return false }
        cursor = position
        return true
    }

    /// Advances the queue. `userInitiated` means the listener pressed next, in
    /// which case `.one` behaves like `.all` (NetEase does the same).
    @discardableResult
    public mutating func advance(userInitiated: Bool = false) -> Song? {
        guard !songs.isEmpty else { return nil }
        if repeatMode == .one && !userInitiated {
            return current
        }
        guard let currentCursor = cursor else {
            cursor = startPosition()
            return current
        }
        if currentCursor + 1 < order.count {
            cursor = currentCursor + 1
            return current
        }
        switch repeatMode {
        case .off:
            // Keep the last track as "current" so the mini player stays put,
            // but tell the engine there is nothing else to play.
            return nil
        case .all, .one:
            cursor = startPosition()
            return current
        }
    }

    /// Goes back one track. At the start of the queue it wraps only in `.all` mode.
    @discardableResult
    public mutating func previous() -> Song? {
        guard !songs.isEmpty else { return nil }
        guard let currentCursor = cursor else {
            cursor = startPosition()
            return current
        }
        if currentCursor > 0 {
            cursor = currentCursor - 1
            return current
        }
        guard repeatMode == .all || repeatMode == .one else { return nil }
        cursor = order.count - 1
        return current
    }

    public mutating func toggleShuffle() {
        shuffleEnabled.toggle()
        guard let currentSong = current else {
            order = Array(songs.indices)
            if shuffleEnabled { order.shuffle() }
            return
        }
        guard let currentSongIndex = songs.firstIndex(where: { $0.id == currentSong.id }) else { return }
        var newOrder = Array(songs.indices)
        newOrder.removeAll { $0 == currentSongIndex }
        if shuffleEnabled {
            newOrder.shuffle()
            newOrder.insert(currentSongIndex, at: 0)
            order = newOrder
            cursor = 0
        } else {
            order = newOrder
            order.insert(currentSongIndex, at: min(currentSongIndex, order.count))
            cursor = currentSongIndex
        }
    }

    public mutating func cycleRepeatMode() {
        repeatMode = repeatMode.next()
    }

    public mutating func append(_ newSongs: [Song]) {
        let existingIDs = Set(songs.map(\.id))
        let filtered = newSongs.filter { !existingIDs.contains($0.id) }
        guard !filtered.isEmpty else { return }
        let start = songs.count
        songs.append(contentsOf: filtered)
        order.append(contentsOf: (start..<songs.count))
        if cursor == nil {
            cursor = nil
        }
    }

    /// Inserts a song directly after the current track. If it is already in the
    /// queue it is moved instead of duplicated.
    public mutating func insertNext(_ song: Song) {
        if let existing = songs.firstIndex(where: { $0.id == song.id }) {
            guard let position = order.firstIndex(of: existing) else { return }
            guard let cursor else { return }
            if position == cursor { return }
            var newCursor = cursor
            if position < cursor { newCursor -= 1 }
            order.remove(at: position)
            self.cursor = newCursor
            let target = min(newCursor + 1, order.count)
            order.insert(existing, at: target)
            return
        }
        songs.append(song)
        let newIndex = songs.count - 1
        if let cursor {
            order.insert(newIndex, at: min(cursor + 1, order.count))
        } else {
            order.append(newIndex)
        }
    }

    /// Moves a song in playback order while keeping the current track selected.
    public mutating func move(songID: String, before beforeSongID: String?) -> Bool {
        guard let songIndex = songs.firstIndex(where: { $0.id == songID }),
              let source = order.firstIndex(of: songIndex) else { return false }
        let currentIndex = current.flatMap { current in songs.firstIndex(where: { $0.id == current.id }) }
        order.remove(at: source)
        let destination: Int
        if let beforeSongID,
           let beforeIndex = songs.firstIndex(where: { $0.id == beforeSongID }),
           let position = order.firstIndex(of: beforeIndex) {
            destination = position
        } else {
            destination = order.count
        }
        order.insert(songIndex, at: destination)
        if let currentIndex {
            cursor = order.firstIndex(of: currentIndex)
        }
        return true
    }

    @discardableResult
    public mutating func removeSong(id: String) -> Bool {
        guard let songIndex = songs.firstIndex(where: { $0.id == id }) else { return false }
        let wasCurrent = current?.id == id
        songs.remove(at: songIndex)

        // Rebuild the order and translate it after the removed index.
        var newOrder: [Int] = []
        for value in order {
            if value == songIndex { continue }
            newOrder.append(value > songIndex ? value - 1 : value)
        }
        order = newOrder

        guard wasCurrent else {
            if let cursor, cursor >= order.count {
                self.cursor = order.isEmpty ? nil : order.count - 1
            }
            return true
        }

        if order.isEmpty {
            cursor = nil
        } else {
            let target = min(cursor ?? 0, order.count - 1)
            cursor = target
        }
        return true
    }

    public mutating func clear() {
        songs = []
        order = []
        cursor = nil
    }

    private func startPosition() -> Int {
        0
    }
}

/// A durable transport snapshot. Persisting the queue itself preserves the
/// shuffled order instead of generating a different order after relaunch.
public struct PlaybackSnapshot: Codable, Sendable, Equatable {
    public var origin: PlayOrigin?
    public var queue: PlaybackQueue
    public var position: TimeInterval

    public init(queue: PlaybackQueue, position: TimeInterval) {
        self.queue = queue
        self.position = max(0, position)
    }
}
