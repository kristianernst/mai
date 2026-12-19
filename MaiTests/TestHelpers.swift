import Foundation
import UIKit
import XCTest
@testable import Mai

/// Thread-safe mock URLProtocol for deterministic HTTP testing of LRCLIB, Spotify, and YouTube Music providers.
final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: config)
    }
}

final class InMemorySecretStore: SecretStore, @unchecked Sendable {
    private var storage: [String: String] = [:]
    private let lock = NSLock()

    func save(_ value: String, for key: String) {
        lock.withLock { storage[key] = value }
    }

    func load(for key: String) -> String {
        lock.withLock { storage[key] ?? "" }
    }

    func delete(for key: String) {
        lock.withLock { _ = storage.removeValue(forKey: key) }
    }
}

extension Track {
    static func fixture(
        id: String,
        title: String = "Track",
        artist: String = "Artist",
        duration: Double = 210,
        provider: MusicProviderKind = .youtubeMusic,
        artworkURL: URL? = nil
    ) -> Track {
        Track(
            id: id,
            uri: provider == .spotify ? "spotify:track:\(id)" : "ytm:track:\(id)",
            title: title,
            artist: artist,
            album: "Album",
            durationSeconds: duration,
            provider: provider,
            artworkURL: artworkURL
        )
    }
}
