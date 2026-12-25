import XCTest
import simd
@testable import Mai

final class DanceGroupTests: XCTestCase {
    private func routine(_ act: ScriptedDancer.Act) -> ScriptedDancer {
        ScriptedDancer(parts: [.init(act: act, seconds: 60)], jitter: 0, dropouts: 0)
    }

    private func pose(x: Float, size: Float = 1) -> BodyPose {
        var noise = SteadyNoise(8), pose = routine(.stand).pose(at: 0, noise: &noise)!
        let root = pose.point(.root)
        for joint in BodyPose.Joint.allCases {
            pose[joint] = SIMD3((pose.point(joint) - root) * size + SIMD2(x, root.y), pose[joint].z)
        }
        return pose
    }

    func testCrossingAndOcclusionDoNotExchangeHistoriesOrInventGestures() {
        for size: Float in [1, 0.8] {
            var group = DanceGroup(), ids = [Int](), last = [Int]()
            for i in 0..<90 {
                let t = Double(i) / 30, x = 0.12 + 0.17 * Float(t)
                let pair = [pose(x: x), pose(x: 0.75 - x, size: size)]
                let bodies = abs(x - 0.375) < 0.028 ? [pair[0]] : i.isMultiple(of: 3) ? pair.reversed() : pair
                let people = group.read(MotionSample(time: t, bodies: bodies))
                if i < 15 { continue }
                XCTAssertFalse(people.flatMap(\.cues).contains { [.jump, .spin, .clap].contains($0.move) })
                last = people.sorted { $0.dancer.centre < $1.dancer.centre }.map(\.id)
                if i == 15 { ids = last }
            }
            XCTAssertEqual(ids.count, 2)
            XCTAssertEqual(last, ids.reversed())
        }
    }

    func testMissingCentreUsesTwoVisibleSidesOnly() {
        var pose = pose(x: 0.3)
        pose[.neck].z = 0
        pose[.root].z = 0
        pose[.leftHip].z = 0
        pose.restoreCentre()
        XCTAssertTrue(pose.sees(.neck))
        XCTAssertFalse(pose.sees(.root))
        pose[.leftHip].z = 0.75
        pose.restoreCentre()
        XCTAssertEqual(pose.point(.root), (pose.point(.leftHip) + pose.point(.rightHip)) / 2)
        XCTAssertEqual(pose[.root].z, 0.75)
    }

    func testFourPeopleTakeTurnsWithoutMixingArmsOrFollowingAStillBystander() {
        var floor = DanceFloor(), noise = SteadyNoise(4), followed = Set<Int>(), changes = 0
        floor.isOn = true
        floor.frame = DanceFrame(picture: 1.5, view: 1.5)
        let cast = ScriptedTroupe(members: (0..<4).map { i in
            var dancer = routine(i == 0 ? .stand : .groove)
            dancer.aspect = 1.5
            return .init(dancer: dancer, from: Double(i) * 0.22, x: (Float(i) - 1.5) * 0.34, size: i == 0 ? 1 : 0.85)
        })
        for i in 0..<1800 {
            let time = Double(i) / 30, before = floor.dancerID
            let bodies = cast.bodies(at: time, noise: &noise)
            floor.see(MotionSample(time: time, bodies: i.isMultiple(of: 2) ? bodies : bodies.reversed(), aspect: 1.5))
            floor.advance(to: time, levels: nil)
            guard time > 2 else { continue }
            XCTAssertEqual(floor.people.count, 4)
            XCTAssertGreaterThan(floor.dancer.centre, 0.40)
            XCTAssertGreaterThan(floor.partner.energy, 0.2)
            XCTAssertFalse(floor.partner.isFrozen || floor.partner.isGone)
            if let id = floor.dancerID { followed.insert(id) }
            if before != floor.dancerID { changes += 1 }
        }
        XCTAssertEqual(followed.count, 3)
        XCTAssertLessThan(changes, 10)
    }

