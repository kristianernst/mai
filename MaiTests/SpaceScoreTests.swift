import simd
import XCTest
@testable import Mai

/// A song on paper: what the meter would say, 40 times a second, and where the drops really are.
struct PaperSong {
    struct Part { var bars: Double, kick: Float, bass: Float, mid: Float, hat: Float; var isDrop = false, stop = 0.0, isSparse = false }
    var bpm: Double, parts: [Part]
    var gain: Float = 1
    var length: Double { parts.reduce(0) { $0 + $1.bars } * 240 / bpm }
    var drops: [Double] {
        var at = 0.0
        return parts.reduce(into: []) { found, part in if part.isDrop { found.append(at) }; at += part.bars * 240 / bpm }
    }

    func levels(at time: Double, noise: inout SteadyNoise) -> SIMD3<Float> {
        let beat = (time * 40 + 0.001).rounded(.down) / 40 * bpm / 60
        var end = 0.0
        guard let part = parts.first(where: { end += $0.bars * 4; return beat < end }) else { return .zero }
        func rattle() -> Float { .random(in: -0.04...0.04, using: &noise) }
        if end - beat < part.stop { return SIMD3(0.03, 0.05, 0.05) * gain }
        let phase = Float(beat - beat.rounded(.down)), half = Float(beat * 2 - (beat * 2).rounded(.down)), isOff = part.isSparse && Int(beat) % 2 == 1
        let kick = isOff ? 0 : part.kick * exp(-phase * 6), rest = part.isSparse ? 0.3 + 0.7 * (isOff ? 0 : exp(-phase * 3)) : 1
        return simd_clamp(SIMD3(max(part.bass * rest, kick) + rattle(), part.mid * rest + 0.2 * kick + rattle(), part.hat * rest * (0.4 + 0.6 * exp(-half * 7)) + rattle()), .zero, .one) * gain
    }

    /// Build-up, a beat of nothing, drop, breakdown, and once more.
    static func club(_ bpm: Double, gain: Float = 1, stop: Double = 1) -> PaperSong {
        PaperSong(bpm: bpm, parts: [
            .init(bars: 8, kick: 0.7, bass: 0.2, mid: 0.3, hat: 0.3), .init(bars: 4, kick: 0, bass: 0.15, mid: 0.5, hat: 0.4, stop: stop),
            .init(bars: 12, kick: 0.98, bass: 0.6, mid: 0.65, hat: 0.7, isDrop: true), .init(bars: 8, kick: 0, bass: 0.15, mid: 0.45, hat: 0.3, stop: stop),
            .init(bars: 8, kick: 1, bass: 0.6, mid: 0.7, hat: 0.7, isDrop: true)], gain: gain)
    }
}

final class SpaceScoreTests: XCTestCase {
    /// Plays a song to a score, 60 times a second, and looks at every picture.
    private func play(_ song: PaperSong, into score: inout SpaceScore, nature: Float? = nil, from start: Double = 0, isHeard: Bool = true, _ see: (Double, SpaceScore) -> Void = { _, _ in }) {
        var noise = SteadyNoise(5)
        score.begin(nature: nature, at: start)
        for i in 0..<Int(song.length * 60) {
            let time = Double(i) / 60
            score.hear(isHeard ? song.levels(at: time, noise: &noise) : nil, beats: (start + time) * song.bpm / 60, tempo: song.bpm / 60, dance: 0.4, at: start + time)
            see(time, score)
        }
    }

    private func drops(_ song: PaperSong, into score: inout SpaceScore, from start: Double = 0) -> [Double] {
        var found = [Double](), was: Float = score.drop
        play(song, into: &score, from: start) { time, score in
            if score.drop > was + 0.3 { found.append(time) }
            was = score.drop
        }
        return found
    }

    func testFindsEveryDropAsItHappens() {
        for song in [PaperSong.club(100, stop: 2), .club(128), .club(140), .club(174), .club(124, stop: 0), .club(126, gain: 0.55)] {
            var score = SpaceScore()
            let found = drops(song, into: &score)
            XCTAssertEqual(found.count, song.drops.count, "\(song.bpm)")
            for (a, b) in zip(found, song.drops) { XCTAssertEqual(a, b, accuracy: 0.06, "\(song.bpm)") }
        }
    }

