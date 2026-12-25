import Foundation

/// Only what belongs to this play request. No second listening history.
struct MixHistory: Sendable {
    var provider: MusicProviderKind
    var plays: [RecallPlay] = []
    var artists: [String] = []
    var styles: [String] = []
    var following: Track?
    var danish = Locale.preferredLanguages.first?.hasPrefix("da") == true
    var turn = Int.random(in: 0..<1_000_000)
}

struct PersonalMix: Sendable {
    enum Reason: Equatable, Sendable {
        case heart, played, requested
        case artist(String), related(String), follows(String), preference(String), time(String), first(String)

        var line: String {
            switch self {
            case .heart: "One you love."
            case .played: "You’ve played this one before."
            case .requested: "You’ve asked for this one before."
            case .artist(let name): "A little more from \(name)."
            case .related(let song): "Something close to “\(song)”."
            case .follows(let name): "Staying close to \(name)."
            case .preference(let style): "Some \(style) for you."
            case .time("late night"): "You often play this artist late at night."
            case .time("midday"): "You often play this artist around noon."
            case .time(let time): "You often play this artist in the \(time)."
            case .first: "Let’s start here."
            }
        }
    }

    struct Pick: Sendable {
        let song: Track
        let reason: Reason
        let discovery: Bool
    }

    let picks: [Pick]
    let late: Bool

    var plan: DJPlan {
        var plan = DJPlan(tracks: picks.map(\.song), spokenIntro: picks.first?.reason.line,
                          mood: .golden, updatedDirection: nil,
                          discoveryTrackIDs: Set(picks.filter(\.discovery).map(\.song.id)))
        plan.isLate = late
        return plan
    }

    /// Optional context must not turn a library outage into a playback outage.
    static func load<Value: Sendable>(within budget: Duration,
                                      _ read: @escaping @Sendable () async -> Value?) async -> Value? {
        let (values, sink) = AsyncStream<Value>.makeStream()
        let worker = Task {
            if let value = await read() { sink.yield(value) }
            sink.finish()
        }
        let timer = Task {
            try? await Task.sleep(for: budget)
            sink.finish()
        }
        defer {
            worker.cancel()
            timer.cancel()
            sink.finish()
        }
        for await value in values { return value }
        return nil
    }

    static func make(_ reason: SetPlanReason, context: DJContext, tools: DJTools,
                     history: MixHistory) async throws -> PersonalMix {
        try Task.checkCancellation()
        let start = ContinuousClock.now
        let taste = MixTaste(context, reason: reason, history: history)
        let requests = taste.sources()
        let limit = start.advanced(by: taste.hasOpener ? .milliseconds(750) : .milliseconds(3150))
        let replies = await collect(requests, tools: tools, until: limit)
        try Task.checkCancellation()
        let picks = taste.sequence(replies)
        try Task.checkCancellation()
        let incomplete = replies.count < requests.count || replies.contains { $0.1.isEmpty }
        return PersonalMix(picks: picks, late: incomplete && picks.count < context.songCount)
    }

    enum Source: Sendable {
        case artist(String)
        case radio(Track)
        case list(String)
        case standard(String, artist: String)

        func songs(_ tools: DJTools) async throws -> [Track] {
            switch self {
            case .artist(let artist), .standard(_, let artist): try await tools.searchCatalog(artist, 15)
            case .radio(let recording): try await tools.fetchRelated(recording, 20)
            case .list(let name): try await tools.searchPlaylists(name, 15)
            }
        }
    }

    // A provider can ignore cancellation. Closing the stream releases the caller
    // even then. The last few answers only get a short grace period.
    private static func collect(_ requests: [Source], tools: DJTools,
                                until deadline: ContinuousClock.Instant) async -> [(Source, [Track])] {
        guard !requests.isEmpty else { return [] }
        let (events, sink) = AsyncStream<(Int, [Track])>.makeStream()
        let jobs = requests.enumerated().map { index, source in
            Task {
                let hits = (try? await source.songs(tools)) ?? []
                sink.yield((index, hits))
            }
        }
        let timer = Task {
            try? await Task.sleep(until: deadline, clock: .continuous)
            sink.finish()
        }
        var grace: Task<Void, Never>?
        defer {
            sink.finish()
            timer.cancel()
            grace?.cancel()
            for job in jobs { job.cancel() }
        }
        var replies = [(Int, [Track])]()
        for await reply in events {
            replies.append(reply)
            if replies.count == requests.count { break }
            if grace == nil, !reply.1.isEmpty {
                grace = Task {
                    try? await Task.sleep(for: .milliseconds(380))
                    sink.finish()
                }
            }
        }
        return replies.sorted { $0.0 < $1.0 }.map { (requests[$0.0], $0.1) }
    }
}
