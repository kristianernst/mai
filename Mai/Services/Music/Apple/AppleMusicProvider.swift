import Foundation

/// Apple Music for the rest of the app: its catalogue, its player and the listener's library.
@MainActor
final class AppleMusicProvider: MusicProvider {
    private nonisolated let catalogue: AppleCatalogue
    private let player: any Jukebox

    /// What should play: this one, and then these. A wish counts right away.
    private var current: Track?
    private var waiting: [Track] = []
    /// The music ends with the song that's on.
    private var stops = false
    /// What the player really has, and where it is in there. `bring` hands it the rest.
    private var given: [Track] = []
    private var place = 0
    /// Songs that began since Juju last looked.
    private var news: [Track] = []
    /// What the player was just told. It takes a moment to get there, and until then this is what counts.
    private var told: (isPlaying: Bool, until: Date)?
    private var last = PlaybackSnapshot.empty
    private var turn: Task<Void, Never>?
    private var bell: AsyncStream<Void>.Continuation?
    private var hasRung = false

    init(catalogue: AppleCatalogue = AppleCatalogue(), player: (any Jukebox)? = nil) {
        self.catalogue = catalogue
        #if targetEnvironment(simulator) && DEBUG
        self.player = player ?? SilentJukebox()
        #else
        self.player = player ?? AppleJukebox(catalogue: catalogue)
        #endif
        self.player.onChange = { [weak self] in
            self?.hasRung = true
            self?.bell?.yield()
        }
    }

    nonisolated var isConnected: Bool { get async { true } }

    // MARK: - The catalogue

    nonisolated func searchTracks(query: String, limit: Int) async throws -> [Track] { try await catalogue.search(query, limit: limit).map(Track.init) }
    nonisolated func fetchTopSongs(by artist: String) async throws -> [Track] { try await catalogue.topSongs(by: artist).map(Track.init) }
    nonisolated func fetchLatest(by artist: String, _ kind: Release) async throws -> [Track] { try await catalogue.latest(by: artist, kind).map(Track.init) }
    nonisolated func fetchAlbum(_ query: String) async throws -> [Track] { try await catalogue.album(query).map(Track.init) }
    nonisolated func fetchRelated(to track: Track, limit: Int) async throws -> [Track] { try await catalogue.related(to: track, limit: limit).map(Track.init) }
    nonisolated func fetchNewReleases(limit: Int) async throws -> [Track] { Array(try await fetchTopic("new releases").shuffled().prefix(limit)) }
    nonisolated func fetchCredits(for track: Track) async throws -> SongCredits? { try await catalogue.credits(for: track) }

    nonisolated func searchPlaylists(_ query: String, limit: Int) async throws -> [Track] {
        let lists = try await catalogue.lists(called: query)
        if let style = StyleBook.style(named: query) {
            CatalogueEar.shared.observe(Dictionary(lists.filter(\.isExact).flatMap(\.songs).map { ($0.id.rawValue, 1) }, uniquingKeysWith: +), for: style)
        }
        return Array(unique(lists).prefix(limit))
    }

    nonisolated func fetchTopic(_ topic: String) async throws -> [Track] { Array(unique(try await catalogue.lists(called: topic).filter(\.isExact)).prefix(100)) }

    /// Songs that are on more than one list first, then in turns.
    private nonisolated func unique(_ lists: [AppleCatalogue.ListedSongs]) -> [Track] {
        let rows = lists.map { $0.songs.map(Track.init) }, votes = Dictionary(rows.joined().map { ($0.normalizedDedupKey, 1) }, uniquingKeysWith: +)
        var seen = Set<String>()
        let songs = Topic.interleave(rows).filter { seen.insert($0.normalizedDedupKey).inserted }
        return songs.filter { votes[$0.normalizedDedupKey, default: 0] > 1 } + songs.filter { votes[$0.normalizedDedupKey, default: 0] <= 1 }
    }

    // MARK: - The listener's library