    func testSmallerDancerCanLeadAndJumpAndLastPersonKeepsTheDanceAlive() {
        var floor = DanceFloor(), noise = SteadyNoise(34), replies = [DancePartner.Reply](), last = 0
        floor.isOn = true
        let child = ScriptedDancer(parts: [.init(act: .stand, seconds: 2), .init(act: .circle, seconds: 4),
                                           .init(act: .stand, seconds: 2), .init(act: .jump, seconds: 1.5), .init(act: .groove, seconds: 4)])
        let cast = ScriptedTroupe(members: [.init(dancer: routine(.groove), x: -0.17),
                                            .init(dancer: child, x: 0.16, size: 0.72)])
        for i in 0..<390 {
            let time = Double(i) / 30
            var bodies = cast.bodies(at: time, noise: &noise)
            if time > 9 { bodies.removeFirst() }
            floor.see(MotionSample(time: time, bodies: bodies))
            floor.advance(to: time, levels: nil)
            if let cue = floor.partner.cue, cue.id != last { replies.append(cue.reply); last = cue.id }
            if (4...5.6).contains(time) { XCTAssertGreaterThan(floor.dancer.centre, 0.45) }
            XCTAssertFalse(floor.partner.isGone)
        }
        XCTAssertTrue(replies.contains(.follow(.helicopter)), "\(replies)")
        XCTAssertTrue(replies.contains(.jump), "\(replies)")
        XCTAssertFalse(replies.contains(.greet))
        XCTAssertEqual(floor.people.count, 1)
    }

    /// Whoever leads keeps the lead until they stop, even if somebody next to them starts something, too.
    func testASecondLeaderWaitsForTheFirst() {
        for order in [[0, 1], [1, 0]] {
            var floor = DanceFloor(), noise = SteadyNoise(12), first: Int?
            floor.isOn = true
            let early = ScriptedDancer(parts: [.init(act: .stand, seconds: 2), .init(act: .circle, seconds: 7), .init(act: .stand, seconds: 5)])
            let late = ScriptedDancer(parts: [.init(act: .stand, seconds: 5), .init(act: .robot, seconds: 9)])
            let cast = ScriptedTroupe(members: [ScriptedTroupe.Member(dancer: early, x: -0.17), .init(dancer: late, x: 0.17)].enumerated().sorted { order[$0.offset] < order[$1.offset] }.map(\.element))
            for i in 0..<(14 * 30) {
                let time = Double(i) / 30
                floor.see(MotionSample(time: time, bodies: cast.bodies(at: time, noise: &noise)))
                floor.advance(to: time, levels: nil)
                if i == 135 { first = floor.dancerID; XCTAssertEqual(floor.lead?.kind, .circle) }
                if (4.5...8.8).contains(time) { XCTAssertEqual(floor.dancerID, first, "at \(time) s, order \(order)") }
            }
            XCTAssertNotEqual(floor.dancerID, first, "Then it's the other one's turn")
            XCTAssertEqual(floor.partner.cue?.reply, .follow(.robot))
        }
    }

    func testAJumpCountsWhoeverElseIsLeading() {
        var floor = DanceFloor(), noise = SteadyNoise(3), jumped: Double?
        floor.isOn = true
        let leader = ScriptedDancer(parts: [.init(act: .stand, seconds: 1), .init(act: .robot, seconds: 9)])
        let jumper = ScriptedDancer(parts: [.init(act: .nod, seconds: 6), .init(act: .jump, seconds: 1.5), .init(act: .nod, seconds: 2)])
        let cast = ScriptedTroupe(members: [.init(dancer: leader, x: -0.17), .init(dancer: jumper, x: 0.17)])
        for i in 0..<(9 * 30) {
            let time = Double(i) / 30
            floor.see(MotionSample(time: time, bodies: cast.bodies(at: time, noise: &noise)))
            floor.advance(to: time, levels: nil)
            if i == 170 { XCTAssertEqual(floor.lead?.kind, .robot) }
            if floor.partner.cue?.reply == .jump { jumped = jumped ?? time }
        }
        XCTAssertLessThan((jumped ?? 99) - 6.44, 0.2)
        XCTAssertGreaterThan(jumped ?? 0, 6)
    }

    /// Vision loses somebody for a quarter or almost half of a second, and they're a little higher in the picture when it finds them.
    func testComingBackIntoViewIsNotAJump() {
        for back in [47, 53] {
            var group = DanceGroup(), ids = Set<Int>()
            for i in 0..<90 where !(40..<back).contains(i) {
                var person = pose(x: 0.3)
                if i >= back { for joint in BodyPose.Joint.allCases { person[joint].y += 0.10 } }
                let people = group.read(MotionSample(time: Double(i) / 30, bodies: [person]))
                if i > 20 { ids.formUnion(people.map(\.id)) }
                XCTAssertFalse(people.flatMap(\.cues).contains { $0.move == .jump }, "\(i)")
            }
            XCTAssertEqual(ids.count, 1, "Still the same person")
        }
    }

