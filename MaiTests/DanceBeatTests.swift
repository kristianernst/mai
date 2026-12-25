import XCTest
@testable import Mai

final class DanceBeatTests: XCTestCase {
    /// Distance to the nearest beat, as a share of one.
    private func miss(_ beats: Double) -> Double { abs(beats - beats.rounded()) }

    private func song(_ bpm: Double, at time: Double, noise: inout SteadyNoise) -> SIMD3<Float> {
        let beat = time * bpm / 60, kick = exp(-(beat - beat.rounded(.down)) * 7), half = beat * 2
        let hat = exp(-(half - half.rounded(.down)) * 9)
        func wobble() -> Double { Double.random(in: -0.05...0.05, using: &noise) }
        return SIMD3(Float(0.2 + 0.65 * kick + wobble()), Float(0.35 + 0.18 * kick + 0.1 * sin(time) + wobble()), Float(0.2 + 0.3 * hat + wobble()))
    }

    func testFollowsTheSong() {
        for bpm in [82.0, 96, 110, 120, 128, 140, 168] {
            var clock = BeatClock(), noise = SteadyNoise(4), errors = [Double](), locked: Double?
            for i in 0..<(20 * 60) {
                let time = Double(i) / 60
                // The player publishes 40 readings a second.
                clock.hear(song(bpm, at: (time * 40).rounded(.down) / 40, noise: &noise), at: time)
                clock.advance(to: time)
                // Half and double time are both fine to dance to.
                let ratio = clock.tempo * 60 / bpm
                if clock.leader == .song, locked == nil { locked = time }
                if time > 10 {
                    let scale = [0.5, 1, 2].min { abs($0 - ratio) < abs($1 - ratio) }!
                    XCTAssertEqual(ratio, scale, accuracy: 0.02 * scale, "\(bpm)")
                    // On half time every beat of Mai's is one of the song's, whichever of the two.
                    errors.append(miss((clock.beats - time * bpm / 60 * scale) / min(1, scale)) / (bpm / 60 * max(1, scale)) * 1000)
                }
            }
            let sorted = errors.sorted()
            print("DANCE beat \(Int(bpm)) BPM: found after \(String(format: "%.1f", locked ?? -1)) s, off by \(Int(sorted[sorted.count / 2])) ms, at worst \(Int(sorted.last!)) ms")
            XCTAssertLessThan(sorted[sorted.count * 9 / 10], 60, "\(bpm)")
            XCTAssertLessThan(locked ?? 99, 5, "\(bpm)")
        }
    }

    func testFollowsTheDancerWithoutASong() {
        for beat in [1.6, 2.0, 2.3] {
            var clock = BeatClock(), reader = DancerReader(), noise = SteadyNoise(2), errors = [Double]()
            var dancer = ScriptedDancer(parts: [.init(act: .groove, seconds: 16)])
            dancer.beat = beat
            for i in 0..<(16 * 30) {
                let time = Double(i) / 30
                _ = reader.read(MotionSample(time: time, bodies: [dancer.pose(at: time, noise: &noise)!]))
                clock.feel(reader.dancer.bounce, at: time)
                clock.advance(to: time)
                guard time > 10 else { continue }
                // Their knees are at their lowest on the beat, and that's when Juju's should be.
                let scale = [0.5, 1, 2].min { abs($0 - clock.tempo / beat) < abs($1 - clock.tempo / beat) }!
                errors.append(miss((clock.beats - time * beat * scale) / min(1, scale)) / (beat * max(1, scale)) * 1000)
            }
            XCTAssertEqual(clock.leader, .dancer, "\(beat)")
            XCTAssertLessThan(errors.sorted()[errors.count / 2], 80, "\(beat)")
            print("DANCE without a song, \(beat) beats a second: off by \(Int(errors.sorted()[errors.count / 2])) ms, at worst \(Int(errors.max()!)) ms")
            let ratio = clock.tempo / beat
            XCTAssertTrue([0.5, 1, 2].contains { abs(ratio - $0) < 0.03 * $0 }, "\(beat) \(clock.tempo)")
        }
    }

    func testNoiseIsNotABeat() {
        var clock = BeatClock(), noise = SteadyNoise(8), led = 0
        for i in 0..<(30 * 60) {
            let time = Double(i) / 60
            clock.hear(SIMD3(repeating: .random(in: 0.2...0.6, using: &noise)), at: time)
            clock.advance(to: time)
            if clock.leader != .nobody { led += 1 }
        }
        XCTAssertLessThan(Double(led) / 1800, 0.2)
    }

    func testBeatsNeverRunBackwardsOrJump() {
        var clock = BeatClock(), noise = SteadyNoise(6), last = 0.0
        for i in 0..<(40 * 60) {
            let time = Double(i) / 60, bpm = time < 14 ? 100.0 : 132
            // A new song halfway, with a gap in the levels.
            if !(12..<15).contains(time) { clock.hear(song(bpm, at: time, noise: &noise), at: time) }
            let beats = clock.advance(to: time)
            XCTAssertGreaterThanOrEqual(beats, last)
            XCTAssertLessThan(beats - last, 0.09)
            last = beats
        }
        XCTAssertTrue([0.5, 1, 2].contains { abs(clock.tempo * 60 / 132 - $0) < 0.03 * $0 }, "\(clock.tempo * 60)")
    }

    func testPhoneLooksLessOftenWhenItGetsWarm() {
        var pace = MotionPace()
        func looks(_ from: Double, cost: Double, heat: ProcessInfo.ThermalState, saver: Bool = false) -> Int {
            (0..<300).count { i in
                let time = from + Double(i) / 30
                guard pace.wants(time) else { return false }
                pace.adjust(after: cost, heat: heat, saver: saver, at: time)
                return true
            }
        }
        XCTAssertEqual(looks(0, cost: 0.01, heat: .nominal), 300)
        XCTAssertEqual(Double(looks(10, cost: 0.01, heat: .fair)), 240, accuracy: 6)
        XCTAssertEqual(Double(looks(20, cost: 0.01, heat: .serious)), 150, accuracy: 6)
        // Vision that takes 45 ms can't be asked 30 times a second, warm or not.
        _ = looks(30, cost: 0.045, heat: .nominal)
        XCTAssertLessThanOrEqual(pace.rate, 10)
        // It comes back one step at a time, or it would go up and down all evening.
        _ = looks(40, cost: 0.008, heat: .nominal)
        XCTAssertLessThan(pace.rate, 30)
        _ = looks(50, cost: 0.008, heat: .nominal)
        _ = looks(60, cost: 0.008, heat: .nominal)
        XCTAssertGreaterThan(pace.rate, 15)
        var saving = MotionPace()
        swap(&pace, &saving)
        XCTAssertEqual(Double(looks(0, cost: 0.01, heat: .nominal, saver: true)), 240, accuracy: 6, "Low Power Mode")
    }
}
