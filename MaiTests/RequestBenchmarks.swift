import Foundation
import XCTest
@testable import Mai

/// Measures the public steering action through the first provider handoff.
/// The same synthetic delays are used on both revisions. This excludes media
/// startup, text-to-speech and network variance, which are measured separately.
actor RequestCatalog: MusicProvider {
    static let song = Track.fixture(id: "night", title: "Night Drive", artist: "Paper Moons")
    var isConnected: Bool { true }
    private(set) var searchCount = 0
    private(set) var libraryCount = 0
    private(set) var relatedCount = 0
    private(set) var played: [Track] = []
    private(set) var handoff: ContinuousClock.Instant?
    var hits = [song]
    func returnHits(_ tracks: [Track]) { hits = tracks }

    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) {
        libraryCount += 1
        try await Task.sleep(for: .milliseconds(15))
        return ([], [])
    }
    func searchTracks(query: String, limit: Int) async throws -> [Track] {
        searchCount += 1
        try await Task.sleep(for: .milliseconds(20))
        return Array(hits.prefix(limit))
    }
    func fetchRelated(to track: Track, limit: Int) async throws -> [Track] {
        relatedCount += 1
        try await Task.sleep(for: .milliseconds(25))
        return [Track.fixture(id: "related-\(relatedCount)", title: "Track \(relatedCount)", artist: "Artist \(relatedCount)")]
    }
    func fetchNewReleases(limit: Int) async throws -> [Track] {
        try await Task.sleep(for: .milliseconds(30))
        return []
    }
    func playSet(tracks: [Track]) async throws {
        handoff = .now
        if let first = tracks.first { played.append(first) }
    }
    func currentPlayback() async throws -> PlaybackSnapshot { .empty }
    func enqueue(track: Track) async throws {}
    func pause() async throws {}
    func resume() async throws {}
    func stop() async {}
    func seek(to seconds: Double) async throws {}
}

private struct BenchmarkVoice: VoiceOutputEngine {
    func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws {}
    func stopSpeaking() async {}
}

@MainActor
func localRequestSuite() -> (MaiOrchestrator, RequestCatalog) {
    let source = RequestCatalog()
    let defaults = UserDefaults(suiteName: "mai.request.\(UUID().uuidString)")!
    let settings = AppSettings(defaults: defaults, useKeychain: false)
    settings.musicProvider = .youtubeMusic
    settings.talksBetweenSongs = false
    let orchestrator = MaiOrchestrator(
        settings: settings, memory: TasteMemoryStore(inMemory: true),
        audioDirector: AudioDirector(), lyricsService: LyricsService(session: MockURLProtocol.makeSession()),
        sources: MusicSources(source),
        forceAgentOverride: LocalHeuristicAgent(), systemVoice: BenchmarkVoice()
    )
    return (orchestrator, source)
}

@MainActor
final class RequestBenchmarks: XCTestCase {
    func testNamedSongTimeToProvider() async throws {
        var cold = [Double](), warm = [Double]()
        var searches = 0, related = 0, library = 0
        for _ in 0..<12 {
            let (app, provider) = localRequestSuite()
            for isRepeat in [false, true] {
                let start = ContinuousClock.now
                app.send(.submitSteering("Play Night Drive by Paper Moons"))
                await app.waitForCurrentAction()
                let result = await provider.handoff
                let finish = try XCTUnwrap(result)
                let delta = start.duration(to: finish)
                let ms = Double(delta.components.seconds) * 1000 + Double(delta.components.attoseconds) / 1e15
                XCTAssertGreaterThan(ms, 0)
                XCTAssertEqual(app.currentTrack?.id, RequestCatalog.song.id)
                if isRepeat { warm.append(ms) } else { cold.append(ms) }
            }
            let played = await provider.played
            XCTAssertEqual(played.map(\.id), ["night", "night"])
            searches += await provider.searchCount
            related += await provider.relatedCount
            library += await provider.libraryCount
            app.send(.togglePlayPause)
            await app.waitForCurrentAction()
        }
        for (scenario, times) in [("cold", cold), ("repeat", warm)] {
            let samples = times.sorted()
            let p95 = samples[Int(ceil(Double(times.count) * 0.95)) - 1]
            print("MAI_BENCH request=\(scenario) n=\(samples.count) median_ms=\((samples[5]+samples[6])/2) p95_ms=\(p95)")
        }
        print("MAI_BENCH request=total searches=\(searches) related=\(related) libraries=\(library)")
    }
}