    /// One shared read survives a caller's timeout, but never a disconnect. A heart makes it old
    /// for whoever asks next, and whoever already waits still hears it.
    private var mine: (at: Date, read: Task<AppleCatalogue.Library, any Error>)?
    /// Every read on its way, old ones too: a disconnect ends them all.
    private var reads: Set<Task<AppleCatalogue.Library, any Error>> = []
    private var accountRevision = 0

    func forgetLibrary() {
        accountRevision &+= 1
        for read in reads { read.cancel() }
        reads = []
        mine = nil
    }

    func fetchTasteLibrary() async throws -> (recent: [Track], liked: [Track]) {
        let started = accountRevision
        let read: Task<AppleCatalogue.Library, any Error>
        if let mine, mine.at.timeIntervalSinceNow > -600 {
            read = mine.read
        } else {
            read = Task { [catalogue] in try await catalogue.library() }
            mine = (.now, read)
            reads.insert(read)
        }
        let result = await read.result
        reads.remove(read)
        guard started == accountRevision else { throw CancellationError() }
        switch result {
        case .success(let library): return (library.recent.map(Track.init), library.favourites.map(Track.init))
        case .failure(let error):
            if mine?.read == read { mine = nil }
            throw error
        }
    }

    func setLiked(_ liked: Bool, track: Track) async throws -> LikeResult {
        let started = accountRevision
        try await catalogue.setFavourite(liked, track.id)
        guard started == accountRevision else { throw CancellationError() }
        mine = nil
        return .saved
    }

    nonisolated func savePlaylist(_ name: String, of tracks: [Track]) async throws -> Bool {
        try await catalogue.savePlaylist(name, of: tracks.map(\.id))
        return true
    }

    // MARK: - The player

    func playSet(tracks: [Track]) async throws { try await playSet(tracks: tracks, from: 0) }

    func playSet(tracks: [Track], from seconds: Double) async throws {
        guard !tracks.isEmpty else { return }
        let songs = try await player.load(tracks)
        guard let first = songs.first else { throw MaiError.providerUnavailable("Apple Music doesn’t have that any more.") }
        try await inTurn { [self] in
            try Task.checkCancellation()
            let now = stops ? [first] : songs
            try await player.play(now, from: seconds)
            (current, waiting, given, place, news) = (first, Array(songs.dropFirst()), now, 0, [])
            expect(isPlaying: true)
        }
    }

    nonisolated func prepare(_ tracks: [Track]) async { _ = try? await catalogue.songs(for: tracks) }

    func pause() async throws {
        player.pause()
        expect(isPlaying: false)
    }

    func resume() async throws {
        guard current != nil else { return }
        try await player.resume()
        expect(isPlaying: true)
    }

    func stop() async {
        player.stop()
        // Something may still be on its way in.
        try? await inTurn { [self] in
            player.stop()
            (current, waiting, given, place, news, told, last) = (nil, [], [], 0, [], nil, .empty)
        }
    }

    func seek(to seconds: Double) async throws { player.time = max(0, seconds) }
    func repeatSong(_ isOn: Bool) async throws -> Bool { player.repeatSong(isOn); return true }
    func setPrivate(_ isPrivate: Bool) async { player.setPrivate(isPrivate) }

    func advance(to track: Track) async -> Bool {
        let isThere = try? await inTurn { [self] in
            look()
            // It may have gone there by itself just now.
            if current != track || !news.contains(track) {
                guard rest.first == track, !last.hasEnded else { return false }
                move(to: place + 1)
                expect(isPlaying: true)
                try await player.skip()
            }
            news = []
            return true
        }
        return isThere == true
    }

    // MARK: - What waits

    func lineUp(_ tracks: [Track]) async throws -> Bool {
        guard current != nil else { return false }
        // Whoever asks can't know yet what began since the last look.
        waiting = tracks.filter { !news.contains($0) }
        try await bring()
        return true
    }

