import CoreVideo
import Metal
import XCTest
import simd
@testable import Mai

/// Where the dancer is for the stage: numbers, the ways of the hands and the eye. The outline itself is measured in research/space.
final class SpaceDancerTests: XCTestCase {
    private func buffer(_ w: Int = 1080, _ h: Int = 1440) -> CVPixelBuffer {
        var b: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, nil, &b)
        return b!
    }

    // MARK: - The ways of the hands

    /// Writes with a hand at 30 pictures a second and hands out the way after each.
    private func write(_ seconds: Double, noise amount: Float = 0.0015, seen: (Double) -> Bool = { _ in true }, _ path: (Double) -> SIMD2<Float>, each: (Double, HandWay) -> Void = { _, _ in }) -> HandWay {
        var way = HandWay(), noise = SteadyNoise(4)
        for i in 0..<Int(seconds * 30) {
            let t = Double(i) / 30, shake = SIMD2(Float.random(in: -1...1, using: &noise), Float.random(in: -1...1, using: &noise)) * amount
            way.see(seen(t) ? path(t) + shake : nil, scale: 0.2, at: t)
            each(t, way)
        }
        return way
    }
    /// A round letter, one turn a second.
    private func circle(_ t: Double) -> SIMD2<Float> { SIMD2(0.4 + 0.09 * Float(cos(2 * .pi * t)), 0.6 + 0.09 * Float(sin(2 * .pi * t))) }

    func testTheNewestPlaceIsWhereTheHandIs() {
        for (name, path) in [("circle", circle), ("line", { SIMD2(0.1 + 0.5 * Float($0), 0.5) }), ("still", { _ in SIMD2(0.4, 0.5) })] as [(String, (Double) -> SIMD2<Float>)] {
            var worst: Float = 0
            _ = write(1.2, path) { t, way in if t > 0.3 { worst = max(worst, simd_distance(way.now!.at, path(t))) } }
            // At half a height a second, a tenth of a second behind would be 0.05.
            XCTAssertLessThan(worst, name == "still" ? 0.002 : 0.009, name)
        }
    }

    func testAWayIsSmoothAndStaysWhereItIs() {
        var before = [Double: SIMD2<Float>](), moved: Float = 0, off: Float = 0
        let way = write(3, circle) { t, way in
            for case let mark? in way.marks(at: t) where t - mark.time > 0.2 {
                if let old = before[mark.time] { moved = max(moved, simd_distance(old, mark.at)) }
                before[mark.time] = mark.at
                off = max(off, simd_distance(mark.at, self.circle(mark.time)))
            }
        }
        XCTAssertEqual(moved, 0)
        XCTAssertLessThan(off, 0.004)
        let marks = way.marks(at: 2.97).compactMap { $0 }
        XCTAssertEqual(marks.count, 16)
        for (a, b) in zip(marks.dropFirst(), marks.dropFirst(2)) { XCTAssertEqual(a.time - b.time, 0.1, accuracy: 0.001) }
        // On full tenths of a second, whenever the pictures came.
        for mark in marks.dropFirst() { XCTAssertEqual(mark.time * 10, (mark.time * 10).rounded(), accuracy: 1e-6) }
        XCTAssertEqual(marks[4].speed, 2 * .pi * 0.09, accuracy: 0.05)
        XCTAssertTrue(marks.allSatisfy { 2.97 - $0.time < 1.6 })
    }

    func testAHandThatHidesForAMomentStaysOnItsWay() {
        // Three pictures without it, 0.13 seconds.
        let way = write(1.5, seen: { !(0.8..<0.89).contains($0) }, circle)
        XCTAssertFalse(way.marks(at: 1.46).contains { $0 == nil })
    }

    func testAHandThatIsLostStartsAnew() {
        // It comes back somewhere else after half a second.
        let way = write(1.6, seen: { !(0.7..<1.2).contains($0) }) { t in t < 1 ? SIMD2(0.2, 0.3) : SIMD2(0.7, 0.8) }
        let marks = way.marks(at: 1.56)
        XCTAssertEqual(marks.filter { $0 == nil }.count, 1)
        assertNobodyFlies(marks)
    }

    func testCrossedHandsDontPullALineAcrossThePicture() {
        // Vision takes the left for the right hand from one picture to the next.
        let way = write(1.4) { t in SIMD2(t < 0.8 ? 0.2 : 0.6, 0.5 + 0.1 * Float(t)) }
        let marks = way.marks(at: 1.36)
        XCTAssertEqual(marks.filter { $0 == nil }.count, 1)
        assertNobodyFlies(marks)
        // Crossing without a mix-up is one way, not two.
        XCTAssertFalse(write(1.2) { SIMD2(0.2 + 0.4 * Float($0), 0.5) }.marks(at: 1.16).contains { $0 == nil })
    }

    func testOneWrongPictureLeavesNoTrace() {
        let way = write(1.2) { t in abs(t - 0.7) < 0.01 ? SIMD2(0.9, 0.1) : self.circle(t) }
        let marks = way.marks(at: 1.16)
        XCTAssertFalse(marks.contains { $0 == nil })
        for case let mark? in marks { XCTAssertLessThan(simd_distance(mark.at, circle(mark.time)), 0.012) }
    }

    private func assertNobodyFlies(_ marks: [HandWay.Mark?], file: StaticString = #filePath, line: UInt = #line) {
        for (a, b) in zip(marks, marks.dropFirst()) { if let a, let b { XCTAssertLessThan(simd_distance(a.at, b.at), 0.12, file: file, line: line) } }
    }

    func testWaysAreGoneWhenSomebodyLeaves() {
        var tracker = SpaceTracker(), noise = SteadyNoise(2), left = 0.0, dancer = SpaceDancer(picture: buffer())
        let person = ScriptedDancer(parts: [.init(act: .groove, seconds: 4), .init(act: .leave, seconds: 1.2), .init(act: .away, seconds: 4)])
        for i in 0..<Int(person.length * 30) {
            let t = Double(i) / 30, bodies = person.pose(at: t, noise: &noise).map { [$0] } ?? []
            if !bodies.isEmpty { left = t }
            (dancer.time, dancer.place) = (t, tracker.see(MotionSample(time: t, bodies: bodies)))
            var frame = SpaceFrame()
            dancer.fill(&frame)
            let places = (0..<32).map { frame.trail[$0] }.filter { $0.z >= 0 }
            if t > 3 { XCTAssertTrue(places.allSatisfy { $0.z <= 1.6 }) }
            if t > 3, t < 4 { XCTAssertGreaterThan(places.count, 28, "\(t)") }
            if t > left + 1.6 {
                XCTAssertTrue(places.isEmpty, "\(t)")
                for h in 0..<8 { XCTAssertEqual(frame.reach[h], SIMD4(1, 1, -1, -1), "\(t)") }
            }
            if t > left + 0.45 { XCTAssertEqual(frame.dancer.w, 0, accuracy: 0.001, "\(t)") }
        }
        XCTAssertLessThan(left, 6)
    }

    func testReachBoxesMatchTrailsIncludingGapsAndEmptyHands() {
        let emptyBox = SIMD4<Float>(1, 1, -1, -1)
        var dancer = SpaceDancer(picture: buffer())
        dancer.time = 1.56
        var fresh = SpaceFrame()
        dancer.fill(&fresh)
        for h in 0..<8 { XCTAssertEqual(fresh.reach[h], emptyBox) }

        // Left hand has a gap in the middle and stays strictly away from (0, 0) in view coordinates.
        dancer.place.leftWay = write(1.6, noise: 0, seen: { !(0.7..<1.2).contains($0) }) { t in t < 1 ? SIMD2(0.55, 0.65) : SIMD2(0.70, 0.80) }
        // Right hand moves smoothly along a circle.
        dancer.place.rightWay = write(1.6, noise: 0, circle)
        var frame = SpaceFrame()
        frame.view.x = 0.5625
        // Pre-populate a second person's trail (hand 3) with a gap so multi-person reach is checked too.
        frame.trail[3 * HandWay.places + 0] = SIMD4(0.12, 0.25, 0.0, 1.0)
        frame.trail[3 * HandWay.places + 1] = SIMD4(0, 0, -1, 0)
        frame.trail[3 * HandWay.places + 2] = SIMD4(0.28, -0.15, 0.3, 0.8)
        dancer.fill(&frame)

        // Confirm left hand indeed produced a gap and both sides are enclosed without pulling in (0, 0).
        let leftSpots = (0..<HandWay.places).map { frame.trail[$0] }
        XCTAssertTrue(leftSpots.contains { $0.z < 0 })
        XCTAssertGreaterThan(leftSpots.filter { $0.z >= 0 }.count, 2)
        for h in [0, 1, 3] {
            let valid = (0..<HandWay.places).map { frame.trail[h * HandWay.places + $0] }.filter { $0.z >= 0 }
            let expected = SIMD4<Float>(valid.map(\.x).min()!, valid.map(\.y).min()!, valid.map(\.x).max()!, valid.map(\.y).max()!)
            XCTAssertEqual(frame.reach[h], expected, "hand \(h)")
        }
        XCTAssertGreaterThan(frame.reach[0].x, 0.1)
        XCTAssertGreaterThan(frame.reach[0].y, 0.1)
        XCTAssertEqual(frame.reach[3], SIMD4(0.12, -0.15, 0.28, 0.25))
        for h in [2, 4, 5, 6, 7] { XCTAssertEqual(frame.reach[h], emptyBox, "empty hand \(h)") }
    }

    // MARK: - Numbers

    func testNumbersAreInHeightsOfTheView() {
        var tracker = SpaceTracker(), noise = SteadyNoise(2), dancer = SpaceDancer(picture: buffer())
        var person = ScriptedDancer(parts: [.init(act: .stand, seconds: 3)])
        (person.jitter, person.dropouts) = (0, 0)
        for i in 0..<60 { (dancer.time, dancer.place) = (Double(i) / 30, tracker.see(MotionSample(time: Double(i) / 30, bodies: [person.pose(at: Double(i) / 30, noise: &noise)!]))) }
        let body = person.pose(at: 59.0 / 30, noise: &noise)!
        for view: Float in [0.46, 0.5625, 0.75, 1.4] {
            var frame = SpaceFrame()
            frame.view.x = view
            dancer.fill(&frame)
            let k = max(1, view / 0.75)
            XCTAssertEqual(frame.hands[0].x, (body[.leftWrist].x - 0.375) * k, accuracy: 0.004)
            XCTAssertEqual(frame.hands[1].y, (body[.rightWrist].y - 0.5) * k, accuracy: 0.004)
            // The fingers, a little further on than the wrist.
            let fingers = body.point(.leftWrist) + (body.point(.leftWrist) - body.point(.leftElbow)) * 0.28
            XCTAssertEqual(frame.trail[0].x, (fingers.x - 0.375) * k, accuracy: 0.004, "the left hand writes the first trail")
            XCTAssertEqual(frame.trail[0].y, (fingers.y - 0.5) * k, accuracy: 0.004)
            XCTAssertEqual(frame.trail[0].z, 0)
            XCTAssertLessThan(frame.hands[0].x, frame.hands[1].x)
            XCTAssertEqual(frame.dancer.w, 1)
            XCTAssertLessThan(frame.veil.w, frame.feet.y)
            XCTAssertGreaterThan(frame.head.y, frame.dancer.y)
            XCTAssertTrue((0.03...0.09).contains(frame.head.z / k), "\(frame.head.z)")
        }
    }

    func testTheFloorStaysWhereItIsDuringAJump() {
        var tracker = SpaceTracker(), noise = SteadyNoise(2), floors = [Float](), feet = [Float]()
        let person = ScriptedDancer(parts: [.init(act: .stand, seconds: 2), .init(act: .jump, seconds: 1.4), .init(act: .stand, seconds: 1)])
        for i in 0..<Int(person.length * 30) {
            let place = tracker.see(MotionSample(time: Double(i) / 30, bodies: [person.pose(at: Double(i) / 30, noise: &noise)!]))
            if i > 45 { floors.append(place.floor); feet.append(min(place.leftFoot.y, place.rightFoot.y)) }
        }
        XCTAssertGreaterThan(feet.max()! - feet.min()!, 0.05)
        XCTAssertLessThan(floors.max()! - floors.min()!, 0.016)
    }

    // MARK: - The eye

    /// The eye at 60 pictures on screen a second, while the camera delivers 30.
    private func watch(_ act: ScriptedDancer.Act, seconds: Double, jitter: Float = 0.0025) -> [SIMD4<Float>] {
        var tracker = SpaceTracker(), noise = SteadyNoise(6), eye = SpaceEye(), dancer = SpaceDancer(picture: buffer()), seen = -1, all = [SIMD4<Float>]()
        var person = ScriptedDancer(parts: [.init(act: act, seconds: seconds)])
        person.jitter = jitter
        for i in 0..<Int(seconds * 60) {
            let now = Double(i) / 60, index = Int((now - 0.07) * 30)
            while seen < index { seen += 1; let t = Double(seen) / 30; (dancer.time, dancer.place) = (t, tracker.see(MotionSample(time: t, bodies: person.pose(at: t, noise: &noise).map { [$0] } ?? []))) }
            all.append(eye.look(at: seen < 0 ? nil : dancer.pose, view: 0.5, time: now))
        }
        return all
    }

    func testTheEyeFollowsAndNeverShakes() {
        for act in [ScriptedDancer.Act.stand, .nod, .groove, .party] {
            let all = watch(act, seconds: 12).dropFirst(120), x = all.map(\.x)
            let steps = zip(x, x.dropFirst()).map { $1 - $0 }, jerks = zip(steps, steps.dropFirst()).map { abs($1 - $0) }
            // A tenth of a pixel on a phone, from one step to the next. Nobody sees that.
            XCTAssertLessThan(jerks.max()!, 0.00035, "\(act)")
            XCTAssertLessThan(all.map { max(abs($0.x), abs($0.y)) }.max()!, 0.11, "\(act)")
            if act == .party { XCTAssertGreaterThan(x.max()! - x.min()!, 0.04) }
        }
    }

    func testTheEyeComesBackToTheMiddle() {
        var eye = SpaceEye(), dancer = SpaceDancer(picture: buffer()), all = [Float]()
        for i in 0..<(40 * 60) {
            let now = Double(i) / 60
            dancer.time = Double(i / 2) / 30
            (dancer.place.presence, dancer.place.middle, dancer.place.head) = (1, SIMD2(now < 2 ? 0.375 : 0.6, 0.5), SIMD2(now < 2 ? 0.375 : 0.6, 0.8))
            all.append(eye.look(at: dancer.pose, view: 0.6, time: now).x - 0.020 * Float(sin(now * 0.31)))
        }
        XCTAssertGreaterThan(all[(3 * 60)...].max()!, 0.05)
        XCTAssertLessThan(abs(all.last!), 0.006)
    }

    /// Juju dances with one of them and then with the other. The stars must not swing across for that.
    func testTheEyeFollowsEverybodyAndNotWhoseTurnItIs() {
        var eye = SpaceEye(), left = SpaceDancer.Place(), right = SpaceDancer.Place(), all = [Float]()
        (left.presence, left.middle.x, left.head.x) = (1, 0.2, 0.2)
        (right.presence, right.middle.x, right.head.x) = (1, 0.55, 0.55)
        for i in 0..<600 {
            let time = Double(i) / 60, pose = SpaceDancer.Pose(place: i < 300 ? left : right, aspect: 0.75, time: Double(i / 2) / 30, bodies: [], others: [i < 300 ? right : left])
            let x = eye.look(at: pose, view: 0.6, time: time).x - 0.020 * Float(sin(time * 0.31))
            if i > 240 { all.append(x) }
        }
        XCTAssertLessThan(all.max()! - all.min()!, 0.004)
    }

    // MARK: - The feed

    func testFourDancersKeepTheirOwnHandsAcrossFocusAndOrderChanges() throws {
        let stand = ScriptedDancer(parts: [.init(act: .stand, seconds: 4)], jitter: 0, dropouts: 0)
        let lanes: [Float] = [-0.27, -0.09, 0.09, 0.27]
        let cast = ScriptedTroupe(members: lanes.map { .init(dancer: stand, x: $0, size: 0.52) })
        let feed = SpaceFeed(), picture = buffer(48, 64)
        var group = DanceGroup(model: nil), noise = SteadyNoise(8)
        for i in 0..<90 {
            let time = Double(i) / 30
            var poses = cast.bodies(at: time, noise: &noise)
            if (64...66).contains(i) { poses.removeFirst() }
            if i.isMultiple(of: 2) { poses.reverse() }
            let members = group.read(MotionSample(time: time, bodies: poses)).sorted { $0.dancer.centre < $1.dancer.centre }
            guard members.count == 4 else {
                XCTAssertLessThan(i, 10)
                continue
            }
            let focus = i < 60 ? 0 : 3
            feed.follow(members, focus: members[focus].id, at: time)
            feed.put(SpaceDancer(picture: picture, bodies: poses, time: time), at: time + 0.018)
            let dancer = try XCTUnwrap(feed.dancer(at: time + 0.025))
            guard i > 50 else { continue }
            var frame = SpaceFrame()
            frame.view.x = 0.75
            dancer.fill(&frame)
            XCTAssertEqual(frame.people.x, 4)
            XCTAssertEqual(frame.head.x, lanes[focus], accuracy: 0.01)
            XCTAssertEqual(frame.head.x, frame.heads[0].x)
            XCTAssertEqual(frame.feet, frame.steps[0])
            for slot in 0..<4 {
                let x = frame.heads[slot].x
                XCTAssertGreaterThan(frame.heads[slot].w, 0.7)
                XCTAssertEqual((frame.steps[slot].x + frame.steps[slot].z) / 2, x, accuracy: 0.01)
                for hand in (slot * 2)...(slot * 2 + 1) {
                    let box = frame.reach[hand]
                    XCTAssertLessThanOrEqual(box.x, box.z)
                    XCTAssertLessThan(max(abs(box.x - x), abs(box.z - x)), 0.08)
                }
            }
        }
    }

    func testAGroupBecomesOneAndThenLeavesWithoutJoiningTrails() throws {
        var group = DanceGroup(model: nil), noise = SteadyNoise(8)
        let cast = ScriptedTroupe.named("two"), feed = SpaceFeed(), picture = buffer(48, 64)
        for i in 0..<90 {
            let time = Double(i) / 30
            let bodies = cast.bodies(at: time, noise: &noise)
            let poses = i < 30 ? bodies : i < 60 ? [bodies[1]] : []
            let members = group.read(MotionSample(time: time, bodies: poses))
            feed.follow(members, focus: members.first?.id, at: time)
            feed.put(SpaceDancer(picture: picture, time: time), at: time + 0.02)
            let shown = try XCTUnwrap(feed.dancer(at: time + 0.025))
            if i == 29 { XCTAssertEqual(shown.others.count, 1) }
            if i == 55 {
                XCTAssertTrue(shown.others.isEmpty)
                XCTAssertGreaterThan(shown.place.middle.x, 0.375)
                XCTAssertTrue(shown.place.leftWay.marks(at: time).compactMap { $0 }.allSatisfy { $0.at.x > 0.375 })
            }
            if i > 79 { XCTAssertEqual(shown.presence, 0) }
        }
    }

    func testGroupUsesThePicturesTimeAndForgetsStalePoses() throws {
        let feed = SpaceFeed(), picture = buffer(48, 64), cast = ScriptedTroupe.named("two")
        var group = DanceGroup(model: nil), noise = SteadyNoise(2)
        for i in 0...45 {
            let time = Double(i) / 30
            let members = group.read(MotionSample(time: time, bodies: cast.bodies(at: time, noise: &noise)))
            let focus = members.sorted { $0.dancer.centre < $1.dancer.centre }
            feed.follow(members, focus: i == 45 ? focus.last?.id : focus.first?.id, at: time)
        }
        func presented(_ time: Double) throws -> SpaceDancer {
            feed.put(SpaceDancer(picture: picture, time: time), at: time + 0.04)
            return try XCTUnwrap(feed.dancer(at: time + 0.05))
        }
        XCTAssertLessThan(try presented(44.0 / 30).place.middle.x, 0.375)
        XCTAssertGreaterThan(try presented(1.5).place.middle.x, 0.375)
        XCTAssertEqual(try presented(1.6).others.count, 1)
        XCTAssertTrue(try presented(1.7).others.isEmpty)
        feed.clear()
        XCTAssertTrue(try presented(1.5).others.isEmpty)
    }

    func testPicturesComeInAnEvenRhythm() {
        let feed = SpaceFeed()
        var noise = SteadyNoise(3), ready = [(Double, Double)](), shown = [(Double, Double)]()
        // Vision takes between 20 and 45 ms.
        for i in 0..<240 { let t = Double(i) / 30; ready.append((t, max(ready.last?.1 ?? 0, t + 0.035 + Double.random(in: 0.020...0.045, using: &noise)))) }
        var next = 0, last = -1.0
        for i in 0..<(8 * 120) {
            let now = Double(i) / 120
            while next < ready.count, ready[next].1 <= now { feed.put({ var d = SpaceDancer(picture: buffer(4, 4)); d.time = ready[next].0; return d }(), at: ready[next].1); next += 1 }
            if let dancer = feed.dancer(at: now), dancer.time != last { XCTAssertGreaterThan(dancer.time, last); last = dancer.time; shown.append((now, dancer.time)) }
        }
        let steady = shown.filter { $0.0 > 3 }, gaps = zip(steady, steady.dropFirst()).map { $1.0 - $0.0 }
        // Every picture for four refreshes, give or take one.
        XCTAssertGreaterThan(Double(gaps.count { abs($0 - 1 / 30.0) < 0.009 }) / Double(gaps.count), 0.93)
        XCTAssertLessThan(feed.delay, 0.085)
        feed.clear()
        XCTAssertNil(feed.dancer(at: 9))
    }

    func testTheCameraGetsItsPicturesBackWhileNobodyLooks() {
        // Behind Control Centre the stage stands still and the camera goes on.
        final class Kept { weak var picture: CVPixelBuffer? }
        let feed = SpaceFeed()
        var all = [Kept]()
        for i in 0..<60 {
            autoreleasepool {
                let one = Kept(), picture = buffer(8, 8)
                one.picture = picture
                all.append(one)
                var dancer = SpaceDancer(picture: picture)
                dancer.time = Double(i) / 30
                feed.put(dancer, at: dancer.time + 0.06)
            }
        }
        XCTAssertLessThanOrEqual(all.count { $0.picture != nil }, 3)
        // And it goes on with the newest, not with old ones.
        XCTAssertGreaterThan(feed.dancer(at: 59.0 / 30 + 0.07)?.time ?? 0, 1.9)
        // Once the stage has copied it, nobody holds on to the one that's shown either.
        autoreleasepool { _ = feed.dancer(at: 9) }
        XCTAssertNil(feed.dancer(at: 9))
        XCTAssertEqual(all.count { $0.picture != nil }, 0)
    }

    func testTheFeedSaysWhenTheCameraIsGone() {
        let feed = SpaceFeed()
        var silent = [Double]()
        XCTAssertFalse(feed.isSilent(at: 5))
        for i in 0..<(20 * 60) {
            let now = Double(i) / 60
            // Another app takes the camera at four seconds and gives it back at seven. Control Centre is open from ten to fourteen, with the camera on.
            if i.isMultiple(of: 2), !(4..<7).contains(now) { var dancer = SpaceDancer(picture: buffer(8, 8)); dancer.time = now - 0.06; feed.put(dancer, at: now) }
            if (10..<14).contains(now) { continue }
            _ = feed.dancer(at: now)
            if feed.isSilent(at: now) { silent.append(now) }
        }
        XCTAssertEqual(silent.first ?? 0, 4.55, accuracy: 0.12)
        XCTAssertEqual(silent.last ?? 0, 7, accuracy: 0.05)
    }

    func testJointsGoOnForAPictureNobodyLookedAt() {
        var a = BodyPose(), b = BodyPose()
        for joint in BodyPose.Joint.allCases { a[joint] = SIMD3(0.40, 0.5, 0.9); b[joint] = SIMD3(0.42, 0.5, 0.9) }
        XCTAssertEqual(CutLine.guess([(1.0, [a]), (1.0 + 1 / 30.0, [b])], at: 1.0 + 2 / 30.0)[0][.root].x, 0.44, accuracy: 0.0005)
        XCTAssertEqual(CutLine.guess([(1.0, [a]), (1.03, [b])], at: 1.4)[0][.root].x, 0.42)
        XCTAssertTrue(CutLine.guess([], at: 1).isEmpty)
    }

    func testAWarmPhoneLooksForOutlinesLessOftenThanForJoints() {
        XCTAssertEqual(MotionPace.limit(heat: .fair, saver: false, for: .outline), 15)
        XCTAssertEqual(MotionPace.limit(heat: .fair, saver: false), 24)
        var pace = MotionPace(.outline)
        // 25 ms is fine beside the joints, 40 isn't.
        for i in 0..<60 { pace.adjust(after: 0.025, heat: .nominal, saver: false, at: Double(i) / 30) }
        XCTAssertEqual(pace.rate, 30)
        for i in 60..<120 { pace.adjust(after: 0.040, heat: .nominal, saver: false, at: Double(i) / 30) }
        XCTAssertEqual(pace.rate, 15)
    }
}
