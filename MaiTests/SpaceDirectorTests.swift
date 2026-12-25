import simd
import UIKit
import XCTest
@testable import Mai

@MainActor
final class SpaceDirectorTests: XCTestCase {
    private func track(_ title: String, _ artist: String = "Somebody", cover: String? = nil) -> Track {
        Track(id: artist + title, uri: "", title: title, artist: artist, album: nil, durationSeconds: 200, provider: .youtubeMusic, artworkURL: cover.flatMap(URL.init(string:)))
    }
    private func nature(_ styles: String, title: String = "Song", year: Int? = nil, energy: Double? = nil, pace: Double? = nil, feels: Set<String> = [], sounds: Set<String> = []) -> SongNature {
        var song = SongNature()
        for style in SpaceAtlas.list(styles) { song.styles[StyleBook.index(style)!] = 1 }
        (song.title, song.year, song.energy, song.pace, song.feels, song.sounds) = (title, year, energy, pace, feels, sounds)
        return song
    }

    // MARK: - The table

    private let worlds: Set = ["supernova", "pulsar", "mirrorball", "midnight", "orrery", "aurora", "velvet", "eclipse", "boombox", "campfire", "twinsuns", "retrosun",
                               "bubblegum", "snowglobe", "fireworks", "whale", "rain", "powder", "arcade", "stardust"]

    func testTheTableHasNoTyposAndForgetsNobody() {
        var seen = Set<String>()
        for (world, styles) in SpaceAtlas.homes {
            XCTAssertTrue(worlds.contains(world), world)
            for style in SpaceAtlas.list(styles) {
                XCTAssertNotNil(StyleBook.index(style), "\(style) isn't in StyleData")
                XCTAssertTrue(seen.insert(style).inserted, "\(style) is there twice")
            }
        }
        for style in SpaceAtlas.list(SpaceAtlas.broad) { XCTAssertNotNil(StyleBook.index(style), style) }
        for (id, style) in StyleBook.all.enumerated() {
            let home = SpaceAtlas.home(of: id)
            XCTAssertEqual(home.values.reduce(0, +), 1, accuracy: 0.001, "\(style.name) lives nowhere")
        }
        for move in SpaceAtlas.moves {
            XCTAssertTrue(worlds.contains(move.to), move.to)
            for world in move.from.split(separator: " ") { XCTAssertTrue(worlds.contains(String(world)), "\(world)") }
        }
        for world in worlds where world != "stardust" {
            XCTAssertNotNil(SpaceAtlas.neighbours[world], world)
            XCTAssertNotNil(SpaceAtlas.takes[world], world)
            XCTAssertNotNil(SpaceAtlas.keys[world], world)
        }
    }

    func testPicksTheRightWorld() {
        let songs: [(SongNature, String)] = [
            (nature("grunge"), "supernova"), (nature("melodic techno"), "pulsar"), (nature("disco"), "mirrorball"), (nature("bebop"), "midnight"), (nature("opera"), "orrery"),
            (nature("lo-fi"), "aurora"), (nature("neo soul"), "velvet"), (nature("uk drill"), "eclipse"), (nature("boom bap"), "boombox"), (nature("bluegrass"), "campfire"),
            (nature("amapiano"), "twinsuns"), (nature("synthwave"), "retrosun"), (nature("k pop"), "bubblegum"), (nature("shoegaze"), "whale"), (nature("bollywood"), "powder"),
            (nature("chiptune"), "arcade"), (nature("ballad"), "rain"), (SongNature(), "stardust"),
            // What else is known about a song changes the picture.
            (nature("pop", year: 1985, energy: 0.8), "retrosun"), (nature("pop", year: 2015, energy: 0.6), "mirrorball"),
            (nature("pop", energy: 0.2, pace: 0.2, feels: ["wistful"], sounds: ["piano"]), "rain"), (nature("pop", energy: 0.2, feels: ["calm"], sounds: ["piano"]), "orrery"),
            (nature("ballad", energy: 0.3, feels: ["warm"]), "velvet"), (nature("rock", energy: 0.2), "campfire"), (nature("hard rock", year: 1986, energy: 0.9), "supernova"),
            (nature("disco", year: 1980), "mirrorball"),
            // Titles come first, but only when they mean it.
            (nature("pop", title: "Last Christmas (Remastered)", year: 1984), "snowglobe"), (nature("soul", title: "Santa Baby"), "snowglobe"), (nature("pop", title: "Happy New Year"), "fireworks"),
            (nature("rock", title: "Santa Monica"), "supernova"), (nature("country", title: "4th of July"), "campfire"), (nature("rock", title: "New Year’s Day"), "supernova"), (nature("rock", title: "Julia"), "supernova"),
            (nature("dance", title: "Bad Boy (Nightcore)"), "arcade")
        ]
        for (song, world) in songs { XCTAssertEqual(SpaceAtlas.world(for: song), world, "\(song.title) \(song.styles.keys.map { StyleBook.all[$0].name })") }
    }

