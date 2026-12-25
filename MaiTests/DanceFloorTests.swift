import XCTest
import simd
@testable import Mai

final class DanceFloorTests: XCTestCase {
    func testAJumpGetsAJumpRightAway() {
        let cues = dance([(.groove, 4), (.jump, 1.6), (.groove, 3)])
        let jump = cues.first { $0.reply == .jump }
        // Feet leave the floor at 4.44 s. The camera and Vision take 50 ms of what follows.
        XCTAssertLessThan((jump?.time ?? 99) - 4.44, 0.13)
    }

    func testStandingStillEarnsAnInvitationNowAndThen() {
        let cues = dance([(.groove, 4), (.stand, 26)]).filter { $0.reply == .invite }
        XCTAssertTrue((2...4).contains(cues.count), "\(cues)")
        guard cues.count > 1 else { return }
        XCTAssertGreaterThan(cues[0].time, 6)
        XCTAssertGreaterThan(cues[1].time - cues[0].time, 6)
    }

    func testMaiLooksForSomeoneWhoLeftAndGreetsThem() {
        var gone = [Double]()
        let cues = dance([(.groove, 5), (.leave, 1.5), (.away, 4), (.back, 1.5), (.groove, 4)]) { time, floor in if floor.partner.isGone { gone.append(time) } }
        XCTAssertTrue((6...7.6).contains(gone.first ?? 0), "\(gone.first ?? 0)")
        XCTAssertTrue((10.5...12.5).contains(gone.last ?? 0), "\(gone.last ?? 0)")
        XCTAssertEqual(cues.filter { $0.reply == .greet }.count, 1, "\(cues)")
        XCTAssertFalse(cues.contains { $0.reply == .invite })
    }

    func testStatues() {
        var frozen = [Double]()
        _ = dance([(.party, 5), (.freeze, 6), (.party, 3)]) { time, floor in if floor.partner.isFrozen { frozen.append(time) } }
        XCTAssertTrue((5.2...6).contains(frozen.first ?? 0), "\(frozen.first ?? 0)")
        // Not for ever, or it would look broken.
        XCTAssertLessThan((frozen.last ?? 99) - (frozen.first ?? 0), 3.2)
    }

    func testReduceMotionStaysOnTheFloor() {
        let cues = dance([(.party, 20), (.jump, 1.6), (.spin, 1.4), (.freeze, 3), (.walk, 14)], gentle: true) { _, floor in XCTAssertFalse(floor.partner.isFrozen) }
        XCTAssertTrue(cues.contains { $0.reply == .jump })
        XCTAssertFalse(cues.contains { [.hop, .dizzy].contains($0.reply) || $0.reply.step != nil })
        // It still bows back.
        XCTAssertTrue(dance([(.stand, 1), (.nod, 3), (.bow, 3)], gentle: true).contains { $0.reply == .follow(.bow) })
    }

    // MARK: - Left and right

    /// The first answer to somebody, and which side it goes to. Mirrored, they do the same with the other arm.
    private func answer(to act: ScriptedDancer.Act, isMirrored: Bool, _ reply: DancePartner.Reply) -> Float? {
        var floor = DanceFloor(), noise = SteadyNoise(5)
        floor.isOn = true
        let troupe = ScriptedTroupe(members: [.init(dancer: ScriptedDancer(parts: [.init(act: .stand, seconds: 1), .init(act: .nod, seconds: 2), .init(act: act, seconds: 4)]), isMirrored: isMirrored)])
        for i in 0..<210 {
            let time = Double(i) / 30
            floor.see(MotionSample(time: time, bodies: troupe.bodies(at: time, noise: &noise)))
            floor.advance(to: time, levels: nil)
            if let cue = floor.partner.cue, cue.reply == reply { return cue.side }
        }
        return nil
    }

    /// Juju is a mirror. What they do with the arm on the right of the picture, it does on the right.
    func testJujuAnswersOnTheirSide() {
        for (act, reply) in [(ScriptedDancer.Act.wave, DancePartner.Reply.wave), (.lasso, .follow(.helicopter)), (.scratch, .follow(.scratch)), (.sprinkler, .follow(.sprinkler))] {
            XCTAssertEqual(answer(to: act, isMirrored: false, reply), 1, "\(act) with the right arm")
            XCTAssertEqual(answer(to: act, isMirrored: true, reply), -1, "\(act) with the left arm")
        }
    }

    func testJujuSwaysTheirWayAndLooksAtThem() {
        var together: Float = 0, looks = 0, frames = 0
        _ = dance([(.stand, 1), (.groove, 10)]) { time, floor in
            guard time > 2 else { return }
            together += floor.partner.sway * (floor.dancer.centre - 0.375)
            frames += 1
            if floor.partner.gaze.x * (floor.dancer.head.x - floor.standing.x) > 0, floor.partner.gaze.y > 0 { looks += 1 }
        }
        XCTAssertGreaterThan(together / Float(frames), 0.001, "To the same side, not the other one")
        XCTAssertGreaterThan(Double(looks) / Double(frames), 0.98, "Up to their face, whichever side they're on")
    }

