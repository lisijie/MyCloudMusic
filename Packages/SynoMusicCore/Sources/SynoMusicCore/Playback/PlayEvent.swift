import Foundation

public struct PlayOrigin: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case dailyMix, roam
        case library, artist, album, playlist, search, favorites, recent, recentlyAdded, queue, cache
    }

    public let kind: Kind
    public let id: String?

    public init(_ kind: Kind, id: String? = nil) {
        self.kind = kind
        self.id = id
    }
}

public struct PlayEvent: Sendable {
    public let id = UUID()
    public let song: Song
    public let origin: PlayOrigin
    public let startedAt: Date
    public let isRepeat: Bool
    public internal(set) var duration: TimeInterval
    public internal(set) var playedSeconds: TimeInterval = 0
    public internal(set) var skipped = false
    public internal(set) var finished = false
}

// Measure running time independently of the seekable media position.
struct ListeningClock {
    private(set) var event: PlayEvent
    private var runningSince: TimeInterval?

    init(event: PlayEvent) { self.event = event }

    mutating func resume(at time: TimeInterval) {
        if runningSince == nil { runningSince = time }
    }

    mutating func pause(at time: TimeInterval) {
        guard let start = runningSince else { return }
        event.playedSeconds += max(0, time - start)
        runningSince = nil
    }

    func snapshot(at time: TimeInterval, duration: TimeInterval) -> PlayEvent {
        var copy = self
        copy.pause(at: time)
        if duration.isFinite && duration > 0 { copy.event.duration = duration }
        return copy.event
    }
}
