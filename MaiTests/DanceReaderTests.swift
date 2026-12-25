import XCTest
import simd
@testable import Mai

/// Everything here runs on a scripted dancer, so the truth is known to the millisecond.
final class DanceReaderTests: XCTestCase {
    private struct Run { var cues: [DanceCue], log: [Dancer] }

    private func run(_ dancer: ScriptedDancer, fps: Double = 30, seed: UInt64 = 1) -> Run {
        var reader = DancerReader(), noise = SteadyNoise(seed), run = Run(cues: [], log: [])
        for i in 0..<Int(dancer.length * fps) {
            let time = Double(i) / fps
            let bodies = dancer.pose(at: time, noise: &noise).map { [$0] } ?? []
            run.cues += reader.read(MotionSample(time: time, bodies: bodies, aspect: dancer.aspect))
            run.log.append(reader.dancer)
        }
        return run
    }

    private func dancer(_ parts: (ScriptedDancer.Act, Double)..., height: Float = 1.72, distance: Float = 2.6, seated: Bool = false) -> ScriptedDancer {
        var dancer = ScriptedDancer(parts: parts.map { .init(act: $0.0, seconds: $0.1) })
        (dancer.height, dancer.distance, dancer.isSeated) = (height, distance, seated)
        return dancer
    }

    private func energy(_ act: ScriptedDancer.Act, height: Float = 1.72, distance: Float = 2.6, seated: Bool = false) -> Float {
        let log = run(dancer((act, 14), height: height, distance: distance, seated: seated)).log.dropFirst(150)
        return log.map(\.energy).reduce(0, +) / Float(log.count)
    }

    // MARK: - Energy

    func testEnergyGrowsWithTheDance() {
        let levels = [ScriptedDancer.Act.stand, .nod, .groove, .party].map { energy($0) }
        XCTAssertLessThan(levels[0], 0.04)
        XCTAssertTrue((0.1...0.35).contains(levels[1]), "\(levels)")
        XCTAssertTrue((0.5...0.8).contains(levels[2]), "\(levels)")
        XCTAssertGreaterThan(levels[3], 0.88)
    }

    func testEveryoneReachesFullEnergyAndNobodyStandsAtHalf() {
        for (height, distance, seated) in [(Float(1.05), Float(1.6), false), (1.10, 2.8, false), (1.60, 1.9, false), (1.95, 3.4, false), (1.72, 1.3, true), (1.2, 1.3, true)] {
            let name = "\(height) m at \(distance) m, seated \(seated)"
            XCTAssertGreaterThan(energy(.party, height: height, distance: distance, seated: seated), 0.85, name)
            XCTAssertLessThan(energy(.stand, height: height, distance: distance, seated: seated), 0.06, name)
        }
    }

    // MARK: - Moves

    func testMovesAreFoundQuickly() {
        var delays = [DanceMove: [Double]](), missed = [DanceMove: Int](), total = [DanceMove: Int]()
        for (seed, body) in [(Float(1.72), Float(2.6)), (1.15, 2.2), (1.92, 3.2), (1.6, 2.0)].enumerated() {
            let dancer = dancer((.stand, 2), (.jump, 1.6), (.groove, 3), (.jump, 1.6), (.groove, 2), (.armsUp, 2.2), (.nod, 3), (.spin, 1.4), (.groove, 3),
                                (.squat, 2), (.nod, 3), (.claps, 3), (.stand, 1), (.wave, 2.6), (.stand, 1), (.hops, 3.6), (.party, 5), (.freeze, 1.5), height: body.0, distance: body.1)
            let found = run(dancer, seed: UInt64(seed + 1)).cues
            for truth in dancer.truth {
                total[truth.move, default: 0] += 1
                if let cue = found.first(where: { $0.move == truth.move && $0.time > truth.time - 0.25 && $0.time < truth.time + 1.2 }) {
                    delays[truth.move, default: []].append(cue.time - truth.time)
                } else { missed[truth.move, default: 0] += 1 }
            }
        }
        for move in DanceMove.allCases {
            let mean = (delays[move] ?? []).reduce(0, +) / Double(max(1, delays[move]?.count ?? 0)) * 1000
            print("DANCE \(move): \(total[move] ?? 0) made, \(missed[move] ?? 0) missed, \(Int(mean)) ms after the fact")
            XCTAssertLessThanOrEqual(Double(missed[move] ?? 0), Double(total[move] ?? 0) * 0.05, "\(move)")
        }
        let jumps = (delays[.jump] ?? []).sorted()
        // Two pictures of a camera that takes thirty a second.
        XCTAssertLessThan(jumps[jumps.count / 2], 0.068)
        XCTAssertLessThan(jumps.last ?? 1, 0.11)
    }