    // MARK: - A place in the picture

    func testJujuKeepsClearOfTheOtherFacesEvenWhenTheLeadChanges() {
        let frame = DanceFrame()
        let lead = Dancer(head: SIMD2(0.13, 0.78), headSize: 0.08)
        var other = Dancer(head: SIMD2(0.56, 0.34), headSize: 0.09)
        let solo = DanceSpot(x: 0.55, floor: 0.08, size: 0.24)
        XCTAssertEqual(solo.avoidingFaces(of: [lead], in: frame, current: nil), solo)
        XCTAssertTrue(solo.covers(other))
        let group = solo.avoidingFaces(of: [lead, other], in: frame, current: solo)
        XCTAssertFalse(group.covers(other))
        XCTAssertFalse(group.covers(lead))
        XCTAssertTrue(group.fits(in: frame))
        XCTAssertEqual(group.size, solo.size, accuracy: 0.001)
        // The opposite side looks better to the next lead. There's room to stay put.
        other.head.y = 0.76
        let opposite = DanceSpot(x: 0.52, floor: 0.05, size: 0.25)
        XCTAssertEqual(opposite.avoidingFaces(of: [other, lead], in: frame, current: group), group)
    }

    func testGroupCanDanceAcrossTheWholeWidthOnBothSidesOfAFold() {
        for view: Float in [0.46, 0.75, 1.25, 1.79] {
            let frame = DanceFrame(picture: 0.75, view: view, fold: 0.48...0.52, floor: 0.05)
            let people = [Float(0.12), 0.34, 0.66, 0.88].map { across in
                Dancer(head: SIMD2(frame.left + frame.width * across, frame.bottom + 0.41 * frame.height), headSize: 0.085 * frame.height)
            }
            let centre = DanceSpot(x: 0.375, floor: frame.bottom + 0.05 * frame.height, size: 0.34 * frame.height)
            let spot = centre.avoidingFaces(of: people, in: frame, current: centre)
            XCTAssertGreaterThan(spot.size, 0.1 * frame.height)
            XCTAssertGreaterThanOrEqual(spot.floor, frame.bottom)
            XCTAssertFalse(people.contains(where: spot.covers))
            let half = spot.size * DanceSpot.breadth / 2
            XCTAssertGreaterThanOrEqual(spot.x - half, frame.left)
            XCTAssertLessThanOrEqual(spot.x + half, frame.right)
            XCTAssertTrue(spot.x + half <= frame.fold!.lowerBound || spot.x - half >= frame.fold!.upperBound)
            XCTAssertEqual(spot, centre.avoidingFaces(of: people.reversed(), in: frame, current: nil))
        }
    }

    func testJujuMovesOnceWhenAShorterDancerJoinsInItsSpot() {
        var floor = DanceFloor(), noise = SteadyNoise(8)
        floor.isOn = true
        let stand = ScriptedDancer(parts: [.init(act: .stand, seconds: 5)], jitter: 0, dropouts: 0)
        var first = stand.pose(at: 0, noise: &noise)!, second = first
        let head = second.point(.head)
        for joint in BodyPose.Joint.allCases {
            first[joint].x -= 0.18
            second[joint] = SIMD3((second.point(joint) - head) * 0.6 + SIMD2(0.50, 0.32), second[joint].z)
        }
        let newcomer = Dancer(head: second.point(.head), headSize: second.torso! * 0.42)
        var hops = 0, last = 0
        for i in 0..<150 {
            let time = Double(i) / 30
            let pair = i.isMultiple(of: 2) ? [first, second] : [second, first]
            floor.see(MotionSample(time: time, bodies: i < 30 ? [first] : pair))
            floor.advance(to: time, levels: nil)
            if i == 29 { XCTAssertTrue(floor.spot.covers(newcomer)) }
            if i >= 66 { XCTAssertFalse(floor.standing.covers(newcomer)) }
            if let cue = floor.partner.cue, cue.id != last, cue.reply == .hop { hops += 1; last = cue.id }
        }
        XCTAssertEqual(hops, 1)
    }