    func enqueue(track: Track) async throws {
        waiting.append(track)
        try await bring()
    }

    func takeOut(_ track: Track) {
        waiting.removeAll { $0.id == track.id }
        Task { try? await bring() }
    }

    func stopAfterSong(_ isOn: Bool) async {
        stops = isOn
        try? await bring()
    }

    private var due: [Track] { stops ? [] : waiting }
    private var rest: ArraySlice<Track> { given.dropFirst(place + 1) }

    /// Brings the player in line with what waits. Getting songs takes a while, and meanwhile others end and
    /// wishes change. So what counts is how things are once it's its turn. It goes on when whoever asked is gone.
    private func bring() async throws {
        let wanted = due
        try await Task {
            do {
                let found = try await player.load(wanted)
                // Apple may not have all of them any more.
                if waiting == wanted { waiting = found }
                try await inTurn { [self] in
                    look()
                    guard let current, Array(rest) != due else { return }
                    given = given.prefix(place + 1) + (try await player.lineUp(due, after: current))
                }
            } catch {
                if waiting == wanted { waiting = Array(rest) }
                throw error
            }
        }.value
    }

    /// One thing at a time. Apple's player mixes up two changes that come close together.
    private func inTurn<Result: Sendable>(_ work: @escaping @MainActor () async throws -> Result) async throws -> Result {
        let last = turn
        let mine = Task { await last?.value; return try await work() }
        turn = Task { _ = try? await mine.value }
        return try await withTaskCancellationHandler { try await mine.value } onCancel: { mine.cancel() }
    }

    // MARK: - Where it is

    func currentPlayback() async throws -> PlaybackSnapshot {
        // Whoever gave the last order hears first how it went.
        await turn?.value
        let isThere = look()
        news = []
        guard isThere else { return reading(isPlaying: told?.isPlaying == true, at: player.song == current?.id ? player.time : 0) }
        var now = reading(isPlaying: player.isPlaying, at: player.time)
        if !now.isPlaying, last.isPlaying || last.hasEnded, rest.isEmpty, last.currentTrack == now.currentTrack, last.remainingSeconds < 5 {
            (now.hasEnded, now.elapsedSeconds) = (true, now.durationSeconds)
        }
        last = now
        return now
    }

    /// Finds out which song the player is at. False while it's still on its way to where it was told to go.
    @discardableResult private func look() -> Bool {
        let song = player.song
        if let told, .now < told.until, song != current?.id || player.isPlaying != told.isPlaying { return false }
        told = nil
        // From here on first: the same song can be in there twice.
        if let song, song != current?.id, let there = given.indices.dropFirst(place).first(where: { given[$0].id == song }) ?? given.lastIndex(where: { $0.id == song }) { move(to: there) }
        return true
    }

    /// It's at this one of its songs now. What it passed doesn't wait any more, and going back brings that back.
    private func move(to index: Int) {
        if index > place {
            for song in given[(place + 1)...index] {
                if let first = waiting.firstIndex(of: song) { waiting.remove(at: first) }
                news.append(song)
            }
        } else if index < place { waiting = given[(index + 1)...place] + waiting }
        (place, current) = (index, given[index])
    }

    private func expect(isPlaying: Bool) { told = current == nil ? nil : (isPlaying, .now + 4) }

    private func reading(isPlaying: Bool, at seconds: Double) -> PlaybackSnapshot {
        PlaybackSnapshot(currentTrack: current, isPlaying: isPlaying, elapsedSeconds: seconds, durationSeconds: current?.durationSeconds ?? 0, upcoming: waiting)
    }

    func waitForChange(atMost time: Duration) async {
        if hasRung { hasRung = false; return }
        let (rings, bell) = AsyncStream<Void>.makeStream()
        self.bell = bell
        let timer = Task { try? await Task.sleep(for: time); bell.finish() }
        for await _ in rings { break }
        timer.cancel()
        hasRung = false
    }
}
