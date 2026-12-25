import Synchronization
import UIKit
import XCTest
@testable import Mai

/// Settings, keys and covers: what is kept, and where it never goes.
@MainActor
final class StorageTests: XCTestCase {
    private func makeDefaults() -> (UserDefaults, name: String) {
        let name = "mai.storage.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return (UserDefaults(suiteName: name)!, name)
    }

    func testTheKeychainKeepsTheLatestValueUntilItIsEmptied() {
        let store = KeychainStore(), key = "test.\(UUID().uuidString)"
        defer { store.delete(for: key) }
        XCTAssertEqual(store.load(for: key), "")
        for value in ["first", "sécond"] {
            store.save(value, for: key)
            XCTAssertEqual(store.load(for: key), value)
        }
        XCTAssertNil(UserDefaults.standard.object(forKey: key), "Settings go into backups as plain text")
        store.save("", for: key)
        XCTAssertEqual(store.load(for: key), "")
    }

    func testKeysNeverEndUpInTheSettings() {
        let (defaults, name) = makeDefaults()
        let settings = AppSettings(defaults: defaults, useKeychain: false)
        settings.cloudAPIKey = "secret-key"
        settings.ytmBridgeToken = "secret-token"
        settings.sharesMemory = true
        let written = defaults.persistentDomain(forName: name) ?? [:]
        XCTAssertFalse(written.isEmpty)
        XCTAssertFalse("\(written)".contains("secret"), "\(written)")
    }

    func testSettingsAreStillThereNextTime() {
        let (defaults, _) = makeDefaults()
        let first = AppSettings(defaults: defaults, useKeychain: false)
        XCTAssertTrue(first.talksBetweenSongs)
        XCTAssertFalse(first.sharesMemory, "Only ever because they switched it on")
        first.talksBetweenSongs = false
        first.sharesMemory = true
        first.closed = [.spotify]
        let voice = DJVoice.allCases.first { $0 != first.djVoice }!
        first.djVoice = voice
        let next = AppSettings(defaults: defaults, useKeychain: false)
        XCTAssertFalse(next.talksBetweenSongs)
        XCTAssertTrue(next.sharesMemory)
        XCTAssertEqual(next.closed, [.spotify])
        XCTAssertEqual(next.djVoice, voice)
    }

    func testACoverThatFailedOnceIsAskedForAgain() async throws {
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).pngData { $0.fill(CGRect(x: 0, y: 0, width: 8, height: 8)) }
        let isDown = Mutex(true), url = try XCTUnwrap(URL(string: "https://covers.example/a.png"))
        MockURLProtocol.handler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: isDown.withLock { $0 } ? 503 : 200, httpVersion: nil, headerFields: nil)!, picture)
        }
        defer { MockURLProtocol.handler = nil }
        let cache = ArtworkCache(session: MockURLProtocol.makeSession())
        let first = await cache.image(for: url)
        XCTAssertNil(first)
        isDown.withLock { $0 = false }
        let second = await cache.image(for: url)
        XCTAssertNotNil(second)
    }

    /// Whoever redirects the bridge somewhere else would get its token.
    func testARequestWithATokenIsNeverRedirected() throws {
        let session = URLSession.maiMedia, delegate = try XCTUnwrap(session.delegate as? URLSessionTaskDelegate)
        let elsewhere = URLRequest(url: URL(string: "https://elsewhere.example")!)
        for (token, follows) in [("secret", false), (nil, true)] {
            var request = URLRequest(url: URL(string: "https://bridge.example")!)
            request.setValue(token, forHTTPHeaderField: "X-Mai-Token")
            let answer = HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: nil, headerFields: nil)!
            var next: URLRequest??
            delegate.urlSession?(session, task: session.dataTask(with: request), willPerformHTTPRedirection: answer, newRequest: elsewhere) { next = $0 }
            XCTAssertEqual(try XCTUnwrap(next) != nil, follows)
        }
    }
}