    func testKnowsRealSongs() throws {
        try XCTSkipIf(SongLibrary.shared.count == 0)
        let songs = [("Smells Like Teen Spirit", "Nirvana", "supernova"), ("Take On Me", "a-ha", "retrosun"), ("Dancing Queen", "ABBA", "mirrorball"), ("So What", "Miles Davis", "midnight"),
                     ("Creep", "Radiohead", "whale"), ("Sandstorm", "Darude", "pulsar"), ("Despacito", "Luis Fonsi", "twinsuns"), ("HUMBLE.", "Kendrick Lamar", "eclipse"),
                     ("Juicy", "The Notorious B.I.G.", "boombox"), ("Hurt", "Johnny Cash", "campfire"), ("Someone Like You", "Adele", "rain"), ("Only Time", "Enya", "aurora"),
                     ("What’s Going On", "Marvin Gaye", "velvet"), ("A song nobody has ever heard of", "No such band at all", "stardust")]
        for (title, artist, world) in songs {
            let song = SpaceDirector.know(track(title, artist))
            XCTAssertEqual(SpaceAtlas.world(for: song), world, title)
            XCTAssertEqual(SpaceAtlas.world(for: SpaceDirector.know(track(title, artist))), world)
        }
    }

    func testAWorldThatIsntThereYetHasANeighbour() {
        let songs = ["shoegaze", "ballad", "bollywood", "chiptune", "grunge", "techno", "christmas"].map { nature($0) }
        XCTAssertEqual(SpaceAtlas.world(for: songs[3], among: ["retrosun", "stardust"]), "retrosun")
        for song in songs {
            for here in worlds { XCTAssertTrue([here, "stardust"].contains(SpaceAtlas.world(for: song, among: [here, "stardust"]))) }
            XCTAssertEqual(SpaceAtlas.world(for: song, among: worlds), SpaceAtlas.world(for: song))
        }
    }

    // MARK: - Colours

    private func cover(_ colours: [(SIMD3<Float>, Int)]) -> SpaceTint { SpaceTint(pixels: colours.flatMap { [SIMD3<Float>](repeating: SpaceTint.lab($0.0), count: $0.1) })! }
    private let red = SIMD3<Float>(0.55, 0.01, 0.01), blue = SIMD3<Float>(0.003, 0.03, 0.2), green = SIMD3<Float>(0.01, 0.1, 0.03), black = SIMD3<Float>(0.01, 0.01, 0.01), white = SIMD3<Float>(0.8, 0.8, 0.8)
    private func hues(_ lab: [SIMD3<Float>]) -> [Float] { [(1, 2), (1, 3), (2, 3)].map { abs(SpaceTint.way(lab[$0], lab[$1])) } }

    func testWorldsLeanTowardsACoverAndStayThemselves() {
        let covers = [cover([(red, 300), (black, 100)]), cover([(blue, 300), (SIMD3(0.2, 0.45, 0.8), 80)]), cover([(green, 300)]),
                      cover([(SIMD3(1, 0.006, 0.3), 100), (SIMD3(0, 0.78, 1), 100), (SIMD3(1, 0.83, 0), 100)]), cover([(black, 200), (white, 200)])]
        for world in SpaceWorld.all where world.id != "stardust" {
            let own = world.colours.map(SpaceTint.lab), share = SpaceAtlas.takes[world.id]!
            var most: Float = 0
            for tint in covers {
                let new = tint.dress(own, share: share)
                for (a, b) in zip(own, new) {
                    XCTAssertEqual(a.x, b.x, accuracy: 0.001, "\(world.id) keeps its light and its dark")
                    XCTAssertGreaterThanOrEqual(SpaceTint.chroma(b), SpaceTint.chroma(a) * 0.69, "never grey")
                }
                for (a, b) in zip(hues(own), hues(new)) { XCTAssertGreaterThan(b, a * 0.84, "\(world.id) keeps its hues apart") }
                XCTAssertLessThan(abs(SpaceTint.way(own[1], new[1])), 0.43 * share)
                XCTAssertTrue(new.map(SpaceTint.linear).allSatisfy { $0.min() >= 0 && $0.max() <= 1 })
                most = max(most, [1, 2, 3].map { simd_distance(own[$0], new[$0]) }.max()!)
            }
            // Of five very different covers, at least one has to show.
            XCTAssertGreaterThan(most, 0.012, world.id)
        }
    }

