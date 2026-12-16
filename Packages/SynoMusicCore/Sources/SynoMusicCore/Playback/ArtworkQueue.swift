/// One sweep. Promotions append to a faster lane and leave a stale entry behind.
public struct ArtworkQueue {
    public enum Priority: Int, CaseIterable { case playing, visible, upcoming, background }
    private var lanes = Priority.allCases.map { _ in [SongArtworkSource]() }
    private var cursors = Priority.allCases.map { _ in 0 }
    private var pending: [SongArtworkSource: Priority] = [:]
    private var attempted = Set<SongArtworkSource>()

    public init() {}
    public var isEmpty: Bool { pending.isEmpty }

    public mutating func enqueue(_ sources: [SongArtworkSource], priority: Priority) {
        for source in sources where !attempted.contains(source) {
            if let old = pending[source], old.rawValue <= priority.rawValue { continue }
            pending[source] = priority
            lanes[priority.rawValue].append(source)
        }
    }

    public mutating func next() -> SongArtworkSource? {
        for lane in lanes.indices {
            while cursors[lane] < lanes[lane].count {
                let source = lanes[lane][cursors[lane]]
                cursors[lane] += 1
                guard pending[source]?.rawValue == lane else { continue }
                pending[source] = nil
                attempted.insert(source)
                return source
            }
        }
        return nil
    }
}
