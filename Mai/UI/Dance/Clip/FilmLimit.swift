import Foundation

/// A film can't go on for ever. It ends after half an hour, or earlier when the phone gets full, and what's there is kept.
struct FilmLimit {
    static let longest = 1800.0
    /// Enough to end the film properly.
    static let reserve = 700_000_000
    /// What a second of it takes at most. Saving it needs the same again.
    static let second = 2_100_000
    /// Free bytes, or nil if the phone won't say.
    var free: () -> Int? = { try? DanceFilm.folder.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity }

    private var began = 0.0, checked = 0.0

    init() {}
    init(free: @escaping () -> Int?) { self.free = free }

    /// Room for at least half a minute of it.
    var hasRoom: Bool { free().map { $0 > Self.reserve + 60 * Self.second } ?? true }

    mutating func start(at time: Double) { (began, checked) = (time, time) }

    mutating func isReached(at time: Double) -> Bool {
        if time - began >= Self.longest { return true }
        // Asking takes a moment, so not in every picture.
        guard time - checked > 3 else { return false }
        checked = time
        return free().map { $0 < Self.reserve + Int(time - began) * Self.second } ?? false
    }
}
