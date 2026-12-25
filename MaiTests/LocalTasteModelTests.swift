import Foundation
import XCTest
@testable import Mai

/// What hearts and early skips teach when songs are only known by title, artist, length and year.
@MainActor
final class LocalTasteModelTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_781_532_000) // 15 June 2026

    /// SplitMix64, so every run draws the same songs.
    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func roll() -> Double { Double(next() >> 11) / Double(1 << 53) }
    }

    // MARK: - A made-up listener

    /// Title, artist, album, seconds, year, discovery, days ago. Warm, long and old songs get hearts.
    private static let liked: [(String, String, String, Double, Int, Bool, Double)] = [
        ("Velvet Horizon (Acoustic Session)", "Cedar Quartet", "Warm Analog Tapes", 310, 1976, false, 0.4),
        ("Midnight Analog Groove", "Linden Trio", "Tape Echoes", 340, 1979, true, 1.0),
        ("Amber Nocturne (Piano Solo)", "Sora Ensemble", "Quiet Dusk", 365, 1974, false, 1.5),
        ("Dusk Tape Drift (Ambient)", "Marrow Collective", "Velvet Hours", 390, 1982, true, 2.2),
        ("Golden Horizon (Unplugged)", "Birch & Pine", "Acoustic Sessions", 295, 1978, false, 3.0),
        ("Warm Midnight Echo", "Harbor Quartet", "Analog Evening", 325, 1981, false, 3.8),
        ("Velvet Groove (Instrumental)", "Alder Trio", "Tape Studies", 350, 1975, true, 4.5),
        ("Still Water Nocturne (Acoustic)", "Kestrel Ensemble", "Dusk Tapes", 375, 1984, false, 5.1),
        ("Quiet Analog Sunrise", "Fennel Quartet", "Horizon Suite", 305, 1977, false, 6.0),
        ("Soft Tape Resonance (Ambient)", "Cypress Trio", "Midnight Session", 410, 1980, true, 7.2),
        ("Cedar Horizon (Piano)", "Rowan Ensemble", "Warm Echoes", 330, 1973, false, 8.4),
        ("Velvet Dusk (Acoustic)", "Orchard Quartet", "Analog Drift", 315, 1983, false, 9.5)
    ]
    /// Short and loud club edits get skipped.
    private static let skipped: [(String, String, String, Double, Int, Bool, Double)] = [
        ("Hyper Drop (Club Remix)", "Volt Kicker", "Mega VIP", 118, 2021, true, 0.3),
        ("Neon Riot (Sped Up)", "Pulse Breaker", "Nightcore Cuts", 105, 2020, false, 0.9),
        ("Laser Frenzy (VIP Remix)", "Static Dash", "Club Mashup", 126, 2022, true, 1.4),
        ("Turbo Crash (Bootleg)", "Glitch Surge", "Hyper Club", 112, 2019, false, 2.0),
        ("Flash Bang (Slowed Reverb)", "Amp Riot", "Viral Edits", 102, 2021, false, 2.8),
        ("Overdrive Bass (Club Remix)", "Chrome Blitz", "Drop Zone", 122, 2020, true, 3.5),
        ("Nitro Rush (Nightcore)", "Spark Viper", "Sped Cuts", 98, 2022, false, 4.2),
        ("Banger Alert (VIP Mashup)", "Kilo Smash", "Club Fever", 130, 2018, true, 5.0),
        ("Mega Drop (Rework)", "Laser Hype", "Festival VIP", 115, 2021, false, 6.1),
        ("Strobe Chaos (Club Remix)", "Hyper Fang", "Turbo Mixes", 124, 2019, false, 7.0),
        ("Siren Blast (Sped Up)", "Neon Crash", "Riot Beats", 108, 2022, true, 8.1),
        ("Zero Gravity (Bootleg Remix)", "Volt Rush", "Club Drops", 120, 2020, false, 9.2)
    ]

    /// By nobody the listener has heard. What they'd skip even starts a little ahead.
    private static let unheard: [(relevance: Double, songs: [(String, String, Double, Int, CandidateSource, Double)])] = [
        (0, [
            ("Turbo Strobe (Club Remix)", "Unseen Blitz Unit", 114, 2021, .core, 0.76),
            ("Hyper Riot (Sped Up)", "Unseen Dash Crew", 104, 2020, .discoveryTwoHop, 0.75),
            ("Laser Drop (VIP Bootleg)", "Unseen Surge DJ", 122, 2022, .discoveryBridge, 0.74),
            ("Neon Crash (Nightcore)", "Unseen Viper Pulse", 109, 2021, .core, 0.76),
            ("Mega Frenzy (Club Mashup)", "Unseen Chrome Amp", 125, 2019, .discoveryTwoHop, 0.75),
            ("Nitro Blast (Slowed Reverb)", "Unseen Static Bang", 101, 2022, .core, 0.74)
        ]),
        (1, [
            ("Paper Lanterns", "Unseen Harbor North", 215, 2004, .core, 0.72),
            ("Silver Railway", "Unseen Copper Bell", 225, 2008, .discoveryTwoHop, 0.71),
            ("Autumn Postcard", "Unseen Glass Compass", 200, 2011, .core, 0.72),
            ("Painted Bridges", "Unseen Stone Lantern", 230, 2006, .discoveryBridge, 0.70)
        ]),
        (2, [
            ("Warm Tape Horizon (Acoustic)", "Unseen Willow Quartet", 335, 1977, .core, 0.72),
            ("Velvet Nocturne (Piano)", "Unseen Elm Trio", 360, 1981, .discoveryTwoHop, 0.70),
            ("Midnight Groove Study (Ambient)", "Unseen Moss Ensemble", 380, 1975, .discoveryBridge, 0.69),
            ("Analog Dusk Session (Unplugged)", "Unseen Fern Collective", 300, 1980, .core, 0.71),
            ("Quiet Echoes at Dawn (Acoustic)", "Unseen Pebble Quartet", 345, 1978, .discoveryTwoHop, 0.68),
            ("Soft Horizon Drift (Instrumental)", "Unseen Brook Trio", 395, 1983, .core, 0.70)
        ])
    ]

    private func trained(onTitlesAlone: Bool = false) -> LocalTasteModel {
        var model = LocalTasteModel()
        for (i, pair) in zip(Self.liked, Self.skipped).enumerated() {
            for (song, kind) in [(pair.0, i % 3 == 2 ? ListeningSignalKind.completed : .loved), (pair.1, .earlySkip)] {
                let track = Track.sample(song.0, song.0, by: song.1, album: onTitlesAlone ? nil : song.2,
                                         seconds: onTitlesAlone ? nil : song.3, year: onTitlesAlone ? nil : song.4)
                model.learn(track: track, kind: kind, wasDiscovery: song.5, ageDays: song.6)
            }
        }
        return model
    }

    private func pool(titlesAlone: Bool = false) -> [(song: CandidateTrack, relevance: Double)] {
        Self.unheard.flatMap { relevance, songs in
            songs.map { title, artist, seconds, year, source, proximity in
                (CandidateTrack(track: .sample(title, title, by: artist, album: nil, seconds: titlesAlone ? nil : seconds, year: titlesAlone ? nil : year),
                                source: source, tasteProximity: proximity), relevance)
            }
        }
    }

    private func rank(_ songs: [CandidateTrack], _ model: LocalTasteModel) -> [Track] {
        var taste = TasteSnapshot.newcomer
        taste.localModel = model
        return DJCandidateRanker.rankAndMix(candidates: songs, context: .listening(taste: taste), reason: .autonomous, now: now).tracks
    }

    /// How good the order is: 1 when the best songs come first (NDCG).
    private func quality(_ tracks: [Track], _ relevance: [String: Double]) -> Double {
        func gain(_ values: [Double]) -> Double {
            values.enumerated().reduce(0) { $0 + (pow(2, $1.element) - 1) / log2(Double($1.offset + 2)) }
        }
        return gain(tracks.map { relevance[$0.id] ?? 0 }) / gain(Array(relevance.values.sorted(by: >).prefix(tracks.count)))
    }

    // MARK: - Tests

    func testTasteReachesSongsAndArtistsNobodyPlayedYet() {
        for (titlesAlone, least) in [(false, 0.90), (true, 0.85)] {
            let model = trained(onTitlesAlone: titlesAlone), songs = pool(titlesAlone: titlesAlone)
            XCTAssertTrue(songs.allSatisfy { LocalTasteModel().adjustment(for: $0.song) == 0 }, "Nothing learned, nothing changed")
            let good = songs.filter { $0.relevance == 2 }.map { model.adjustment(for: $0.song) }
            let bad = songs.filter { $0.relevance == 0 }.map { model.adjustment(for: $0.song) }
            let wins = good.reduce(0) { sum, score in sum + bad.count { $0 < score } }
            XCTAssertGreaterThanOrEqual(Double(wins) / Double(good.count * bad.count), least, "titles alone: \(titlesAlone)")
        }
        let songs = pool(), relevance = Dictionary(uniqueKeysWithValues: songs.map { ($0.song.track.id, $0.relevance) })
        XCTAssertGreaterThan(quality(rank(songs.map(\.song), trained()), relevance), quality(rank(songs.map(\.song), .init()), relevance) + 0.18)
    }

    func testStaysWithinItsBoundsWhateverTheSongs() {
        let song = Track.sample("a", "Analog Velvet Acoustic Session", by: "Cedar Quartet", album: "Tape Echoes", seconds: 320, year: 1978)
        for (kind, sign) in [(ListeningSignalKind.loved, 1.0), (.earlySkip, -1.0)] {
            var model = LocalTasteModel()
            for _ in 0..<200 { model.learn(track: song, kind: kind, wasDiscovery: true, ageDays: 0) }
            let score = sign * model.adjustment(for: CandidateTrack(track: song, source: .discoveryTwoHop))
            XCTAssertGreaterThan(score, 0.25)
            XCTAssertLessThanOrEqual(score, LocalTasteModel.maxAdjustment)
        }

        let odd = [Track.sample("1", "", by: "", seconds: .nan, year: 0), .sample("2", "   !!!  ", by: "Unknown", seconds: -40, year: 9999),
                   .sample("3", "Valid Song", by: "Valid Artist", seconds: .infinity, year: nil)]
        var model = LocalTasteModel()
        for song in odd { model.learn(track: song, kind: .loved, wasDiscovery: false, ageDays: 0) }
        for song in odd { XCTAssertLessThanOrEqual(abs(model.adjustment(for: CandidateTrack(track: song, source: .core))), LocalTasteModel.maxAdjustment) }

        for i in 0..<400 {
            model.learn(track: .sample("\(i)", "UniqueWord\(i) SecondToken\(i)", by: "UniqueArtist\(i)"), kind: i % 2 == 0 ? .loved : .earlySkip,
                        wasDiscovery: false, ageDays: 0.1)
        }
        XCTAssertLessThanOrEqual(model.storedFeatureCount, 1_024, "It may not grow with every song")
    }

    func testFirstSignalsMoveLittle() {
        let heard = Track.sample("a", "Velvet Horizon (Acoustic)", by: "Training Artist", seconds: 330, year: 1978)
        let similar = CandidateTrack(track: .sample("b", "Velvet Echoes (Acoustic)", by: "Different Unseen Artist", seconds: 325, year: 1979), source: .core)
        func after(_ kind: ListeningSignalKind) -> Double {
            var model = LocalTasteModel()
            model.learn(track: heard, kind: kind, wasDiscovery: false, ageDays: 0.1)
            return model.adjustment(for: similar)
        }
        XCTAssertLessThan(abs(after(.completed)), 0.015)
        XCTAssertGreaterThan(after(.loved), 0)
        XCTAssertLessThan(after(.loved), 0.04)
        XCTAssertGreaterThan(trained().adjustment(for: similar), max(0.08, after(.loved) * 3))
    }

    func testContradictionsCancelAndRecentSkipsBeatOldHearts() {
        let probe = CandidateTrack(track: .sample("probe", "Velvet Horizon (Acoustic)", by: "Unseen Maple Quartet", seconds: 330, year: 1978), source: .core)
        func model(_ plays: [(ListeningSignalKind, Double)]) -> Double {
            var model = LocalTasteModel()
            for (i, play) in plays.enumerated() {
                model.learn(track: .sample("\(i)", "Velvet Horizon \(i) (Acoustic)", by: "Artist \(i)", seconds: 330, year: 1978),
                            kind: play.0, wasDiscovery: false, ageDays: play.1)
            }
            return model.adjustment(for: probe)
        }
        let days = (0..<12).map { 0.5 + Double($0 / 2) * 0.5 }
        let agreed = model(days.map { (.loved, $0) }), mixed = model(days.enumerated().map { ($0.offset % 2 == 0 ? .loved : .earlySkip, $0.element) })
        XCTAssertGreaterThan(agreed, 0.12)
        XCTAssertLessThan(abs(mixed), min(0.06, agreed * 0.35))
        XCTAssertLessThan(model((0..<5).map { (.loved, 11 + Double($0) * 0.6) } + (0..<4).map { (.earlySkip, 0.1 + Double($0) * 0.2) }), -0.05)
    }

    func testDiscoveriesAreJudgedByDiscoveries() {
        let song = Track.sample("probe", "Paper Compass", by: "Unseen Neutral Band", album: nil, seconds: nil, year: nil)
        /// How much better a song does for being a discovery.
        func lift(found: ListeningSignalKind?, familiar: ListeningSignalKind) -> Double {
            var model = LocalTasteModel()
            for i in 0..<8 {
                for (kind, isFound) in [(found, true), (familiar, false)] {
                    guard let kind else { continue }
                    model.learn(track: .sample("\(isFound)\(i)", "Title\(isFound)\(i)", by: "Group\(isFound)\(i)", album: nil, seconds: nil, year: nil),
                                kind: kind, wasDiscovery: isFound, ageDays: Double(i) * 0.4)
                }
            }
            return model.adjustment(for: CandidateTrack(track: song, source: .discoveryTwoHop)) - model.adjustment(for: CandidateTrack(track: song, source: .core))
        }
        XCTAssertEqual(lift(found: nil, familiar: .loved), 0, "Hearing only familiar songs says nothing about new ones")
        XCTAssertGreaterThan(lift(found: .loved, familiar: .completed), 0.025)
        XCTAssertLessThan(lift(found: .earlySkip, familiar: .loved), -0.025)
    }

    /// Every title has these words, whether it got a heart or a skip. Only what differs says something.
    func testWordsOnBothSidesTeachNothing() {
        var model = LocalTasteModel()
        for i in 0..<16 {
            let isLiked = i % 2 == 0
            model.learn(track: .sample("\(i)", "Cobalt Lantern Harbor (\(isLiked ? "Acoustic" : "Remix"))", by: "Group \(i)", album: nil, seconds: nil, year: nil),
                        kind: isLiked ? .loved : .earlySkip, wasDiscovery: false, ageDays: Double(i / 2) * 0.3)
        }
        func push(_ title: String) -> Double {
            model.adjustment(for: CandidateTrack(track: .sample("new", title, by: "Somebody Else", album: nil, seconds: nil, year: nil), source: .core))
        }
        XCTAssertLessThan(abs(push("Cobalt Lantern Harbor")), 0.06)
        XCTAssertGreaterThan(push("Paper Compass (Acoustic)"), 0.06)
        XCTAssertLessThan(push("Paper Compass (Remix)"), -0.06)
    }

    func testAnIDTeachesNothing() {
        var model = LocalTasteModel()
        for i in 0..<16 { model.learn(track: .sample("\(i % 2)-\(i)", "Shared Song"), kind: i % 2 == 0 ? .loved : .earlySkip, wasDiscovery: false, ageDays: 1) }
        XCTAssertEqual(model.adjustment(for: CandidateTrack(track: .sample("0-0", "Shared Song"), source: .core)),
                       model.adjustment(for: CandidateTrack(track: .sample("1-1", "Shared Song"), source: .core)))
    }

    func testNoAmountOfTasteOverridesTheRules() {
        var model = trained()
        for i in 0..<10 {
            model.learn(track: .sample("\(i)", "Velvet Acoustic Tape \(i)", by: "Cedar Quartet", seconds: 330, year: 1978), kind: .loved, wasDiscovery: false, ageDays: 0.2)
        }
        func loved(_ id: String, by artist: String, year: Int = 1978) -> Track { .sample(id, "Velvet Horizon \(id) (Acoustic)", by: artist, seconds: 330, year: year) }
        let asked = CandidateTrack(track: .sample("asked", "Hyper Drop (Club Remix)", by: "Volt Kicker", seconds: 112, year: 2021),
                                   source: .core, tasteProximity: 0.8, isDirectRequest: true)
        XCTAssertLessThan(model.adjustment(for: asked), -0.12)

        var taste = TasteSnapshot.newcomer
        taste.localModel = model
        taste.bannedArtists = ["Banned Quartet"]
        taste.recentPlayedTrackDates = ["justPlayed": now.addingTimeInterval(-3600)]
        let songs = [asked, CandidateTrack(track: loved("banned", by: "Banned Quartet"), source: .core, tasteProximity: 0.95),
                     CandidateTrack(track: loved("justPlayed", by: "Cooldown Quartet"), source: .core, tasteProximity: 0.95),
                     CandidateTrack(track: loved("farOff", by: "Somebody", year: 2026), source: .freshRelease, tasteProximity: 0.12)]
            + (1...4).map { CandidateTrack(track: loved("cedar\($0)", by: "Cedar Quartet"), source: .core, tasteProximity: 0.85) }
            + (1...6).map { CandidateTrack(track: .sample("peer\($0)", "Evening Track \($0)", by: "Peer Artist \($0)", seconds: 220, year: 2010),
                                          source: $0 <= 3 ? .core : .discoveryTwoHop, tasteProximity: 0.72) }
        let set = DJCandidateRanker.rankAndMix(candidates: songs, context: .listening(taste: taste), reason: .autonomous,
                                               pinDirectRequestFirst: true, now: now).tracks
        XCTAssertEqual(set.count, 8)
        XCTAssertEqual(set.first?.id, "asked")
        XCTAssertTrue(Set(set.map(\.id)).isDisjoint(with: ["banned", "justPlayed", "farOff"]))
        XCTAssertLessThanOrEqual(set.count { $0.artist == "Cedar Quartet" }, 2)
        XCTAssertFalse(zip(set, set.dropFirst()).contains { $0.artist == $1.artist }, "Never the same artist twice in a row")
    }

    /// Half of the listeners like what the other half skips, and a fifth of what they do is random.
    func testRankingWithOnlyOnePredictiveCue() {
        let trials = 24
        for cue in ["edition", "era", "duration", "noSignal"] {
            var lift = 0.0
            for seed in 0..<trials {
                var dice = Dice(state: UInt64(101 + seed)), model = LocalTasteModel()
                var songs = [CandidateTrack](), relevance = [String: Double]()
                for i in 0..<80 {
                    let isRemix = dice.roll() < 0.5, isOlder = dice.roll() < 0.5, isShort = dice.roll() < 0.5, random = dice.roll() < 0.5
                    let signal = switch cue {
                    case "edition": isRemix
                    case "era": isOlder
                    case "duration": isShort
                    default: random
                    }
                    let preferred = signal == seed.isMultiple(of: 2)
                    let track = Track.sample("song\(i)", "Track\(i)" + (isRemix ? " (Remix)" : " (Acoustic)"), by: "Band\(i)", album: nil,
                                             seconds: (isShort ? 150 : 340) + 35 * dice.roll(), year: (isOlder ? 1980 : 2015) + Int(8 * dice.roll()))
                    let discovery = dice.roll() < 0.4
                    if i < 48 {
                        let flipped = dice.roll() < 0.2, positive: ListeningSignalKind = dice.roll() < 0.5 ? .loved : .completed
                        model.learn(track: track, kind: preferred != flipped ? positive : .earlySkip, wasDiscovery: discovery, ageDays: Double(48 - i) / 6)
                    } else {
                        songs.append(CandidateTrack(track: track, source: discovery ? .discoveryTwoHop : .core, tasteProximity: 0.62 + 0.16 * dice.roll()))
                        relevance[track.id] = preferred ? 1 : 0
                    }
                }
                songs.shuffle(using: &dice)
                lift += (quality(rank(songs, model), relevance) - quality(rank(songs, .init()), relevance)) / Double(trials)
            }
            if cue == "noSignal" { XCTAssertLessThan(abs(lift), 0.12) } else { XCTAssertGreaterThan(lift, 0.05, cue) }
        }
    }

    func testRelatedRadioExcludesCoversRemixesLongMixesAndBans() {
        let seed = Track.fixture(id: "seed", title: "Instant Crush (feat. Julian Casablancas)", artist: "Daft Punk")
        let hits: [Track] = [
            .fixture(id: "cover", title: "Instant Crush", artist: "Glaceo"),
            .fixture(id: "remix", title: "Instant Crush (Dance Remix)", artist: "Various"),
            .fixture(id: "ban", title: "Untitled", artist: "Air"),
            .fixture(id: "mix", title: "Full set", artist: "Another", duration: 7200),
            .fixture(id: "ok", title: "Dreams", artist: "Chair"),
            .fixture(id: "adjacent", title: "The Look", artist: "Metronomy")
        ]
        var taste = TasteSnapshot.newcomer
        taste.bannedArtists = ["Air"]
        let radio = LocalHeuristicAgent.radioTracks(after: seed, related: hits, context: .listening(to: seed, taste: taste))
        XCTAssertEqual(Set(radio.tracks.map(\.id)), ["ok", "adjacent"])
    }
}