    // Stardust as its artist wants it: body is the dust, accent the arms, glow the heart.
    private func sky(_ colours: [(SIMD3<Float>, Int)]) -> [SIMD3<Float>] {
        let sky = cover(colours).dress(SpaceWorld.unknown.colours.map(SpaceTint.lab), wholly: true)
        XCTAssertTrue(zip(sky, sky.dropFirst()).allSatisfy { $0.x < $1.x }, "from its deep to its spark")
        XCTAssertTrue(sky.map(SpaceTint.linear).allSatisfy { $0.min() >= 0 && $0.max() <= 1 })
        return sky
    }
    private func off(_ lab: SIMD3<Float>, _ colour: SIMD3<Float>) -> Float { abs(SpaceTint.way(lab, SpaceTint.lab(colour))) }
    private let gold = SIMD3<Float>(1, 0.66, 0), lemon = SIMD3<Float>(1, 1, 0), orange = SIMD3<Float>(1, 0.2, 0.01), violet = SIMD3<Float>(0.14, 0.024, 0.7), mint = SIMD3<Float>(0.035, 0.63, 0.216)

    func testStardustPaintsItsArmsInTheOneColourOfACover() {
        for colour in [red, blue, green, gold, lemon, violet] {
            for sky in [sky([(colour, 300)]), sky([(colour, 250), (black, 150)])] {
                XCTAssertLessThan(off(sky[2], colour), 0.06, "the arms are the cover")
                XCTAssertGreaterThan(SpaceTint.chroma(sky[2]), 0.1)
                // Dust and heart come from right next to it, one from each side.
                for i in [1, 3] { XCTAssertEqual(off(sky[i], colour), 0.5, accuracy: 0.11) }
                XCTAssertGreaterThan(abs(SpaceTint.way(sky[1], sky[3])), colour == gold || colour == lemon ? 0 : 0.9)
            }
        }
        // Dim yellow is mud and dim green would make a lemon a lime, so both go to orange.
        for colour in [gold, lemon] { XCTAssertLessThan(SpaceTint.way(SpaceTint.lab(colour), sky([(colour, 300)])[1]), -0.4) }
    }

    func testStardustGivesUpToThreeColoursOfACoverAPlaceEach() {
        let two = sky([(blue, 200), (orange, 200)])
        XCTAssertLessThan(off(two[2], orange), 0.06, "the lighter one is the light")
        XCTAssertLessThan(off(two[1], blue), 0.06)
        let three = sky([(violet, 240), (orange, 100), (mint, 60)])
        for colour in [violet, orange, mint] { XCTAssertLessThan((1...3).map { off(three[$0], colour) }.min() ?? 9, 0.06, "nobody is left out") }
        // A small red title on a white cover is what people remember of it.
        XCTAssertLessThan(off(sky([(white, 380), (red, 20)])[2], red), 0.08)
    }

    func testDarkCoversGetLightAndKeepTheirColour() {
        let dark = SIMD3<Float>(0.023, 0.002, 0.0025), night = SIMD3<Float>(0.003, 0.006, 0.03)
        for colour in [dark, night] {
            let sky = sky([(colour, 400)])
            XCTAssertLessThan(off(sky[2], colour), 0.06)
            XCTAssertGreaterThanOrEqual(sky[2].x, 0.64)
            XCTAssertGreaterThan(SpaceTint.chroma(sky[2]), 0.12, "red, not a dusty pink")
        }
    }

    func testPaleCoversStayPale() {
        let pink = SIMD3<Float>(0.94, 0.67, 0.70), sky = sky([(pink, 300), (SIMD3(0.98, 0.9, 0.86), 100)])
        XCTAssertLessThan(off(sky[2], pink), 0.1)
        XCTAssertTrue((0.03...0.07).contains(SpaceTint.chroma(sky[2])), "\(SpaceTint.chroma(sky[2]))")
        XCTAssertGreaterThan(sky[2].x, 0.8)
    }

    func testBlackAndWhiteCoversShimmerLikeAPearl() {
        let own = SpaceWorld.unknown.colours.map(SpaceTint.lab)
        for list in [[(black, 200), (white, 200)], [(black, 400)], [(white, 400)], [(SIMD3<Float>(0.96, 0.92, 0.85), 400)], [(SIMD3<Float>(0.0024, 0.0024, 0.0037), 400)]] {
            let sky = sky(list)
            for i in 0..<5 {
                XCTAssertLessThan(SpaceTint.chroma(sky[i]), 0.05, "no colour of its own")
                XCTAssertGreaterThan(SpaceTint.chroma(sky[i]), SpaceTint.chroma(own[i]) * 0.15, "and not dead either")
                XCTAssertEqual(sky[i].x, own[i].x, accuracy: 0.001)
            }
        }
    }

