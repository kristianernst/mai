import XCTest
import simd
@testable import Mai

/// What Mai does of its own accord, and what it does when somebody leads.
final class DanceTurnsTests: XCTestCase {
    // MARK: - Moves of its own

    func testFreestyleShufflesOnTheBeatAndGivesWayToTheDancer() {
        func routine(_ seed: UInt64) -> [DancePartner.Freestyle] {
            var turns = DanceTurns(isBird: false, isGentle: false, seed: seed)
            var moves = [DancePartner.Freestyle](), changed = 0.0
            // Deliberately skip most exact beat boundaries.
            for frame in 1...700 {
                let time = Double(frame) * 0.07, beats = 2 * time
                let before = turns.freestyle
                let call = turns.next(time, beats: beats, lead: nil, energy: 0.45, isFree: true, isInTheAir: false, isWith: false, dt: 0.07)
                if call != nil { XCTAssertNil(turns.freestyle) }
                guard let move = turns.freestyle, move != before else { continue }
                XCTAssertLessThan(beats - floor(beats), 0.141)
                if before != nil { XCTAssertEqual(floor(beats) - changed, 4) }
                changed = floor(beats)
                XCTAssertNotEqual(moves.last, move)
                moves.append(move)
            }
            let all = DancePartner.Freestyle.allCases
            XCTAssertGreaterThanOrEqual(moves.count, 3 * all.count)
            for start in stride(from: 0, to: moves.count, by: all.count) {
                let bag = moves.dropFirst(start).prefix(all.count)
                XCTAssertEqual(Set(bag).count, bag.count)
            }
            let follow = turns.next(49.1, beats: 98.2, lead: DanceLead(kind: .circle), energy: 0.5, isFree: true, isInTheAir: false, isWith: false, dt: 0.1)
            XCTAssertEqual(follow, .follow(.helicopter, side: 1))
            XCTAssertNil(turns.freestyle)
            return moves
        }
        let moves = routine(42)
        XCTAssertEqual(moves, routine(42))
        XCTAssertNotEqual(moves, routine(87))
    }

    func testFreestyleWaitsForTheEndOfAClappingSequence() {
        var turns = DanceTurns(isBird: false, isGentle: false, seed: 35)
        var resumed = false
        for i in 0...240 {
            let t = Double(i) / 30
            let clapping = (60..<180).contains(i) && i % 15 < 5
            _ = turns.next(t, beats: t * 2, lead: nil, energy: 0.45, isFree: !clapping,
                           isInTheAir: false, isWith: false, dt: 1.0 / 30)
            if (60..<180).contains(i) { XCTAssertNil(turns.freestyle) }
            if i > 180, turns.freestyle != nil { resumed = true }
        }
        XCTAssertTrue(resumed)
    }

    func testFreestyleOnlyWhileDancing() {
        for gentle in [false, true] {
            var moves = Set<DancePartner.Freestyle>()
            _ = dance([(.stand, 4), (.groove, 22), (.away, 8)], gentle: gentle) { time, floor in
                if time < 4 || time > 28 || gentle { XCTAssertNil(floor.partner.freestyle) }
                if let move = floor.partner.freestyle { moves.insert(move) }
            }
            if !gentle { XCTAssertGreaterThanOrEqual(moves.count, 4) }
        }
    }

    func testSomebodyWhoJustDancesSeesAMoveEveryTenSeconds() {
        // Standing and on a chair, near and far, and on a phone that leaves out most of its frames.
        for (act, distance, height, seated, busy) in [(ScriptedDancer.Act.groove, Float(2.6), Float(1.72), false, 0.0), (.groove, 2.2, 1.15, false, 0.3), (.groove, 1.5, 1.72, true, 0.3), (.party, 2.6, 1.72, false, 0.85), (.groove, 3.4, 1.9, false, 0.85)] {
            for bird in [false, true] {
                let steps = dance([(act, 75)], distance: distance, height: height, seated: seated, bird: bird, busy: busy).filter { $0.reply.step != nil }
                let name = "\(act) \(distance) m, seated \(seated), chirp \(bird), \(busy) left out: \(steps)"
                XCTAssertLessThan(steps.first?.time ?? 99, 10, name)
                XCTAssertLessThan(steps.first { $0.reply == .step(.signature(bird: bird)) }?.time ?? 99, 30, name)
                for (a, b) in zip(steps, steps.dropFirst()) {
                    XCTAssertLessThan(b.time - a.time, 13, name)
                    XCTAssertNotEqual(a.reply.step, b.reply.step, name)
                }
                XCTAssertGreaterThanOrEqual(Set(steps.compactMap { $0.reply.step?.rawValue }).count, 7, name)
                XCTAssertTrue(steps.allSatisfy { $0.reply.step!.suited(bird: bird) == $0.reply.step }, name)
            }
        }
    }