    /// A wave can be too slow for the quick reader. The network still sees it, and which hand it was.
    func testTheNetworkKnowsWhichHandWaves() throws {
        let model = try XCTUnwrap(MotionClassifier.bundled)
        for isMirrored in [false, true] {
            let cast = ScriptedTroupe(members: [.init(dancer: ScriptedDancer(parts: [.init(act: .stand, seconds: 1.5), .init(act: .wave, seconds: 6)], jitter: 0, dropouts: 0), isMirrored: isMirrored)])
            func waves(_ model: MotionClassifier?) -> [Float] {
                var group = DanceGroup(model: model), noise = SteadyNoise(6)
                return (0..<210).flatMap { i in
                    let time = Double(i) / 30, slowly = time < 1.5 ? time : 1.5 + (time - 1.5) / 4
                    return group.read(MotionSample(time: time, bodies: cast.bodies(at: slowly, noise: &noise))).flatMap(\.cues).filter { $0.move == .wave }.map(\.side)
                }
            }
            let sides = waves(model)
            XCTAssertGreaterThan(sides.count, waves(nil).count)
            XCTAssertEqual(Set(sides), [isMirrored ? -1 : 1])
        }
    }

    func testGroupDoesNotFreezeWhenOneDancerKeepsMoving() {
        var floor = DanceFloor(), noise = SteadyNoise(27)
        floor.isOn = true
        let first = ScriptedDancer(parts: [.init(act: .party, seconds: 5), .init(act: .freeze, seconds: 4)])
        let cast = ScriptedTroupe(members: [.init(dancer: first, x: -0.17), .init(dancer: routine(.groove), x: 0.17, size: 0.86)])
        for i in 0..<270 {
            let t = Double(i) / 30
            floor.see(MotionSample(time: t, bodies: cast.bodies(at: t, noise: &noise)))
            floor.advance(to: t, levels: nil)
            XCTAssertFalse(floor.partner.isFrozen)
        }
    }

    func testWalkingThroughDoesNotStartAFreestyleRoutine() {
        var dancing = 0, passing = 0
        _ = dance([(.walk, 12), (.groove, 14)]) { t, floor in
            guard floor.partner.freestyle != nil else { return }
            if (2...12).contains(t) { passing += 1 }
            if t > 14 { dancing += 1 }
        }
        XCTAssertEqual(passing, 0)
        XCTAssertGreaterThan(dancing, 120)
    }

    func testLosingBothHandsDuringAnArmWaveAndHoldingOneFootUp() {
        var group = DanceGroup(model: nil), noise = SteadyNoise(8), sawWave = false
        let dancer = routine(.armWave)
        for i in 0..<210 {
            let t = Double(i) / 30
            var pose = dancer.pose(at: t, noise: &noise)!
            if i > 90 {
                pose[.leftWrist].z = 0
                pose[.rightWrist].z = 0
                pose[.leftAnkle].y = pose[.rightAnkle].y + 1.15 * pose.torso!
            }
            let person = group.read(MotionSample(time: t, bodies: [pose])).first
            if person?.lead?.kind == .armWave { sawWave = true }
            if i > 120 {
                XCTAssertNotEqual(person?.lead?.kind, .armWave)
                XCTAssertNotEqual(person?.lead?.kind, .kicks)
            }
        }
        XCTAssertTrue(sawWave)
    }

    func testNoCrossPersonClapOrPhantomJumpOnReentry() {
        var group = DanceGroup(), oldIDs = Set<Int>()
        for i in 0..<120 {
            let time = Double(i) / 30
            var left = pose(x: 0.20), right = pose(x: 0.55)
            let reach = Float(min(1, max(0, (time - 1) / 0.2)))
            left[.rightWrist] = SIMD3(0.28 + 0.095 * reach, 0.56, 1)
            right[.leftWrist] = SIMD3(0.47 - 0.095 * reach, 0.56, 1)
            let people = group.read(MotionSample(time: time, bodies: (1.6...2.6).contains(time) ? [] : [left, right]))
            if i == 30 { oldIDs = Set(people.map(\.id)) }
            if i == 110 {
                XCTAssertEqual(people.count, 2)
                XCTAssertTrue(oldIDs.isDisjoint(with: people.map(\.id)))
            }
            XCTAssertFalse(people.flatMap(\.cues).contains { $0.move == .clap || $0.move == .jump })
        }
    }

