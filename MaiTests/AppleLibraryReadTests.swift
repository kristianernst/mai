import Synchronization
import XCTest
@testable import Mai

/// A heart while the library is being read, for somebody who asked for their favourites.
@MainActor
final class AppleLibraryReadTests: XCTestCase {
    func testAHeartLeavesAReadToWhoeverWaitsAndADisconnectStillEndsIt() async throws {
        for leaving in [false, true] {
            let (asked, ask) = AsyncStream<Void>.makeStream(), (held, release) = AsyncStream<Void>.makeStream()
            let reads = Mutex(0), cancelled = Mutex(false)
            let catalogue = AppleCatalogue { path, _, _ in
                if path.hasPrefix("me/recent"), reads.withLock({ $0 += 1; return $0 == 1 }) {
                    ask.yield()
                    for await _ in held { break }
                    cancelled.withLock { $0 = Task.isCancelled }
                }
                return Data(#"{"data":[]}"#.utf8)
            }
            let provider = AppleMusicProvider(catalogue: catalogue, player: SilentJukebox())
            let old = Task { _ = try await provider.fetchTasteLibrary() }
            for await _ in asked { break }
            _ = try await provider.setLiked(true, track: .fixture(id: "1", provider: .appleMusic))

            if leaving {
                provider.forgetLibrary()
                release.finish()
                do {
                    try await old.value
                    XCTFail("A disconnect must end a read that a heart made old")
                } catch is CancellationError {}
                XCTAssertTrue(cancelled.withLock { $0 }, "Disconnect must also cancel the old network read")
            } else {
                _ = try await provider.fetchTasteLibrary()
                XCTAssertEqual(reads.withLock { $0 }, 2, "After a heart, whoever asks next needs a fresh read")
                release.yield()
                try await old.value
                _ = try await provider.fetchTasteLibrary()
                XCTAssertEqual(reads.withLock { $0 }, 2, "The old read must not take the new one's place")
            }
        }
    }
}