    func testGoingAllOutBringsMoreAndBiggerMoves() {
        func steps(_ act: ScriptedDancer.Act) -> [CompanionStep] { dance([(act, 90)]).compactMap(\.reply.step) }
        let calm = steps(.nod), groove = steps(.groove), party = steps(.party)
        XCTAssertLessThan(calm.count, groove.count)
        XCTAssertLessThan(groove.count, party.count)
        XCTAssertTrue(calm.allSatisfy { $0.size != .big }, "\(calm)")
        XCTAssertGreaterThan(party.count { $0.size == .big }, groove.count { $0.size == .big })
    }

    func testEverythingComesUpSoonerOrLater() {
        for bird in [false, true] {
            let seen = Set(dance([(.party, 120), (.groove, 400)], fps: 20, bird: bird).compactMap(\.reply.step))
            let all = Set(CompanionStep.allCases.map { $0.suited(bird: bird) })
            XCTAssertGreaterThan(seen.count, all.count - 6, "chirp \(bird), missing \(all.subtracting(seen))")
        }
    }

    // MARK: - You lead

    func testWhateverYouLeadMaiFollowsAndStopsWhenYouDo() {
        let answers: [(ScriptedDancer.Act, CompanionStep, CompanionStep)] = [
            (.lasso, .helicopter, .hummingbird), (.circle, .helicopter, .hummingbird), (.slide, .moonwalk, .moonwalk), (.robot, .robot, .robot), (.scratch, .scratch, .scratch),
            (.armWave, .wave, .wave), (.hips, .samba, .samba), (.kicks, .charleston, .charleston), (.highKicks, .cancan, .cancan), (.bow, .bow, .bow), (.openTurn, .waltz, .waltz),
            (.headbang, .headbang, .peck), (.point, .disco, .disco), (.sprinkler, .sprinkler, .sprinkler), (.chicken, .penguin, .strut)
        ]
        for (act, stereo, chirp) in answers {
            for bird in [false, true] {
                var held = 0.0
                let cues = dance([(.stand, 1), (.nod, 3), (act, 6), (.nod, 4)], fps: 30, bird: bird) { time, floor in if floor.partner.lead != nil { held = time } }
                let follow = cues.filter { $0.reply.isFollowing && $0.time > 3.8 }
                XCTAssertEqual(follow.first?.reply.step, bird ? chirp : stereo, "\(act)")
                XCTAssertLessThan((follow.first?.time ?? 99) - 4, [.hips, .scratch].contains(act) ? 2.3 : 1.7, "\(act)")
                // One move for as long as it lasts, not a new one every time.
                XCTAssertEqual(follow.count, 1, "\(act) \(follow)")
                XCTAssertTrue((9.2...12.4).contains(held), "\(act) until \(held)")
            }
        }
    }

    func testLeadingWorksOnAChairWithOneArmAndForChildren() {
        for (distance, height, seated, arm) in [(Float(1.5), Float(1.72), true, false), (2.5, 1.7, false, true), (2.2, 1.15, false, false)] {
            for act in [ScriptedDancer.Act.circle, .robot, .scratch, .armWave, .headbang, .bow, .chicken] {
                var dancer = ScriptedDancer(parts: [.init(act: .nod, seconds: 4), .init(act: act, seconds: 5)]), noise = SteadyNoise(5), reader = DancerReader(), found: Double?
                (dancer.distance, dancer.height, dancer.isSeated, dancer.hasOneArm) = (distance, height, seated, arm)
                for i in 0..<Int(dancer.length * 30) {
                    let time = Double(i) / 30
                    _ = reader.read(MotionSample(time: time, bodies: dancer.pose(at: time, noise: &noise).map { [$0] } ?? []))
                    if time > 4, reader.leads.lead?.kind == act.lead { found = found ?? time }
                }
                XCTAssertLessThan((found ?? 99) - 4, 2.4, "\(act), \(height) m, seated \(seated), one arm \(arm)")
            }
        }
    }

