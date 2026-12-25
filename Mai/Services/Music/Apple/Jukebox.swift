import Combine
import Foundation
import class MusicKit.ApplicationMusicPlayer
import class MusicKit.MusicPlayer
import struct MusicKit.Song

/// A player that makes the sound by itself, as far as Juju uses it. Apple's is one. The silent one is for
/// tests and the simulator, where Apple's doesn't work.
@MainActor
protocol Jukebox: AnyObject {
    /// Something happened that nobody here did: a song ended, or somebody pressed a button on the lock screen.
    var onChange: (() -> Void)? { get set }
    /// The song it's at.
    var song: String? { get }
    var isPlaying: Bool { get }
    var time: Double { get set }

    /// Gets these, and returns the ones there are. This is what takes time, and it changes nothing yet.
    func load(_ tracks: [Track]) async throws -> [Track]
    /// Starts over with these.
    func play(_ tracks: [Track], from seconds: Double) async throws
    /// These come after this song, instead of what waited there before. Returns the ones it took, which are those it has loaded.
    func lineUp(_ tracks: [Track], after song: Track) async throws -> [Track]
    /// Goes on to the next song, and plays it.
    func skip() async throws
    func pause()
    func resume() async throws
    func stop()
    func repeatSong(_ isOn: Bool)
    /// What plays leaves no trace in Apple Music's own history.
    func setPrivate(_ isPrivate: Bool)
}

/// Apple's own player. It plays outside this app and goes on when Juju sleeps.
@MainActor
final class AppleJukebox: Jukebox {
    typealias Entry = MusicPlayer.Queue.Entry

    var onChange: (() -> Void)?
    private let catalogue: AppleCatalogue
    /// Only ever used from here, on the main actor. Apple hasn't marked it that way.
    private nonisolated(unsafe) let player = ApplicationMusicPlayer.shared
    /// Which song an entry of the queue is. Apple can give an entry another id once it's in there, and
    /// another edition of the song when somebody owns that one. Its name stays.
    private var songs: [String: String] = [:]
    private var loaded: [String: Song] = [:]
    private var watching: Set<AnyCancellable> = []
    private var isPrivate = false

    init(catalogue: AppleCatalogue) { self.catalogue = catalogue }

    var song: String? { player.queue.currentEntry.flatMap(song) }
    var isPlaying: Bool { player.state.playbackStatus == .playing }
    var time: Double {
        get { max(0, player.playbackTime) }
        set { player.playbackTime = newValue }
    }

    func load(_ tracks: [Track]) async throws -> [Track] {
        let missing = tracks.filter { loaded[$0.id] == nil }
        if !missing.isEmpty { for found in try await catalogue.songs(for: missing) { loaded[found.track.id] = found.song } }
        return tracks.filter { loaded[$0.id] != nil }
    }

    func play(_ tracks: [Track], from seconds: Double) async throws {
        songs.removeAll()
        try await start(tracks.compactMap(entry), at: seconds, plays: true)
    }

    func lineUp(_ tracks: [Track], after song: Track) async throws -> [Track] {
        let next = tracks.filter { loaded[$0.id] != nil }, entries = player.queue.entries
        guard let current = player.queue.currentEntry else { return [] }
        // The same song can be in there twice, so look from where it is.
        let here = entries.firstIndex { $0.id == current.id } ?? entries.startIndex
        if let place = entries[here...].firstIndex(where: { self.song($0) == song.id }) {
            player.queue.entries.replaceSubrange(entries.index(after: place)..., with: next.compactMap(entry))
        } else {
            // It has lost its place. The same song at the same second is the next best thing.
            try await start([current] + next.compactMap(entry), at: time, plays: isPlaying)
        }
        return next
    }

    func skip() async throws {
        try await player.skipToNextEntry()
        if !isPlaying { try await player.play() }
    }
    func pause() { player.pause() }
    func resume() async throws { try await player.play() }
    func stop() { player.stop() }
    func repeatSong(_ isOn: Bool) { player.state.repeatMode = isOn ? .one : MusicPlayer.RepeatMode.none }