    /// Read the way a dance is, with the network, which must not see more in it than the quick reader does.
    func testOrdinaryDancingSetsOffNothing() {
        var minutes = 0.0, alarms = [DanceMove: Int]()
        for seed in 1...4 {
            for (height, distance) in [(Float(1.72), Float(2.6)), (1.1, 2.4), (1.95, 3.6)] {
                let dancer = dancer((.stand, 6), (.nod, 10), (.walk, 14), (.groove, 12), (.sitDown, 1.2), (.standUp, 1.2), (.party, 12), (.nod, 3.8), (.squat, 1.6), (.nod, 3), height: height, distance: distance)
                var group = DanceGroup(), noise = SteadyNoise(UInt64(seed * 31)), cues = [DanceCue]()
                for i in 0..<Int(dancer.length * 30) {
                    let time = Double(i) / 30
                    cues += group.read(MotionSample(time: time, bodies: dancer.pose(at: time, noise: &noise).map { [$0] } ?? [])).flatMap(\.cues)
                }
                minutes += dancer.length / 60
                // Sitting down is getting low, and Mai may answer it.
                for cue in cues where cue.move != .squat || !((42...43.6).contains(cue.time) || (60.2...61).contains(cue.time)) { alarms[cue.move, default: 0] += 1 }
            }
        }
        let total = alarms.values.reduce(0, +)
        print("DANCE false alarms: \(total) in \(Int(minutes)) minutes \(alarms)")
        XCTAssertLessThanOrEqual(Double(total) / minutes, 0.5, "\(alarms)")
        XCTAssertEqual(alarms[.jump] ?? 0, 0)
        XCTAssertEqual(alarms[.spin] ?? 0, 0)
    }

    func testAShakyCameraIsNotADance() {
        var dancer = dancer((.stand, 30))
        (dancer.jitter, dancer.dropouts) = (0.005, 0.08)
        let run = run(dancer)
        XCTAssertTrue(run.cues.isEmpty, "\(run.cues.map(\.move))")
        XCTAssertLessThan(run.log.dropFirst(60).map(\.energy).max()!, 0.15)
    }

    /// Eight centimetres off the floor, or five for a child, without any wind-up. Juju's answer is smaller, too.
    func testASmallHopIsAJumpToo() {
        for (height, distance) in [(Float(1.72), Float(2.6)), (1.15, 2.2)] {
            let still = dancer((.stand, 4), height: height, distance: distance)
            var reader = DancerReader(), noise = SteadyNoise(3), found = [DanceCue]()
            for i in 0..<120 {
                let time = Double(i) / 30, hop = 0.0465 * height, u = min(1, max(0, Float(time - 2) / (2 * (2 * hop / 9.81).squareRoot())))
                var pose = still.pose(at: time, noise: &noise)!
                for joint in BodyPose.Joint.allCases { pose[joint].y += 4 * u * (1 - u) * hop * 0.5 / tan(still.view / 2) / distance }
                found += reader.read(MotionSample(time: time, bodies: [pose]))
            }
            XCTAssertEqual(found.map(\.move), [.jump], "\(height) m")
            XCTAssertLessThan((found.first?.time ?? 99) - 2, 0.15)
            XCTAssertLessThan(found.first?.strength ?? 1, 0.95)
        }
    }

    func testSlowerLooksStillFindJumps() {
        for (fps, limit) in [(24.0, 0.1), (15, 0.16)] {
            let dancer = dancer((.groove, 4), (.jump, 1.6), (.groove, 4), (.jump, 1.6), (.groove, 2))
            let found = run(dancer, fps: fps).cues.filter { $0.move == .jump }
            XCTAssertEqual(found.count, 2, "\(fps)")
            for (truth, cue) in zip(dancer.truth, found) { XCTAssertLessThan(cue.time - truth.time, limit, "\(fps)") }
        }
    }