    func testALeadComesBeforeEverythingElse() {
        // Mai is about to do something of its own at seven seconds, and in the middle of it at eight.
        for start in [5.5, 6.0, 6.5, 7.0, 7.5, 8] {
            let cues = dance([(.stand, 1), (.groove, start), (.circle, 5), (.groove, 2)])
            let follow = cues.first { $0.reply == .follow(.helicopter) }
            XCTAssertLessThan((follow?.time ?? 99) - start - 1, 1.3, "\(start) \(cues)")
        }
    }

    func testMaiGivesYouATurnAndCheersWhenYouTakeIt() {
        // Finds out what Mai shows first, then does exactly that.
        let shown = dance([(.groove, 60)])
        let call = shown.firstIndex { $0.reply == .invite }!, step = shown[call - 1].reply.step!
        let act = ScriptedDancer.Act.allCases.first { act in act != .lasso && act.lead.flatMap { DanceTurns.step(for: DanceLead(kind: $0), isGentle: false)?.suited(bird: false) } == step }!
        let cues = dance([(.groove, shown[call].time + 1.5), (act, 5), (.groove, 8)])
        let copy = cues.first { $0.reply == .follow(step) }
        XCTAssertNotNil(copy, "\(step) \(cues)")
        XCTAssertTrue(cues.contains { $0.reply == .cheer && $0.time > copy?.time ?? 99 }, "\(cues)")
        // Left alone, Mai waits a good while before it goes on.
        XCTAssertGreaterThan(shown[call + 1].time - shown[call].time, 5)
    }

    func testAnArmThatCirclesIsNotAWave() {
        for act in [ScriptedDancer.Act.circle, .lasso] {
            XCTAssertFalse(dance([(.stand, 1), (.nod, 3), (act, 5)]).contains { $0.reply == .wave }, "\(act)")
        }
        XCTAssertTrue(dance([(.stand, 3), (.wave, 3), (.stand, 2)]).contains { $0.reply == .wave })
    }

    // MARK: - Real-world propeller & moonwalk

    private func customPose(
        rootX: Float = 0.375,
        rootY: Float = 0.50,
        torso: Float = 0.14,
        facing: Float = 1.0,
        leftWrist: SIMD2<Float> = SIMD2(-0.18, -0.78),
        rightWrist: SIMD2<Float> = SIMD2(0.18, -0.78),
        leftAnkleOffset: SIMD2<Float> = SIMD2(-0.22, 0),
        rightAnkleOffset: SIMD2<Float> = SIMD2(0.22, 0),
        dropLeftAnkle: Bool = false,
        dropRightAnkle: Bool = false
    ) -> BodyPose {
        var pose = BodyPose()
        let root = SIMD2(rootX, rootY)
        let neck = root + SIMD2(0, torso)
        let head = neck + SIMD2(0, 0.38 * torso)
        let shoulderHalf = 0.36 * torso * facing
        let lShoulder = neck + SIMD2(-shoulderHalf, -0.07 * torso)
        let rShoulder = neck + SIMD2(shoulderHalf, -0.07 * torso)
        let lWrist = lShoulder + leftWrist * torso
        let rWrist = rShoulder + rightWrist * torso
        let lElbow = (lShoulder + lWrist) * 0.5 + SIMD2(-0.12 * torso, -0.08 * torso)
        let rElbow = (rShoulder + rWrist) * 0.5 + SIMD2(0.12 * torso, -0.08 * torso)
        let lHip = root + SIMD2(-0.18 * torso * facing, 0)
        let rHip = root + SIMD2(0.18 * torso * facing, 0)
        let floorY = rootY - 1.50 * torso
        let lAnkle = SIMD2(rootX + leftAnkleOffset.x * torso, floorY + leftAnkleOffset.y * torso)
        let rAnkle = SIMD2(rootX + rightAnkleOffset.x * torso, floorY + rightAnkleOffset.y * torso)
        let lKnee = (lHip + lAnkle) * 0.5
        let rKnee = (rHip + rAnkle) * 0.5

        func set(_ joint: BodyPose.Joint, _ p: SIMD2<Float>, visible: Bool = true) {
            pose[joint] = SIMD3(p, visible ? 0.85 : 0.1)
        }
        set(.root, root); set(.neck, neck); set(.head, head)
        set(.leftShoulder, lShoulder); set(.leftElbow, lElbow); set(.leftWrist, lWrist)
        set(.rightShoulder, rShoulder); set(.rightElbow, rElbow); set(.rightWrist, rWrist)
        set(.leftHip, lHip); set(.leftKnee, lKnee); set(.leftAnkle, lAnkle, visible: !dropLeftAnkle)
        set(.rightHip, rHip); set(.rightKnee, rKnee); set(.rightAnkle, rAnkle, visible: !dropRightAnkle)
        return pose
    }

