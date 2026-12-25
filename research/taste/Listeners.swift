import Foundation

// Synthetic, unreleased songs. The facts table has no access to outcomes.
struct Listeners {
    enum History: String, CaseIterable {
        case stable, situation, reversal, detour, random, passive, sparse, blend
    }

    struct Library: SongKnowledge {
        var entries = [String: SongFacts]()
        func facts(for track: Track) -> SongFacts? { entries[track.id] }
    }

    struct Play {
        let track: Track
        let kind: ListeningSignalKind
        let discovery: Bool
        let date: Date
        let context: MultimodalContext
    }

    struct Stream {
        var x: UInt64
        mutating func draw() -> Double {
            x &+= 0x9E3779B97F4A7C15
            var y = x
            y = (y ^ (y >> 30)) &* 0xBF58476D1CE4E5B9
            y = (y ^ (y >> 27)) &* 0x94D049BB133111EB
            return Double((y ^ (y >> 31)) >> 11) / 9_007_199_254_740_992
        }
    }

    let now = Date(timeIntervalSince1970: 1_798_761_600)
    var plays = [Play]()
    var library = Library()
    var candidates = [CandidateTrack]()
    var relevant = Set<String>()
    var moment = MultimodalContext.default

    init(seed: Int, history: History) {
        var training = Stream(x: UInt64(seed))
        var test = Stream(x: UInt64(seed) ^ 0x4850_DF91_B831_AB43)
        let count = history == .sparse ? 3 : 90
        let axis = seed % 3
        func context(_ b: Bool, missing: Bool) -> MultimodalContext {
            var c = MultimodalContext.default
            c.timeOfDayLabel = axis == 0 && !missing ? (b ? "morning" : "evening") : ""
            if axis == 1 && !missing { c.activity = b ? .running : .walking }
            if axis == 2 && !missing { c.audioRoute = b ? .headphones : .speaker }
            return c
        }
        func song(_ index: Int, _ stream: inout Stream) -> (Track, SongFacts?, Bool) {
            func label(_ name: String) -> SongFacts.Label {
                .init(name: name, weight: 0.65 + 0.35 * stream.draw(), source: .catalogue)
            }
            let a = stream.draw() < 0.5, b = stream.draw() < 0.5, c = stream.draw() < 0.5
            let d = stream.draw() < 0.5
            let other = stream.draw() < 0.5
            let genres = [label(a ? "soul" : "jazz"), label(d ? "pop" : "funk")]
            let facts = SongFacts(genres: genres, feels: [label(b ? "calm" : "playful")],
                                  sounds: [label(other ? "brass" : "piano")],
                                  pace: .init(value: c ? 0.22 : 0.78, source: .measured),
                                  energy: .init(value: stream.draw(), source: .measured))
            let wanted = [a, b, c].enumerated().filter { $0.element == (seed & (1 << $0.offset) != 0) }.count
            let blend = a == (seed & 1 == 0) && d == (seed & 2 == 0)
            let like = history == .blend ? blend : wanted >= 2
            let track = Track(id: "\(index)", uri: "", title: "Track \(index)", artist: "Group\(index)", album: nil,
                              durationSeconds: 100 + 260 * stream.draw(), provider: .youtubeMusic,
                              releaseYear: 1975 + Int(48 * stream.draw()))
            return (track, stream.draw() < 0.08 ? nil : facts, like)
        }

        for i in 0..<count {
            let (track, facts, like) = song(i, &training)
            let session = i / 6
            let other = session.isMultiple(of: 2)
            let flip = (history == .situation && other) || (history == .reversal && i < 72)
                || (history == .detour && i >= 86)
            let target = history == .random ? training.draw() < 0.5 : like != flip
            let positive = target != (training.draw() < 0.12)
            let passive = history == .passive || training.draw() < 0.25
            let kind: ListeningSignalKind = passive ? .completed : positive ? .loved : .earlySkip
            let ago = i < 72 ? 100_000 + (72 - i) * 7200 : (90 - i) * 240
            let c = context(other, missing: training.draw() < 0.15)
            plays.append(Play(track: track, kind: kind, discovery: training.draw() < 0.5,
                              date: now.addingTimeInterval(-Double(ago)), context: c))
            library.entries[track.id] = facts
        }
        let other = (seed / 3).isMultiple(of: 2)
        moment = context(other, missing: false)
        for j in 100..<140 {
            let (track, facts, like) = song(j, &test)
            library.entries[track.id] = facts
            if like != (history == .situation && other) { relevant.insert(track.id) }
            let source: CandidateSource = [.core, .discoveryTwoHop, .core, .freshRelease][j % 4]
            candidates.append(CandidateTrack(track: track, source: source, tasteProximity: 0.55 + 0.35 * test.draw()))
        }
        precondition(!relevant.isEmpty)
    }

    func rank(_ model: LocalTasteModel) -> RankedSetResult {
        var taste = TasteSnapshot(recentTracks: [], likedTracks: [], preferenceNotes: [], bannedArtists: [],
                                  recentlySkipped: [], recentlyLoved: [], recentlyCompleted: [])
        taste.localModel = model
        let context = DJContext(currentTrack: nil, recentQueueHistory: [], taste: taste, currentVibe: .sereneSky,
                                activeDirection: nil, timeOfDayLabel: moment.timeOfDayLabel, multimodal: moment)
        #if INCUMBENT
        return DJCandidateRanker.rankAndMix(candidates: candidates, context: context, reason: .autonomous, now: now)
        #else
        return DJCandidateRanker.rankAndMix(candidates: candidates, context: context, reason: .autonomous, now: now,
                                             knowledge: library)
        #endif
    }

    func score(_ result: RankedSetResult) -> Double {
        precondition(result.tracks.count == 8 && Set(result.tracks.map(\.artist)).count == 8)
        let weights = (2...9).map { 1 / log2(Double($0)) }
        let gain = zip(result.tracks, weights).reduce(0.0) { $0 + (relevant.contains($1.0.id) ? $1.1 : 0) }
        return gain / weights.prefix(min(relevant.count, 8)).reduce(0, +)
    }
}