    func testMaiNeverStandsInFrontOfAFace() {
        // The closed Duo, a tall phone, half-folded, open, and landscape.
        for view: Float in [0.46, 0.59, 0.80, 1.25, 1.55, 1.79] {
            for (distance, height, seated) in [(Float(2.6), Float(1.72), false), (1.7, 1.72, false), (3.6, 1.95, false), (2.0, 1.1, false), (1.1, 1.72, true)] {
                var covered = 0, frames = 0, outside = 0
                let cues = dance([(.stand, 1.5), (.party, 4), (.walk, 8), (.squat, 1.6)], view: view, distance: distance, height: height, seated: seated, fps: 30) { time, floor in
                    guard time > 0.8 else { return }
                    frames += 1
                    let spot = floor.standing, half = spot.size * 0.56
                    let dancer = floor.dancer, r = dancer.headSize * 0.7
                    // Mai itself, without the room it keeps for steps.
                    if abs(spot.x - dancer.head.x) < half + r, spot.floor + spot.size > dancer.head.y - r { covered += 1 }
                    if spot.x - half < floor.frame.left - 0.001 || spot.x + half > floor.frame.right + 0.001 { outside += 1 }
                }
                XCTAssertLessThan(Double(covered) / Double(frames), 0.02, "view \(view), \(distance) m, \(height) m, seated \(seated)")
                XCTAssertEqual(outside, 0, "view \(view), \(distance) m")
                let hops = cues.filter { $0.reply == .hop }.map(\.time)
                // Eight of these fifteen seconds they wander across the whole room.
                XCTAssertLessThanOrEqual(hops.count, 6, "view \(view), \(distance) m, \(height) m: \(hops)")
                // At the end they lunge back and squat at once, which nobody could see coming.
                let steady = hops.filter { $0 < 13.4 }
                XCTAssertLessThanOrEqual(zip(hops, hops.dropFirst()).count { $0.1 - $0.0 < 0.6 }, 2, "view \(view), \(distance) m: \(hops)")
                XCTAssertLessThanOrEqual(zip(steady, steady.dropFirst()).count { $0.1 - $0.0 < 0.6 }, 1, "view \(view), \(distance) m: \(hops)")
            }
        }
    }

    func testMaiStaysOffTheFold() {
        let fold: ClosedRange<Float> = 0.48...0.52
        // Wherever somebody stands, on both sides of them.
        for view: Float in [0.75, 1.3] {
            let frame = DanceFrame(picture: 0.75, view: view, fold: fold), line = frame.fold!
            for across in stride(from: Float(0.1), through: 0.9, by: 0.05) {
                for side: Float in [-1, 1] {
                    var dancer = Dancer(head: SIMD2(frame.left + across * frame.width, 0.75), headSize: 0.06)
                    (dancer.centre, dancer.floor, dancer.width, dancer.seesFeet) = (dancer.head.x, 0.2, 0.15, true)
                    let spot = DanceSpot.beside(dancer, in: frame, side: side), half = spot.size * DanceSpot.breadth / 2
                    XCTAssertTrue(spot.x + half <= line.lowerBound + 0.001 || spot.x - half >= line.upperBound - 0.001, "\(across), side \(side): \(spot)")
                }
            }
        }
        _ = dance([(.stand, 2), (.groove, 5), (.walk, 14)], view: 1.3, fold: fold) { time, floor in
            guard time > 0.8, let line = floor.frame.fold, floor.standing == floor.spot else { return }
            let half = floor.spot.size * 0.56
            XCTAssertTrue(floor.spot.x + half <= line.lowerBound || floor.spot.x - half >= line.upperBound, "\(time)")
        }
    }

    func testMaiOnlyMovesHouseWhenItHasTo() {
        for view: Float in [0.46, 0.59, 0.75, 1, 1.42, 1.79] {
            for distance: Float in [2.1, 2.6, 3.4] {
                let hops = dance([(.stand, 2), (.groove, 12), (.party, 16), (.nod, 6), (.party, 14)], view: view, distance: distance, fps: 30).filter { $0.reply == .hop }
                XCTAssertLessThanOrEqual(hops.count, 2, "view \(view), \(distance) m: \(hops.map(\.time))")
            }
        }
    }

    func testFeetAtTheEdgeOfThePictureDontConfuseMai() {
        var floor = DanceFloor(), noise = SteadyNoise(21), hops = 0, last = 0
        let dancer = ScriptedDancer(parts: [.init(act: .groove, seconds: 30)])
        floor.frame = DanceFrame(picture: 0.75, view: 0.75)
        floor.isOn = true
        for i in 0..<900 {
            let time = Double(i) / 30
            var pose = dancer.pose(at: time, noise: &noise)!
            if Bool.random(using: &noise) { (pose[.leftAnkle].z, pose[.rightAnkle].z) = (0.1, 0.1) }
            floor.see(MotionSample(time: time, bodies: [pose]))
            floor.advance(to: time, levels: nil)
            if let cue = floor.partner.cue, cue.id != last { last = cue.id; if cue.reply == .hop { hops += 1 } }
        }
        XCTAssertLessThanOrEqual(hops, 1)
    }
}