    func testSomeoneWhoSitsDownIsntSquattingForEver() {
        let dancer = dancer((.groove, 5), (.sitDown, 1.2), (.sitDown, 0))
        var reader = DancerReader(), noise = SteadyNoise(2), crouch = [Float]()
        for i in 0..<(18 * 30) {
            let time = Double(i) / 30
            // Down after six seconds, and there to stay.
            _ = reader.read(MotionSample(time: time, bodies: [dancer.pose(at: min(time, 6.15), noise: &noise)!]))
            crouch.append(reader.dancer.crouch)
        }
        XCTAssertGreaterThan(crouch[8 * 30], 0.5)
        XCTAssertLessThan(crouch[17 * 30], 0.2)
    }

    // MARK: - Losing and finding

    func testSomeoneLeavesAndComesBack() {
        let dancer = dancer((.groove, 5), (.leave, 1.5), (.away, 4), (.back, 1.5), (.groove, 4))
        let log = run(dancer).log
        XCTAssertTrue(log[120].isHere)
        XCTAssertFalse(log[Int(8.5 * 30)].isHere)
        XCTAssertLessThan(log[Int(10 * 30)].energy, 0.05)
        XCTAssertTrue(log[Int(13.5 * 30)].isHere)
    }

    func testABlinkOfTheCameraIsNotGoodbye() {
        var reader = DancerReader(), noise = SteadyNoise(3)
        let dancer = dancer((.groove, 8))
        for i in 0..<240 {
            let isBlank = (100..<109).contains(i), time = Double(i) / 30
            _ = reader.read(MotionSample(time: time, bodies: isBlank ? [] : [dancer.pose(at: time, noise: &noise)!]))
            if i > 20 { XCTAssertTrue(reader.dancer.isHere, "\(i)") }
        }
    }

    func testSomeoneWalkingPastDoesntTakeOver() {
        var reader = DancerReader(), noise = SteadyNoise(5)
        let main = dancer((.nod, 12))
        var other = dancer((.stand, 12), height: 1.9, distance: 2.4)
        other.jitter = 0
        for i in 0..<360 {
            let time = Double(i) / 30
            var passer = other.pose(at: time, noise: &noise)!
            for joint in BodyPose.Joint.allCases {
                passer[joint].x += Float(time - 6) * 0.16
                if !(0...0.75).contains(passer[joint].x) { passer[joint].z = 0.1 }
            }
            let isNear = abs(time - 6) < 0.6
            _ = reader.read(MotionSample(time: time, bodies: isNear ? [main.pose(at: time, noise: &noise)!] : [passer, main.pose(at: time, noise: &noise)!].reversed()))
            if i > 30 { XCTAssertEqual(reader.dancer.centre, 0.375, accuracy: 0.08, "\(time)") }
        }
    }

    // MARK: - Smoothing

    func testFilterIsCalmAtRestAndQuickInMotion() {
        var filter = OneEuroFilter(), noise = SteadyNoise(9), rest = [Float]()
        for i in 0..<200 {
            let jitter = SIMD2(Float.random(in: -1...1, using: &noise), .random(in: -1...1, using: &noise)) * 0.004
            let value = filter.smooth(SIMD2(0.5, 0.5) + jitter, scale: 0.13, dt: 1 / 30)
            if i > 30 { rest.append(simd_distance(value, SIMD2(0.5, 0.5))) }
        }
        XCTAssertLessThan(rest.reduce(0, +) / Float(rest.count), 0.0016)

        // An arm at six torsos a second may trail by no more than a frame of the camera.
        filter.reset()
        var behind: Float = 0
        for i in 0..<20 {
            let x = Float(i) / 30 * 6 * 0.13
            behind = (x - filter.smooth(SIMD2(x, 0), scale: 0.13, dt: 1 / 30).x) / (6 * 0.13)
        }
        XCTAssertLessThan(behind, 0.034)
    }
}