    func testFindsTheDropOfTheNextSongToo() {
        var score = SpaceScore()
        let song = PaperSong.club(128)
        _ = drops(song, into: &score)
        XCTAssertEqual(drops(song, into: &score, from: song.length).count, 2)
    }

    func testMusicWithoutADropHasNone() {
        let steady = PaperSong(bpm: 124, parts: [.init(bars: 40, kick: 0.9, bass: 0.4, mid: 0.5, hat: 0.6)])
        // Hits with nothing in between, like “Another One Bites the Dust”.
        let sparse = PaperSong(bpm: 92, parts: [.init(bars: 30, kick: 0.95, bass: 0.3, mid: 0.5, hat: 0.4, isSparse: true)])
        let piano = PaperSong(bpm: 66, parts: [.init(bars: 20, kick: 0.12, bass: 0.18, mid: 0.33, hat: 0.08)])
        for song in [steady, sparse, piano] {
            var score = SpaceScore(), hush: Float = 0
            XCTAssertEqual(drops(song, into: &score), [])
            play(song, into: &score) { _, score in hush = max(hush, score.hush) }
            XCTAssertLessThan(hush, 0.5)
        }
    }

    func testHoldsItsBreathBeforeTheDropAndLetsGoSoftly() {
        var score = SpaceScore(), before: Float = 0, later: Float = 1, step: Float = 0, was: Float = 0
        let song = PaperSong.club(120, stop: 2), drop = song.drops[0]
        play(song, into: &score) { time, score in
            if time < drop - 1.2 || time > drop + 0.7 && time < drop + 8 { XCTAssertLessThan(score.hush, 0.05, "\(time)") }
            if time < drop { before = score.hush }
            if time < drop + 0.35 { later = score.hush }
            step = max(step, was - score.hush)
            was = score.hush
        }
        XCTAssertGreaterThan(before, 0.9)
        XCTAssertLessThan(later, 0.06)
        XCTAssertLessThan(step, 0.2)
    }

    func testAChorusIsMoreThanAVerseAndAQuietSongStaysQuiet() {
        let pop = PaperSong(bpm: 112, parts: [.init(bars: 10, kick: 0.45, bass: 0.25, mid: 0.35, hat: 0.2), .init(bars: 10, kick: 0.95, bass: 0.5, mid: 0.65, hat: 0.6)])
        var score = SpaceScore(), verse: Float = 0
        play(pop, into: &score) { time, score in if time < pop.length / 2 - 0.1 { verse = score.energy } }
        XCTAssertGreaterThan(score.energy, verse + 0.2)
        let piano = PaperSong(bpm: 66, parts: [.init(bars: 8, kick: 0.12, bass: 0.18, mid: 0.33, hat: 0.08)])
        var quiet = SpaceScore()
        play(piano, into: &quiet, nature: 0.2)
        XCTAssertLessThan(quiet.energy, 0.3)
        XCTAssertLessThan(quiet.sound.w, 0.6)
    }

    func testAQuietRecordingMovesAsMuchRightAfterALoudOne() {
        /// How far the bass swings in the first four seconds.
        func swing(after before: PaperSong?) -> Float {
            var score = SpaceScore(), low: Float = 1, high: Float = 0
            let quiet = PaperSong(bpm: 120, parts: [.init(bars: 4, kick: 0.9, bass: 0.3, mid: 0.4, hat: 0.4)], gain: 0.3)
            if let before { play(before, into: &score) }
            play(quiet, into: &score, from: before?.length ?? 0) { time, score in if (1..<4).contains(time) { (low, high) = (min(low, score.sound.x), max(high, score.sound.x)) } }
            return high - low
        }
        let alone = swing(after: nil), later = swing(after: PaperSong(bpm: 128, parts: [.init(bars: 16, kick: 1, bass: 0.7, mid: 0.8, hat: 0.8)]))
        XCTAssertGreaterThan(alone, 0.15)
        XCTAssertGreaterThan(later, alone * 0.8)
    }

    /// The same meter, but the phone knows that one of them is a lullaby.
    func testWhatIsKnownAboutASongCounts() {
        func energy(_ nature: Float) -> Float { var score = SpaceScore(); play(.club(120), into: &score, nature: nature); return score.energy }
        XCTAssertGreaterThan(energy(0.9), energy(0.1) + 0.25)
    }