    func testTheKeyStillTurnsTheColoursOfACover() async throws {
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).image { UIColor(red: 0.8, green: 0.08, blue: 0.1, alpha: 1).setFill(); $0.fill(CGRect(x: 0, y: 0, width: 64, height: 64)) }
        let director = SpaceDirector(look: { _ in SongNature() }, cover: { _ in picture }), stage = Stage(director)
        stage.song = SpaceSong(track("Nobody knows it", cover: "https://example.com/cover.jpg"))
        stage.run(0.1)
        XCTAssertEqual(director.world.id, "stardust")
        for _ in 0..<100 where off(stage.colours[2], red) > 0.1 { try await Task.sleep(for: .milliseconds(10)); stage.run(0.1) }
        director.isHome = false
        XCTAssertLessThan(off(stage.colours[2], red), 0.1, "the arms are red")
        let before = stage.colours
        stage.run(20)
        let turns = (1...3).map { SpaceTint.way(before[$0], stage.colours[$0]) }
        XCTAssertGreaterThan(abs(turns[1]), 0.2)
        for turn in turns { XCTAssertEqual(turn, turns[1], accuracy: 0.06, "all together") }
    }

    func testTheKeyMovesOnEveryEightBarsAndADropPushesIt() {
        for seed in [Float(0.1), 0.4, 0.77] {
            var key = SpaceKey(seed: seed), was: Float = 0, stops = [Float](), step: Float = 0
            for i in 0..<(32 * 12 * 30) {
                let beats = Double(i) / 30
                key.advance(to: beats, isDrop: false)
                step = max(step, abs(key.angle - was))
                was = key.angle
                if beats.truncatingRemainder(dividingBy: 32) == 16 { stops.append(key.angle) }
            }
            for (a, b) in zip(stops, stops.dropFirst()) { XCTAssertTrue((14.9...25.1).contains(abs(b - a) * 180 / .pi), "\(abs(b - a) * 180 / .pi)") }
            XCTAssertTrue(stops.allSatisfy { abs($0) <= SpaceKey.most })
            XCTAssertLessThan(step, 0.01, "softly")

            let before = key.angle, now = 32.0 * 12
            key.advance(to: now, isDrop: true)
            for i in 1...30 { key.advance(to: now + Double(i) / 30, isDrop: false) }
            let after = key.angle
            XCTAssertGreaterThan(abs(after - before) * 180 / .pi, 24)
            XCTAssertLessThanOrEqual(abs(after), SpaceKey.most + 0.001)
            for i in 1...600 { key.advance(to: now + 1 + Double(i) / 20, isDrop: false) }
            XCTAssertEqual(key.angle, after, accuracy: 0.001, "stays in the new key")
        }
    }

    func testColoursTurnTogetherAndEnergyMakesThemRicher() {
        let stage = stage(), look = SpaceWorld.named("mirrorball")!
        stage.song = SpaceSong(track("One", "Disco"))
        stage.director.isHome = false
        stage.run(3)
        XCTAssertEqual(stage.director.world, look)
        let before = stage.colours
        stage.run(20)
        let after = stage.colours
        let turns = (0..<4).map { SpaceTint.way(before[$0], after[$0]) }
        XCTAssertGreaterThan(abs(turns[1]), 0.12)
        // Colours at the edge of what a screen can show turn paler, never into another hue.
        for turn in turns { XCTAssertEqual(turn, turns[1], accuracy: 0.05) }
        XCTAssertGreaterThan(stage.director.score.energy, 0)
    }

    func testReadsAPicture() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 200)).image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
            UIColor(red: 0.85, green: 0.05, blue: 0.1, alpha: 1).setFill(); context.fill(CGRect(x: 60, y: 40, width: 70, height: 130))
        }
        let tint = try XCTUnwrap(SpaceTint(image.cgImage!))
        XCTAssertGreaterThan(tint.dots[0].lab.y, 0.12, "the red dress, not the white wall")
        XCTAssertEqual(tint, SpaceTint(image.cgImage!))
    }

    // MARK: - From one world to the next

    /// Ten beats every five seconds, sixty pictures a second.
    private final class Stage {
        let director: SpaceDirector
        var time = 100.0, song = SpaceSong(nil), hasBeat = true
        init(_ director: SpaceDirector) { self.director = director }
        @MainActor func run(_ seconds: Double, _ see: (Stage) -> Void = { _ in }) {
            for _ in 0..<Int((seconds * 60).rounded()) {
                time += 1.0 / 60
                director.hear(song, levels: SIMD3(0.5, 0.4, 0.4), beats: time * 2, tempo: 2, dance: 0.3, at: time, hasBeat: hasBeat)
                see(self)
            }
        }
        @MainActor var colours: [SIMD3<Float>] { let list = frame().colours; return (0..<5).map { SpaceTint.lab(list[$0].xyz) } }
        @MainActor func frame(next: Bool = false) -> SpaceFrame { var frame = SpaceFrame(); director.fill(&frame, next: next, at: time); return frame }
    }

    private func stage(isCalm: Bool = false, cover: UIImage? = nil) -> Stage {
        let look: @MainActor (Track) -> SongNature = { [self] track in
            var song = nature(["Rock": "hard rock", "Techno": "techno", "Jazz": "bebop", "Folk": "bluegrass"][track.artist] ?? "disco", title: track.title)
            song.artist = track.artist
            return song
        }
        return Stage(SpaceDirector(isCalm: isCalm, look: look, cover: { _ in cover }))
    }

    func testTheFirstSongIsThereAtOnce() {
        let stage = stage()
        stage.song = SpaceSong(track("One", "Rock"))
        stage.run(1)
        XCTAssertEqual(stage.director.world.id, "supernova")
        XCTAssertEqual(stage.frame().veil.x, 0)
        XCTAssertEqual(stage.frame().time.x, 0)
        stage.director.isHome = false
        var was: Float = 0
        stage.run(2.7) { stage in
            let veil = stage.frame().veil.x
            XCTAssertGreaterThanOrEqual(veil, was)
            XCTAssertNil(stage.director.next)
            was = veil
        }
        XCTAssertEqual(was, 1)
        XCTAssertEqual(stage.frame().time.x, 2.7, accuracy: 0.05)
    }

    private func flying(_ artist: String = "Rock") -> Stage {
        let stage = stage()
        stage.song = SpaceSong(track("One", artist))
        stage.director.isHome = false
        stage.run(4.25)
        return stage
    }

    func testANewSongOpensOnTheBar() {
        let stage = flying()
        stage.song = SpaceSong(track("Two", "Jazz"))
        var began: Double?, ended: Double?, opened: Float?, was: Float = 0
        stage.run(7) { stage in
            if let next = stage.director.next {
                if began == nil { began = stage.time }
                XCTAssertGreaterThanOrEqual(next.through, was)
                XCTAssertLessThan(next.through - was, 0.02)
                XCTAssertEqual(next.world.id, "midnight")
                XCTAssertEqual(stage.director.flight?.kind, .passage)
                if next.through >= 0.4, opened == nil { opened = stage.frame().beat.z }
                was = next.through
            } else if began != nil, ended == nil { ended = stage.time }
        }
        let off = opened ?? 0.5
        XCTAssertLessThan(min(off, 1 - off), 0.02, "the opening is on the one")
        XCTAssertEqual(ended! - began!, 2.5, accuracy: 0.05)
        XCTAssertEqual(stage.director.world.id, "midnight")
        XCTAssertNil(stage.director.flight)
    }

    /// The next song may come before its world has been loaded. The old one goes on until then.
    func testNobodyFliesIntoAWorldThatIsntThere() {
        let stage = flying()
        stage.director.isReady = { $0.id != "midnight" }
        stage.song = SpaceSong(track("Two", "Jazz"))
        stage.run(8) { XCTAssertNil($0.director.next); XCTAssertEqual($0.frame().veil.x, 1) }
        XCTAssertEqual(stage.director.world.id, "supernova")
        XCTAssertEqual(stage.director.goal.id, "midnight", "so it can be loaded first")
        stage.director.isReady = { _ in true }
        stage.run(6)
        XCTAssertEqual(stage.director.world.id, "midnight")
        XCTAssertEqual(stage.frame().veil.x, 1)
    }

    func testWithoutABeatItFliesAtOnce() {
        let stage = flying()
        stage.song = SpaceSong(track("Two", "Jazz"))
        stage.hasBeat = false
        stage.run(0.1)
        XCTAssertNotNil(stage.director.next)
        stage.run(2.4)
        XCTAssertNotNil(stage.director.next)
        stage.run(0.2)
        XCTAssertNil(stage.director.next)
        XCTAssertEqual(stage.director.world.id, "midnight")
    }

    func testTheOldWorldsTimeGoesOnAndTheNewOneBegins() {
        let stage = flying()
        stage.song = SpaceSong(track("Two", "Jazz"))
        while stage.director.next == nil { stage.run(1.0 / 60) }
        XCTAssertGreaterThan(stage.frame().time.y, 4)
        XCTAssertLessThan(stage.frame(next: true).time.y, 0.05)
        stage.run(1)
        XCTAssertEqual(stage.frame(next: true).time.y, 1, accuracy: 0.05)
        XCTAssertGreaterThan(stage.frame().time.y, 5)
    }

    func testOneFlightAtATime() {
        let stage = stage()
        stage.song = SpaceSong(track("One", "Rock"))
        stage.director.isHome = false
        stage.run(1)
        XCTAssertEqual(stage.director.flight?.kind, .liftOff)
        stage.song = SpaceSong(track("Two", "Jazz"))
        stage.run(1)
        XCTAssertNil(stage.director.next)
        while stage.director.next == nil { stage.run(1.0 / 60) }
        stage.run(0.5)
        // Home from the middle of a passage: that one ends first, then they land.
        stage.director.isHome = true
        var kinds = [SpaceDirector.Flight]()
        stage.run(5) { stage in if let kind = stage.director.flight?.kind, kinds.last != kind { kinds.append(kind) } }
        XCTAssertEqual(kinds, [.passage, .landing])
        XCTAssertEqual(stage.frame().veil.x, 0)
    }

    func testTurningRoundHalfwayUpIsTheSameFlight() {
        let stage = stage()
        stage.song = SpaceSong(track("One", "Rock"))
        stage.director.isHome = false
        stage.run(1)
        stage.director.isHome = true
        var was = stage.director.flight?.through ?? 0
        stage.run(1.1) { stage in
            guard let flight = stage.director.flight else { return }
            XCTAssertEqual(flight.kind, .liftOff)
            XCTAssertLessThan(flight.through, was)
            was = flight.through
        }
        XCTAssertNil(stage.director.flight)
    }

    func testTheSameKindOfSongFliesAgain() {
        let stage = flying()
        let seed = stage.frame().time.w
        stage.song = SpaceSong(track("Two", "Rock"))
        while stage.director.next == nil { stage.run(1.0 / 60) }
        XCTAssertEqual(stage.director.next?.world.id, "supernova")
        XCTAssertEqual(stage.frame().time.w, seed)
        XCTAssertNotEqual(stage.frame(next: true).time.w, seed)
        stage.run(2.6)
        XCTAssertNil(stage.director.next)
        XCTAssertNotEqual(stage.frame().time.w, seed)
    }

    func testSkippingQuicklyEndsWithTheLastSong() {
        let stage = flying()
        var was: Float?, worlds = [String]()
        for (i, artist) in ["Jazz", "Techno", "Folk", "Jazz", "Techno"].enumerated() {
            stage.song = SpaceSong(track("\(i)", artist))
            stage.run(i % 2 == 0 ? 0.7 : 1.6) { stage in
                let through = stage.director.next?.through
                if let through, let was { XCTAssertLessThan(abs(through - was), 0.06, "nothing jumps") }
                if through == nil, let was { XCTAssertTrue(was > 0.93 || was < 0.07) }
                was = through
                if worlds.last != stage.director.world.id { worlds.append(stage.director.world.id) }
            }
        }
        stage.run(8)
        XCTAssertEqual(stage.director.world.id, "pulsar")
        XCTAssertNil(stage.director.next)
    }

    func testAChosenWorldStaysUntilTheSongMayDecideAgain() throws {
        let stage = flying(), velvet = try XCTUnwrap(SpaceWorld.named("velvet"))
        stage.director.choose(velvet)
        stage.run(0.6)
        XCTAssertEqual(stage.director.next?.world, velvet, "on one of the next beats")
        stage.run(3)
        stage.song = SpaceSong(track("Two", "Jazz"))
        stage.run(8)
        XCTAssertEqual(stage.director.world, velvet)
        XCTAssertEqual(stage.director.suggested.id, "midnight")
        stage.director.choose(nil)
        stage.run(4)
        XCTAssertEqual(stage.director.world.id, "midnight")
    }

    func testChangingTheirMindTurnsRound() throws {
        let stage = flying()
        stage.director.choose(SpaceWorld.named("velvet"))
        while stage.director.next == nil { stage.run(1.0 / 60) }
        stage.run(0.8)
        stage.director.choose(nil)
        stage.run(2)
        XCTAssertNil(stage.director.next)
        XCTAssertEqual(stage.director.world.id, "supernova")
    }

    func testWorldsFollowTheHand() throws {
        let stage = flying(), a = stage.director.world, b = try XCTUnwrap(SpaceWorld.named("velvet"))
        for share in stride(from: Float(0), through: 0.8, by: 0.05) {
            stage.director.hold(a, b, through: share)
            stage.run(1.0 / 60)
            XCTAssertEqual(stage.director.next?.through ?? -1, share, accuracy: 0.0001)
            XCTAssertEqual(stage.frame().veil.x, 1, accuracy: 0.001)
        }
        stage.director.choose(b)
        stage.run(1.0 / 60)
        XCTAssertEqual(stage.director.next?.through ?? -1, 0.8, accuracy: 0.03, "goes on from there")
        stage.run(1.5)
        XCTAssertEqual(stage.director.world, b)
        for share in [Float(0.1), 0.5, 0.9] {
            stage.director.hold(b, nil, through: share)
            stage.run(1.0 / 60)
            XCTAssertEqual(stage.frame().veil.x, 1 - share, accuracy: 0.001)
            XCTAssertNil(stage.director.next)
        }
        stage.director.isHome = true
        stage.run(3)
        XCTAssertEqual(stage.frame().veil.x, 0)
    }

    func testLettingGoOfASwipeFromTheRoomLiftsOff() throws {
        let stage = stage(), velvet = try XCTUnwrap(SpaceWorld.named("velvet"))
        stage.song = SpaceSong(track("One", "Rock"))
        stage.run(1)
        stage.director.hold(nil, velvet, through: 0.4)
        stage.run(0.5)
        XCTAssertEqual(stage.director.veil, 0.4, accuracy: 0.001)
        XCTAssertEqual(stage.director.world, velvet)
        // In this order, as the picker does it.
        stage.director.isHome = false
        stage.director.choose(velvet)
        var was = stage.director.veil
        stage.run(2.6) { stage in
            XCTAssertGreaterThanOrEqual(stage.director.veil, was)
            XCTAssertEqual(stage.director.world, velvet)
            was = stage.director.veil
        }
        XCTAssertEqual(was, 1)
        XCTAssertNil(stage.director.next)
    }

    func testACoverThatComesLateFadesIn() async throws {
        let red = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).image { UIColor.red.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 64, height: 64)) }
        let stage = stage(cover: red)
        stage.song = SpaceSong(track("One", "Techno", cover: "https://example.com/cover.jpg"))
        stage.director.isHome = false
        stage.run(0.1)
        let own = SpaceWorld.named("pulsar")!.colours[1]
        XCTAssertLessThan(abs(SpaceTint.way(stage.colours[1], SpaceTint.lab(own))), 0.02)
        var step: Float = 0
        let first = stage.frame().colours[1].xyz
        for _ in 0..<60 {
            // The cover arrives while this waits, so that belongs to the step.
            let was = stage.frame().colours[1].xyz
            try await Task.sleep(for: .milliseconds(10))
            stage.run(0.05)
            step = max(step, simd_distance(stage.frame().colours[1].xyz, was))
        }
        XCTAssertLessThan(step, simd_distance(stage.frame().colours[1].xyz, first) * 0.4, "slowly, and never all at once")
        XCTAssertGreaterThan(abs(SpaceTint.way(stage.colours[1], SpaceTint.lab(own))), 0.05)
    }

    /// Somebody skips while a cover is still on its way, or after it has come. Either way it belongs to the song before.
    func testNoSongWearsTheCoverOfTheOneBefore() async throws {
        let red = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).image { UIColor.red.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 64, height: 64)) }
        /// The colours of a second song that has no cover, when the first one had one that takes this long. Nil: it had none either.
        func second(coverTakes seconds: Double?) async throws -> [SIMD3<Float>] {
            let stage = Stage(SpaceDirector(look: { [self] _ in nature("techno") }, cover: { _ in
                await withCheckedContinuation { done in DispatchQueue.main.asyncAfter(deadline: .now() + (seconds ?? 0)) { done.resume() } }
                return red
            }))
            stage.song = SpaceSong(track("One", "Techno", cover: seconds.map { _ in "https://example.com/cover.jpg" }))
            stage.director.isHome = false
            stage.run(4.25)
            if seconds == 0 { for _ in 0..<30 { try await Task.sleep(for: .milliseconds(10)) } }
            stage.song = SpaceSong(track("Two", "Techno"))
            stage.run(0.1)
            if seconds != 0 { for _ in 0..<40 { try await Task.sleep(for: .milliseconds(10)) } }
            stage.run(6)
            XCTAssertNil(stage.director.next)
            return stage.colours
        }
        let own = try await second(coverTakes: nil)
        for seconds in [0, 0.15] {
            let worn = try await second(coverTakes: seconds)
            for (a, b) in zip(worn, own) { XCTAssertLessThan(simd_distance(a, b), 0.002, "a cover that took \(seconds) s") }
        }
    }

    func testClocksOnlyStartAgainInAnotherScene() {
        let stage = flying()
        var was = stage.frame().time.x
        // Eighteen minutes, in larger steps.
        for _ in 0..<(18 * 60 * 10) {
            stage.time += 0.1
            stage.director.hear(stage.song, levels: nil, beats: stage.time * 2, tempo: 2, dance: 0, at: stage.time)
            let now = stage.frame().time.x
            XCTAssertGreaterThanOrEqual(now, was)
            was = now
        }
        XCTAssertGreaterThan(was, 1024)
        stage.song = SpaceSong(track("Two", "Jazz"))
        while stage.director.next == nil { stage.run(1.0 / 60) }
        stage.run(0.5)
        XCTAssertGreaterThan(stage.frame().time.x, 1024)
        XCTAssertLessThan(stage.frame(next: true).time.x, 3)
        let phases = (stage.frame().beat, stage.frame(next: true).beat)
        XCTAssertEqual(phases.0.x, phases.1.x, accuracy: 0.001)
        XCTAssertEqual(phases.1.y.truncatingRemainder(dividingBy: 1), phases.1.x, accuracy: 0.001)
    }

    func testTellsAWorldHowLongAgoTheDropWas() {
        let stage = flying()
        XCTAssertEqual(stage.frame().head.w, 999)
        // Four quiet seconds, then all of the bass.
        for i in 0..<900 {
            stage.time += 1.0 / 60
            let isIn = i >= 360, kick = Float(exp(-(stage.time * 2).truncatingRemainder(dividingBy: 1) * 6))
            stage.director.hear(stage.song, levels: isIn ? SIMD3(0.4 + 0.6 * kick, 0.7, 0.7) : SIMD3(0.15, 0.3, 0.2), beats: stage.time * 2, tempo: 2, dance: 0.3, at: stage.time)
        }
        let frame = stage.frame()
        XCTAssertEqual(frame.mood.z, 0)
        XCTAssertEqual(frame.head.w, 18, accuracy: 0.3, "nine seconds at two beats a second")
        // The next song hasn't had one, while the old world remembers its own.
        stage.song = SpaceSong(track("Two", "Jazz"))
        while stage.director.next == nil { stage.run(1.0 / 60) }
        XCTAssertGreaterThan(stage.frame().head.w, 18)
        XCTAssertLessThan(stage.frame().head.w, 40)
        XCTAssertEqual(stage.frame(next: true).head.w, 999)
    }

    func testReduceMotionStandsStill() {
        let stage = stage(isCalm: true)
        stage.song = SpaceSong(track("One", "Techno"))
        stage.director.isHome = false
        stage.run(4)
        let before = stage.frame()
        stage.run(4)
        let after = stage.frame()
        XCTAssertEqual(before.beat, after.beat)
        let early = stage.colours
        stage.run(30)
        XCTAssertLessThan(abs(SpaceTint.way(early[2], stage.colours[2])), 0.01, "the key stands still")
        XCTAssertLessThan(after.time.x - before.time.x, 0.6)
        XCTAssertLessThan(after.time.z - before.time.z, 0.4)
        XCTAssertGreaterThan(after.sound.w, 0)
    }

    func testWithReduceMotionADropMovesNothing() {
        let stage = stage(isCalm: true)
        stage.song = SpaceSong(track("One", "Techno"))
        stage.director.isHome = false
        func play(_ seconds: Double, isIn: Bool, _ see: (SpaceFrame) -> Void = { _ in }) {
            for _ in 0..<Int(seconds * 60) {
                stage.time += 1.0 / 60
                let kick = Float(exp(-(stage.time * 2).truncatingRemainder(dividingBy: 1) * 6))
                stage.director.hear(stage.song, levels: isIn ? SIMD3(0.4 + 0.6 * kick, 0.7, 0.7) : SIMD3(0.15, 0.3, 0.2), beats: stage.time * 2, tempo: 2, dance: 0.3, at: stage.time)
                see(stage.frame())
            }
        }
        play(6, isIn: false)
        let before = stage.frame(), hue = stage.colours[2]
        play(3, isIn: true) { XCTAssertEqual($0.beat, before.beat); XCTAssertEqual($0.mood.z, 0, "no drop") }
        XCTAssertLessThan(abs(SpaceTint.way(hue, stage.colours[2])), 0.01, "and no new key")
        XCTAssertGreaterThan(stage.frame().sound.w, before.sound.w, "but it still breathes with the song")
    }
}

private extension SIMD4<Float> { var xyz: SIMD3<Float> { SIMD3(x, y, z) } }
