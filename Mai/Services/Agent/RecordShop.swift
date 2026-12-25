import Foundation

/// Knows a song the way someone behind the counter does: the song itself first,
/// and otherwise what its artist is known for.
struct RecordShop: SongKnowledge, SongEar {
    private let artists = CrateKnowledge()
    let pages = PublicPlaylists()
    private let ear: any SongEar

    init(ear: any SongEar = CatalogueEar.shared) {
        self.ear = ear
    }

    func styleEvidence(for track: Track, in style: MusicStyle) -> StyleEvidence {
        ear.styleEvidence(for: track, in: style)
    }

    func fit(of track: Track, to style: MusicStyle) -> Judgement? { ear.fit(of: track, to: style) }
    func vocals(in track: Track) -> Judgement? { ear.vocals(in: track) }
    func learn(about tracks: [Track], for style: MusicStyle, within limit: Duration) async {
        await ear.learn(about: tracks, for: style, within: limit)
    }

    func facts(for track: Track) -> SongFacts? {
        guard track.provider.allowsLearning else { return nil }
        var original = track
        // A reissue date doesn't move a performance to a new decade. Do not
        // copy facts across a live, demo, remix or instrumental edition.
        let title = SongTitle(track.title)
        if !title.editions.isEmpty, title.performance.isEmpty {
            original = Track(id: track.id, uri: track.uri, title: title.base, artist: track.artist,
                             album: track.album, durationSeconds: track.durationSeconds, provider: track.provider)
        }
        guard var song = SongLibrary.shared.facts(for: original) else {
            var profile = artists.facts(for: track)
            if !title.editions.isEmpty { profile?.year = nil }
            return profile
        }
        if song.genres.isEmpty { song.genres = artists.facts(for: track)?.genres ?? [] }
        return song
    }
}

/// Keep a slow public list available across a deadline. The buffer belongs
/// to this shop, never to the process or a listener profile.
actor PublicPlaylists {
    private struct Page {
        let expires: ContinuousClock.Instant
        let tracks: [Track]
    }
    private var pages = [String: Page]()
    private var previous: (key: String, page: Int)?

    /// Retrying an empty refill must advance even though no history changed.
    func page(for key: String, refill: Bool) -> Int {
        let page = refill && previous?.key == key ? (previous?.page ?? 0) % 6 + 1 : (refill ? 1 : 0)
        previous = (key, page)
        return page
    }

    func take(_ key: String) -> [Track] {
        guard let page = pages.removeValue(forKey: key), page.expires > .now else { return [] }
        return page.tracks
    }

    private func keep(_ tracks: [Track], for key: String) {
        guard !tracks.isEmpty, tracks.allSatisfy({ $0.provider.service.hasPublicLists }) else { return }
        pages = pages.filter { $0.value.expires > .now }
        if pages.count >= 6, let oldest = pages.min(by: { $0.value.expires < $1.value.expires }) {
            pages.removeValue(forKey: oldest.key)
        }
        pages[key] = Page(expires: .now.advanced(by: .seconds(180)), tracks: tracks)
    }

    /// The caller can stop waiting without cancelling the network response.
    /// A short second pass can reattach to this same lookup.
    struct Request: Sendable {
        private let work: Task<[Track]?, Never>

        init(_ text: String, key: String, in buffer: PublicPlaylists, tools: DJTools) {
            work = Task {
                guard let hits = try? await tools.searchPlaylists(text, 15), !Task.isCancelled else { return nil }
                await buffer.keep(hits, for: key)
                return hits
            }
        }

        func cancel() { work.cancel() }

        func answer() async -> [Track]? {
            let (events, sink) = AsyncStream<[Track]?>.makeStream()
            Task {
                sink.yield(await work.value)
                sink.finish()
            }
            for await hits in events { return hits }
            return nil
        }
    }
}