    func testTheLightOfADropGoesOutDuringAPause() {
        var score = SpaceScore()
        let song = PaperSong.club(120), stop = song.drops[0] + 1
        var noise = SteadyNoise(5)
        for i in 0..<Int((stop + 4) * 60) {
            let time = Double(i) / 60, isPlaying = time < stop
            score.hear(isPlaying ? song.levels(at: time, noise: &noise) : nil, beats: min(time, stop) * 2, tempo: 2, dance: 0, at: time, isPlaying: isPlaying)
            if (stop - 0.1..<stop).contains(time) { XCTAssertGreaterThan(score.drop, 0.5) }
        }
        XCTAssertEqual(score.drop, 0)
    }

    func testRisesAtOnceAndFallsSlowly() {
        var score = SpaceScore(), top: Float = 0, rose = 0.0, fell = 0.0
        for i in 0..<360 {
            let time = Double(i) / 60, hit = time >= 4 && time < 4.05
            score.hear(hit ? SIMD3(1, 0.8, 0.8) : SIMD3(0.2, 0.2, 0.2), beats: time * 2, tempo: 2, dance: 0, at: time)
            if time >= 4, score.sound.x > top { (top, rose) = (score.sound.x, time) }
            if time > rose, fell == 0, rose > 0, score.sound.x < top * 0.6 { fell = time }
        }
        XCTAssertLessThan(rose - 4, 0.09)
        XCTAssertGreaterThan(fell - rose, 0.08)
    }

    func testRattlingLevelsMakeACalmPicture() {
        var score = SpaceScore(), noise = SteadyNoise(3), moved: Float = 0, raw: Float = 0, was: Float = 0, last: Float = 0
        for i in 0..<1200 {
            let time = Double(i) / 60, level = Float.random(in: 0.42...0.58, using: &noise)
            score.hear(SIMD3(repeating: level), beats: time * 2, tempo: 2, dance: 0, at: time)
            if time > 5 { moved += abs(score.sound.x - was); raw += abs(level - last) }
            (was, last) = (score.sound.x, level)
        }
        XCTAssertLessThan(moved, raw * 0.45)
    }

    func testNothingRunsBackwards() {
        var noise = SteadyNoise(9)
        for isCalm in [false, true] {
            var score = SpaceScore(), was = (0.0, 0.0, 0.0), beats = 0.0
            score.isCalm = isCalm
            for i in 0..<3000 {
                let time = Double(i) / 60, isPlaying = !(600..<900).contains(i)
                // A pause, a gap in the levels, a beat that changes its mind, and pictures that come late.
                beats += (i > 1500 ? 2.4 : 1.7) / 60 * (i % 97 == 0 ? 6 : 1)
                let levels = (1200..<1400).contains(i) ? nil : SIMD3<Float>.random(in: 0...1, using: &noise)
                score.hear(isPlaying ? levels : nil, beats: beats, tempo: 2, dance: 1, at: time + (i > 2000 ? 5 : 0), isPlaying: isPlaying)
                XCTAssertGreaterThanOrEqual(score.travel, was.0)
                XCTAssertGreaterThanOrEqual(score.beats, was.1)
                XCTAssertGreaterThanOrEqual(score.seconds, was.2)
                for value in [score.sound.x, score.sound.y, score.sound.z, score.sound.w, score.energy, score.drop, score.hush, score.dance] {
                    XCTAssertTrue((0...1).contains(value), "\(value)")
                }
                was = (score.travel, score.beats, score.seconds)
            }
        }
    }