    func setPrivate(_ isPrivate: Bool) {
        self.isPrivate = isPrivate
        if #available(iOS 26.4, *) { player.queue.affectsListeningHistory = !isPrivate }
    }

    private func start(_ entries: [Entry], at seconds: Double, plays: Bool) async throws {
        player.queue = ApplicationMusicPlayer.Queue(entries)
        setPrivate(isPrivate)
        watch()
        if seconds > 0.5 || !plays {
            try await player.prepareToPlay()
            player.playbackTime = seconds
        }
        if plays { try await player.play() }
    }

    private func entry(for track: Track) -> Entry? {
        guard let song = loaded[track.id] else { return nil }
        let entry = Entry(song)
        for key in [entry.id, song.id.rawValue, Self.name(entry)] { songs[key] = track.id }
        return entry
    }

    private func song(_ entry: Entry) -> String? { songs[entry.id] ?? (entry.item?.id.rawValue).flatMap { songs[$0] } ?? songs[Self.name(entry)] }
    private static func name(_ entry: Entry) -> String { entry.title + "|" + (entry.subtitle ?? "") }

    /// Both say so just before they change, so look a moment later.
    private func watch() {
        watching.removeAll()
        player.queue.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in MainActor.assumeIsolated { self?.onChange?() } }.store(in: &watching)
        player.state.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in MainActor.assumeIsolated { self?.onChange?() } }.store(in: &watching)
    }
}

#if DEBUG
/// Plays nothing, but on time.
@MainActor
final class SilentJukebox: Jukebox {
    var onChange: (() -> Void)?
    private(set) var order: [Track] = []
    private(set) var place = 0
    private(set) var isPlaying = false
    private(set) var isRepeating = false, isPrivate = false
    private var before = 0.0, since = Date.now
    private var end: Task<Void, Never>?
    /// `MAI_SPEED 20` plays an hour in three minutes.
    private let speed = max(1, UserDefaults.standard.double(forKey: "MAI_SPEED"))
    /// How long a slow connection takes to find songs.
    var delay = Duration.zero

    var song: String? { order.indices.contains(place) ? order[place].id : nil }
    var time: Double {
        get { min(length, before + (isPlaying ? -since.timeIntervalSinceNow * speed : 0)) }
        set { (before, since) = (newValue, .now); wait() }
    }
    private var length: Double { order.indices.contains(place) ? order[place].durationSeconds ?? 200 : 0 }

    func load(_ tracks: [Track]) async throws -> [Track] {
        if delay > .zero { try await Task.sleep(for: delay) }
        return tracks
    }

    func play(_ tracks: [Track], from seconds: Double) async throws { (order, place, isPlaying, isRepeating, time) = (tracks, 0, true, false, seconds) }

    func lineUp(_ tracks: [Track], after song: Track) async throws -> [Track] {
        guard let there = order[place...].firstIndex(where: { $0.id == song.id }) else { return [] }
        order = order[...there] + tracks
        return tracks
    }

    func skip() async throws { isPlaying = true; go(to: place + 1) }
    func pause() { time = time; isPlaying = false; wait() }
    func resume() async throws { isPlaying = true; time = before }
    func stop() { (order, place, isPlaying, time) = ([], 0, false, 0) }
    func repeatSong(_ isOn: Bool) { isRepeating = isOn }
    func setPrivate(_ isPrivate: Bool) { self.isPrivate = isPrivate }

    /// What a button on the lock screen does, and the end of a song.
    func go(to place: Int) {
        let isThere = order.indices.contains(place)
        if isThere { self.place = place } else { isPlaying = false }
        time = isThere ? 0 : length
        onChange?()
    }
    func press(playing: Bool) { time = time; isPlaying = playing; wait(); onChange?() }

    private func wait() {
        end?.cancel()
        guard isPlaying else { return }
        end = Task { [weak self, left = max(0, length - before) / speed] in
            try? await Task.sleep(for: .seconds(left))
            guard let self, !Task.isCancelled else { return }
            go(to: isRepeating ? place : place + 1)
        }
    }
}
#endif