    private func runCustom(seconds: Double, fps: Double, bird: Bool = false, poseAt: (Int, Double) -> BodyPose) -> [(time: Double, reply: DancePartner.Reply)] {
        var floor = DanceFloor(isBird: bird)
        floor.frame = DanceFrame(picture: 0.75, view: 0.5)
        floor.isOn = true
        var cues = [(time: Double, reply: DancePartner.Reply)]()
        var last = 0
        for i in 0..<Int(seconds * fps) {
            let time = Double(i) / fps
            floor.see(MotionSample(time: time, bodies: [poseAt(i, time)]))
            floor.advance(to: time, levels: nil)
            if let cue = floor.partner.cue, cue.id != last {
                last = cue.id
                cues.append((time, cue.reply))
            }
        }
        return cues
    }

    func testTwoArmPropellerTriggersHelicopter() {
        for bird in [false, true] {
            let cues = runCustom(seconds: 7.5, fps: 30, bird: bird) { _, time in
                guard time >= 3.0 else { return customPose() }
                let t = Float(time - 3.0)
                let angle = 2 * Float.pi * 1.4 * t
                // Both arms rolling in front of chest / shoulders like a propeller.
                let left = SIMD2(0.06 + 0.24 * cos(angle), -0.18 + 0.22 * sin(angle))
                let right = SIMD2(-0.06 + 0.24 * cos(angle + .pi), -0.18 + 0.22 * sin(angle + .pi))
                return customPose(leftWrist: left, rightWrist: right)
            }
            let expected: CompanionStep = bird ? .hummingbird : .helicopter
            let follow = cues.first { $0.reply == .follow(expected) && $0.time >= 3.0 }
            XCTAssertNotNil(follow, "bird=\(bird) cues=\(cues)")
            XCTAssertLessThan((follow?.time ?? 99) - 3.0, 1.5, "bird=\(bird) cues=\(cues)")
        }
    }

    func testOneArmChestHeightPropellerTriggersHelicopter() {
        for bird in [false, true] {
            let cues = runCustom(seconds: 7.5, fps: 30, bird: bird) { _, time in
                guard time >= 3.0 else { return customPose() }
                let t = Float(time - 3.0)
                let angle = 2 * Float.pi * 1.3 * t
                // Right arm spinning in front of shoulder/chest while left arm rests down.
                let right = SIMD2(0.28 + 0.30 * cos(angle), -0.08 + 0.28 * sin(angle))
                return customPose(rightWrist: right)
            }
            let expected: CompanionStep = bird ? .hummingbird : .helicopter
            let follow = cues.first { $0.reply == .follow(expected) && $0.time >= 3.0 }
            XCTAssertNotNil(follow, "bird=\(bird) cues=\(cues)")
            XCTAssertLessThan((follow?.time ?? 99) - 3.0, 1.5, "bird=\(bird) cues=\(cues)")
        }
    }