    func testRunsDownOnAPauseLikeARecordPlayer() {
        for bpm in [70.0, 118, 174] {
            var score = SpaceScore(), was = 0.0, speeds = [Double]()
            let tempo = bpm / 60
            for i in 0..<900 {
                let time = Double(i) / 60, isPlaying = !(300..<560).contains(i)
                score.hear(nil, beats: time * tempo, tempo: tempo, dance: 0, at: time, isPlaying: isPlaying)
                speeds.append((score.beats - was) * 60 / tempo)
                if i == 559 { XCTAssertLessThan(score.sound.max(), 0.02) }
                was = score.beats
            }
            XCTAssertEqual(speeds[299], 1, accuracy: 0.001)
            XCTAssertGreaterThan(speeds[302], 0.7, "nothing freezes")
            XCTAssertEqual(speeds[312], 0.33, accuracy: 0.08, "after 0.2 s")
            for i in 300..<560 { XCTAssertLessThanOrEqual(speeds[i], speeds[i - 1] + 1e-9) }
            for i in 336..<560 { XCTAssertEqual(speeds[i], 0, accuracy: 1e-9) }
            // On play it's back at speed after 0.3 s, and a little faster or slower until it's in step again.
            XCTAssertLessThan(speeds[562], 0.35)
            XCTAssertGreaterThan(speeds[580], 0.5)
            for i in 561..<900 { XCTAssertLessThan(abs(speeds[i] - speeds[i - 1]), 0.2, "\(bpm) at \(i)") }
            XCTAssertEqual(speeds[899], 1, accuracy: 0.01)
            let off = score.beats - 899.0 / 60 * tempo
            XCTAssertEqual(off, off.rounded(), accuracy: 0.01)
        }
    }

    func testALongBreathKeepsGrowing() {
        var score = SpaceScore(), curve = [(Double, Float)]()
        let song = PaperSong.club(120, stop: 5), drop = song.drops[0]
        play(song, into: &score) { time, score in if time >= drop - 2.5, time < drop { curve.append((time - drop + 2.5, score.hush)) } }
        func hush(_ at: Double) -> Float { curve.first { $0.0 >= at }!.1 }
        XCTAssertEqual(hush(0.45), 0.86, accuracy: 0.03, "most of it at once")
        XCTAssertEqual(hush(0.95), 0.94, accuracy: 0.03, "then slowly")
        XCTAssertEqual(hush(1.6), 1, accuracy: 0.001)
        for (a, b) in zip(curve, curve.dropFirst()) { XCTAssertGreaterThanOrEqual(b.1, a.1 - 0.0001) }
    }

    func testCountsTheBeatsSinceTheLastDropAndFallsInAStraightLine() {
        for bpm in [90.0, 120, 174] {
            var score = SpaceScore(), at: Double?
            let song = PaperSong.club(bpm), drop = song.drops[0], later = song.drops[1], tempo = bpm / 60
            play(song, into: &score) { time, score in
                if at == nil { if score.drop > 0 { at = time; XCTAssertEqual(score.drop, 1) } else { XCTAssertEqual(score.sinceDrop, 999) } }
                guard let at, time < later - 0.1 else { return }
                let beats = (time - at) * tempo
                XCTAssertEqual(Double(score.sinceDrop), beats, accuracy: 0.016, "\(bpm)")
                XCTAssertEqual(Double(score.drop), max(0, 1 - beats / 8), accuracy: 0.002, "\(bpm)")
            }
            XCTAssertEqual(at ?? 0, drop, accuracy: 0.06)
            XCTAssertLessThan(score.sinceDrop, Float((song.length - later) * tempo + 0.2))
        }
    }

    func testMovesWithTheBeatWhenNobodyCanHearTheSong() {
        let song = PaperSong(bpm: 120, parts: [.init(bars: 12, kick: 0, bass: 0, mid: 0, hat: 0)])
        var score = SpaceScore(), on: Float = 0, off: Float = 1
        play(song, into: &score, isHeard: false) { time, score in
            guard time > 6 else { return }
            let phase = score.beats - score.beats.rounded(.down)
            if (0.08..<0.16).contains(phase) { on = max(on, score.sound.x) }
            if phase > 0.8 { off = min(off, score.sound.x) }
            XCTAssertEqual(score.drop, 0)
        }
        XCTAssertGreaterThan(on, off + 0.15)
        XCTAssertGreaterThan(score.energy, 0.2)
    }

    func testReduceMotionBreathesInsteadOfBeating() {
        var score = SpaceScore(), was: Float = 0, step: Float = 0, beats = 0.0
        score.isCalm = true
        let song = PaperSong.club(128)
        play(song, into: &score) { time, score in
            if time == 0 { beats = score.beats }
            if time > 3 { step = max(step, abs(score.sound.x - was)) }
            was = score.sound.x
            XCTAssertEqual(score.drop, 0)
        }
        XCTAssertLessThan(step, 0.02)
        XCTAssertEqual(score.beats, beats)
        XCTAssertLessThan(score.travel, song.length * 0.1)
        XCTAssertGreaterThan(score.sound.x, 0.1)
    }
}