    func testModelRecognizesFreestyleAndGesturesAcrossSamplingRates() throws {
        let model = try XCTUnwrap(MotionClassifier.bundled)
        for (act, expected) in [(ScriptedDancer.Act.groove, MotionWindow.Action.groove), (.stand, .still), (.walk, .walk),
                                (.wave, .wave), (.claps, .clap), (.armsUp, .armsUp), (.circle, .circle), (.armWave, .armWave), (.kicks, .kicks)] {
            for fps in [10, 15, 24, 30] {
                var dancer = routine(act), window = MotionWindow(), noise = SteadyNoise(191)
                (dancer.jitter, dancer.dropouts) = (0.002, 0.025)
                var hits = 0
                for i in 0..<(fps * 4) {
                    let t = Double(i) / Double(fps)
                    guard let pose = dancer.pose(at: t, noise: &noise), let values = window.append(pose, at: t),
                          let best = try model.classify(values) else { continue }
                    if best.action == expected, best.confidence > 0.83 { hits += 1 }
                }
                XCTAssertGreaterThan(hits, 12, "\(act) at \(fps) fps")
            }
        }
    }

    func testNetworkAddsTwoArmPumpsWithoutMistakingOneRaiseForPumping() throws {
        let model = try XCTUnwrap(MotionClassifier.bundled)
        for pump in [true, false] {
            var group = DanceGroup(model: model), baseline = DanceGroup(model: nil), noise = SteadyNoise(65)
            let dancer = routine(.armsUp)
            var found = 0
            for i in 0..<120 {
                let t = Double(i) / 30
                var pose = dancer.pose(at: t, noise: &noise)!
                if pump {
                    let shift = (-0.42 + 0.35 * sin(Float(t) * 10)) * pose.torso!
                    for wrist in [BodyPose.Joint.leftWrist, .rightWrist] { pose[wrist].y += shift }
                    for elbow in [BodyPose.Joint.leftElbow, .rightElbow] { pose[elbow].y += 0.6 * shift }
                }
                let sample = MotionSample(time: t, bodies: [pose])
                if group.read(sample).first?.lead?.kind == .point { found += 1 }
                XCTAssertNotEqual(baseline.read(sample).first?.lead?.kind, .point)
            }
            if pump { XCTAssertGreaterThan(found, 45) } else { XCTAssertEqual(found, 0) }
        }
    }

    func testAWindowNeverSpansALongOcclusion() {
        var window = MotionWindow()
        let person = pose(x: 0.3)
        for i in 0..<11 { XCTAssertNil(window.append(person, at: Double(i) / 10)) }
        XCTAssertNil(window.append(person, at: 1.5))
        XCTAssertNil(window.append(person, at: 1.4))
        for i in 1...10 { XCTAssertNil(window.append(person, at: 1.5 + Double(i) / 10)) }
        XCTAssertNotNil(window.append(person, at: 2.6))
    }
}

#if os(iOS)
/// The real stream consumer, countdown and cancellation, using three scripted people.
@MainActor
final class DanceStreamTests: XCTestCase {
    func testThreeDancersArriveAndLeavingDiscardsLateFrames() async throws {
        let name = "DanceStreamTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: DanceSession.introduced)
        let source = ScriptedMotionSource(troupe: .named("three"), footage: nil)
        let permission = CameraPermission(current: { .allowed }, ask: { false })
        let session = DanceSession(source: source, permission: permission, defaults: defaults)
        session.announce = { _ in }
        await session.open()
        defer { session.leave() }
        var started = false
        for _ in 0..<160 {
            try await Task.sleep(for: .milliseconds(50))
            _ = session.tick(levels: nil)
            if session.step == .dancing, session.dancerCount == 3, session.floor.dancer.energy > 0.3 {
                started = true
                break
            }
        }
        XCTAssertTrue(started)
        XCTAssertNotNil(session.floor.dancerID)
        session.leave()
        let seen = session.floor.seen
        try await Task.sleep(for: .milliseconds(160))
        XCTAssertEqual(session.step, .over)
        XCTAssertEqual(session.floor.seen, seen)
    }
}
#endif