    func testDoubleArmPropellerWorksAt15FPS() {
        let cues = runCustom(seconds: 8.0, fps: 15) { _, time in
            guard time >= 3.0 else { return customPose() }
            let t = Float(time - 3.0)
            let angle = 2 * Float.pi * 1.25 * t
            let left = SIMD2(0.05 + 0.24 * cos(angle), -0.15 + 0.22 * sin(angle))
            let right = SIMD2(-0.05 + 0.24 * cos(angle + .pi), -0.15 + 0.22 * sin(angle + .pi))
            return customPose(leftWrist: left, rightWrist: right)
        }
        let follow = cues.first { $0.reply == .follow(.helicopter) && $0.time >= 3.0 }
        XCTAssertNotNil(follow, "15fps cues=\(cues)")
        XCTAssertLessThan((follow?.time ?? 99) - 3.0, 1.8, "15fps cues=\(cues)")
    }

    func testSidewaysHeelPoppingMoonwalkWithAnkleDropoutsTriggersMoonwalk() {
        for fps in [30.0, 15.0] {
            let cues = runCustom(seconds: 8.0, fps: fps) { frame, time in
                guard time >= 3.0 else { return customPose(rootX: 0.20) }
                let t = Float(time - 3.0)
                // Glide sideways across the frame, then back, turned sideways (facing = 0.25 -> twist = 0.75).
                let phase = t.truncatingRemainder(dividingBy: 2.8)
                let u: Float = phase < 1.3 ? phase / 1.3 : max(0, 1 - (phase - 1.5) / 1.3)
                let rootX: Float = 0.20 + 0.30 * u
                // Real moonwalk heel pop: one ankle rises 0.24 torsos onto the toe while the planted foot stays flat.
                let step = sin(2 * Float.pi * 1.2 * t)
                let leftLift: Float = max(0, step) * 0.24
                let rightLift: Float = max(0, -step) * 0.24
                let stride: Float = 0.16 * cos(2 * Float.pi * 1.2 * t)
                // Occasional single-ankle dropouts when legs cross sideways.
                let dropLeft = frame % 11 == 3 || (fps > 20 && frame % 11 == 4)
                let dropRight = frame % 17 == 9
                return customPose(
                    rootX: rootX,
                    facing: 0.25,
                    leftWrist: SIMD2(-0.12, -0.72),
                    rightWrist: SIMD2(0.12, -0.72),
                    leftAnkleOffset: SIMD2(-0.08 + stride, leftLift),
                    rightAnkleOffset: SIMD2(0.08 - stride, rightLift),
                    dropLeftAnkle: dropLeft,
                    dropRightAnkle: dropRight
                )
            }
            let follow = cues.first { $0.reply == .follow(.moonwalk) && $0.time >= 3.0 }
            XCTAssertNotNil(follow, "fps=\(fps) moonwalk cues=\(cues)")
            XCTAssertLessThan((follow?.time ?? 99) - 3.0, 1.5, "fps=\(fps) moonwalk cues=\(cues)")
            XCTAssertFalse(cues.contains { $0.reply == .follow(.waltz) }, "fps=\(fps) openTurn stole moonwalk: \(cues)")
            XCTAssertFalse(cues.contains { $0.reply == .jump }, "fps=\(fps) jump stole moonwalk: \(cues)")
        }
    }

    func testNormalWalkingAndOrdinaryDancingNeverTriggerCircleOrSlideLeads() {
        for (height, distance) in [(Float(1.72), Float(2.6)), (1.1, 2.4), (1.95, 3.6)] {
            var dancer = ScriptedDancer(parts: [
                .init(act: .stand, seconds: 3),
                .init(act: .walk, seconds: 14),
                .init(act: .groove, seconds: 10),
                .init(act: .party, seconds: 10),
                .init(act: .wave, seconds: 4)
            ])
            (dancer.height, dancer.distance) = (height, distance)
            var reader = DancerReader(), noise = SteadyNoise(42)
            for i in 0..<Int(dancer.length * 30) {
                let time = Double(i) / 30
                _ = reader.read(MotionSample(time: time, bodies: dancer.pose(at: time, noise: &noise).map { [$0] } ?? [], aspect: dancer.aspect))
                if let lead = reader.leads.lead {
                    XCTAssertNotEqual(lead.kind, .circle, "False .circle at \(time)s for \(height)m")
                    XCTAssertNotEqual(lead.kind, .slide, "False .slide at \(time)s for \(height)m")
                }
            }
        }
    }
}
