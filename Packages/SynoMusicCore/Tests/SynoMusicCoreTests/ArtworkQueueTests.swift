import XCTest
import SynoMusicCore

final class ArtworkQueueTests: XCTestCase {
    func testPromotionAndDeduplication() {
        var queue = ArtworkQueue()
        let sources = (0..<50_000).map { SongArtworkSource.song(id: String($0)) }
        queue.enqueue(sources, priority: .background)
        queue.enqueue([sources[9], sources[7]], priority: .upcoming)
        queue.enqueue([sources[7]], priority: .visible)
        queue.enqueue([sources[6]], priority: .playing)
        XCTAssertEqual(queue.next(), sources[6])
        queue.enqueue([sources[6]], priority: .playing)
        XCTAssertEqual(queue.next(), sources[7])
        XCTAssertEqual(queue.next(), sources[9])
        for i in sources.indices where ![6, 7, 9].contains(i) {
            XCTAssertEqual(queue.next(), sources[i])
        }
        XCTAssertNil(queue.next())
        XCTAssertTrue(queue.isEmpty)
    }
}
