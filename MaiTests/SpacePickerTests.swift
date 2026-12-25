import simd
import XCTest
@testable import Mai

@MainActor
private final class FakeScenery: SpaceScenery {
    private(set) var worlds = ["supernova", "pulsar", "mirrorball", "midnight", "orrery", "aurora", "velvet", "eclipse", "boombox", "campfire", "twinsuns", "retrosun", "bubblegum", "snowglobe", "fireworks", "stardust"]
        .map { SpaceStop(id: $0, name: $0.capitalized) }
    lazy var place: (from: SpaceStop, to: SpaceStop, through: Double) = (worlds[0], worlds[0], 0)
    private(set) var mixes = [(from: String, to: String, through: Double)](), chosen = [SpaceStop?]()

    func hold(_ from: SpaceStop, _ to: SpaceStop, through: Double) { mixes.append((from.id, to.id, through)); place = (from, to, through) }
    func choose(_ stop: SpaceStop?) { chosen.append(stop); place = (stop ?? worlds[0], stop ?? worlds[0], 0) }
    /// Another song, with this world first.
    func play(_ first: String) { worlds.sort { ($0.id == first ? 0 : 1) < ($1.id == first ? 0 : 1) } }
    func forget() { mixes = [] }
}

/// A finger, an arm and the song take turns in moving the worlds.
@MainActor
final class SpacePickerTests: XCTestCase {
    private let scenery = FakeScenery()
    private var defaults: UserDefaults!, clock = 100.0, said = [String]()

    override func setUp() async throws {
        // Tests may run side by side.
        defaults = UserDefaults(suiteName: "SpacePickerTests-\(getpid())")
        defaults.removePersistentDomain(forName: "SpacePickerTests-\(getpid())")
    }

    override func tearDown() async throws { defaults.removePersistentDomain(forName: "SpacePickerTests-\(getpid())") }

    private func picker() -> SpacePicker {
        let picker = SpacePicker(scenery, defaults: defaults)
        picker.announce = { [unowned self] in said.append($0) }
        run(picker, 0.1)
        return picker
    }

    private func run(_ picker: SpacePicker, _ seconds: Double, fps: Double = 60) {
        for _ in 0..<Int(seconds * fps) { clock += 1 / fps; picker.tick(at: clock) }
    }

    private func swipe(_ picker: SpacePicker, _ way: Double, over seconds: Double = 0.15, speed: Double? = nil) {
        picker.grab()
        for i in 1...Int(seconds * 60) { picker.drag(to: way * Double(i) / (seconds * 60)); run(picker, 1.0 / 60) }
        picker.release(speed: speed ?? way / seconds)
    }

    /// No picture may be far from the one before, whoever moves them.
    private func assertSmooth(_ most: Double = 0.075, line: UInt = #line) {
        for (a, b) in zip(scenery.mixes, scenery.mixes.dropFirst()) {
            func share(_ mix: (from: String, to: String, through: Double), _ id: String) -> Double { (mix.from == id ? 1 - mix.through : 0) + (mix.to == id ? mix.through : 0) }
            for id in Set([a.from, a.to, b.from, b.to]) { XCTAssertLessThan(abs(share(a, id) - share(b, id)), most, "\(a) then \(b)", line: line) }
        }
    }

    // MARK: - The song

    func testNobodyHasToDoAnything() {
        let picker = picker()
        XCTAssertNil(picker.choice)
        XCTAssertFalse(picker.isOpen)
        scenery.place = (.room, scenery.worlds[0], 0.3)
        run(picker, 0.2)
        said = []
        scenery.place.through = 0.8
        run(picker, 0.2)
        XCTAssertEqual(said, ["Supernova"])
        XCTAssertEqual(picker.signs.all.map(\.stop), [1])
        scenery.place = (scenery.worlds[0], scenery.worlds[0], 0)
        run(picker, 1.6)
        XCTAssertEqual(picker.signs.all.count, 1, "Long enough to read")
        run(picker, 2)
        XCTAssertTrue(picker.signs.all.isEmpty, "And then it's gone")
        XCTAssertEqual(said, ["Supernova"], "Once")
        XCTAssertTrue(scenery.mixes.isEmpty, "Space belongs to the song until somebody touches it")
    }

    // MARK: - A finger

    func testASwipeGoesOneFurtherAndStays() {
        let picker = picker()
        swipe(picker, 0.4)
        XCTAssertTrue(picker.isOpen)
        run(picker, 1.5)
        XCTAssertEqual(picker.choice?.id, "pulsar")
        XCTAssertEqual(scenery.chosen.last??.id, "pulsar")
        XCTAssertEqual(said.last, "Pulsar")
        assertSmooth()
        // Another song changes nothing for whoever has chosen.
        scenery.play("aurora")
        run(picker, 5)
        XCTAssertEqual(picker.choice?.id, "pulsar")
        XCTAssertFalse(picker.isOpen, "The wheel goes by itself")
        // Its own world is in front now, and they are where they were.
        XCTAssertEqual(picker.stops.prefix(3).map(\.id), ["room", "aurora", "supernova"])
        XCTAssertEqual(picker.stops.last?.id, "pulsar", "The next best is on the other side")
        XCTAssertEqual(picker.stops[picker.landed].id, "pulsar")
        picker.followTheSong()
        run(picker, 2)
        XCTAssertEqual(picker.stops[picker.landed].id, "aurora")
        XCTAssertNil(picker.choice)
        XCTAssertEqual(scenery.chosen.last, .some(nil))
        assertSmooth()
    }

    func testNothingTradesPlacesUnderAFinger() {
        let picker = picker()
        picker.grab()
        picker.drag(to: 0.3)
        run(picker, 0.2)
        let before = picker.stops
        scenery.play("velvet")
        run(picker, 0.5)
        XCTAssertEqual(picker.stops, before)
        XCTAssertEqual(picker.stops[picker.suggested].id, "velvet", "The note is with the new song already")
        picker.release(speed: 0)
        picker.followTheSong()
        run(picker, 1.5)
        XCTAssertEqual(picker.stops[picker.landed].id, "velvet")
        XCTAssertNil(picker.choice)
        run(picker, 5)
        XCTAssertEqual(picker.stops[1].id, "velvet")
        XCTAssertEqual(picker.landed, 1)
        assertSmooth()
    }

    func testEveryPlanetIsOnTheWheelAndUnderAFinger() {
        for (width, count) in [(320.0, 16), (402, 20), (402, 24), (860, 20)] {
            let orbit = SpaceWheel.Orbit(width: width, count: count)
            for turned in [0, 0.3, 0.5] {
                let offs = (0..<count).map { n in let off = Double(n) - turned; return off > Double(count) / 2 ? off - Double(count) : off }
                for (n, off) in offs.enumerated() {
                    let at = orbit.place(off)
                    XCTAssertGreaterThan(at.x - orbit.radius(off), 12)
                    XCTAssertLessThan(at.x + orbit.radius(off), width - 12)
                    // The one behind the large one in front can't be seen, so it can't be touched.
                    if turned == 0, abs(off) < Double(count) / 2 - 0.5 { XCTAssertEqual(orbit.hit(at, offs), n, "\(width) \(count) \(off)") }
                }
            }
            XCTAssertEqual(orbit.place(1).x - orbit.place(0).x, orbit.step, accuracy: orbit.step * 0.03, "It stays under the finger")
            XCTAssertGreaterThan(orbit.radius(0), 1.5 * orbit.radius(1))
            XCTAssertGreaterThan(orbit.radius(1), 2 * orbit.radius(Double(count) / 2))
            XCTAssertNil(orbit.hit(CGPoint(x: width / 2, y: 90), [0, 1]))
        }
    }

    func testTheSongsOwnPlanetFollowsTheSong() {
        let picker = picker()
        swipe(picker, 0.4)
        run(picker, 1)
        swipe(picker, -0.4)
        run(picker, 1)
        XCTAssertNil(picker.choice)
        XCTAssertEqual(picker.landed, 1)
    }

    func testAFingerCanCatchItAndTurnItAround() {
        let picker = picker()
        swipe(picker, 0.4)
        run(picker, 0.1)
        let before = picker.flight.through
        XCTAssertGreaterThan(before, 0.3)
        picker.grab()
        run(picker, 0.3)
        XCTAssertEqual(picker.flight.through, before, accuracy: 0.001, "It stays under the finger")
        for i in 1...10 { picker.drag(to: -0.03 * Double(i)); run(picker, 1.0 / 60) }
        picker.release(speed: -2)
        run(picker, 1.5)
        XCTAssertEqual(picker.landed, 1)
        assertSmooth()
    }

    func testTwoQuickSwipesGoTwoFurther() {
        let picker = picker()
        swipe(picker, 0.4, over: 0.1)
        run(picker, 0.12)
        swipe(picker, 0.4, over: 0.1)
        run(picker, 2)
        XCTAssertEqual(picker.landed, 3)
        assertSmooth()
    }

    // MARK: - The wheel

    /// There's always another world, whichever way they swipe, and never an end or an empty room.
    func testSwipingNeverComesToAnEnd() {
        for way in [1.0, -1] {
            scenery.choose(nil)
            scenery.forget()
            let picker = picker(), all = Set(scenery.worlds.map(\.id))
            var seen = [picker.stops[picker.landed].id]
            for _ in 0..<(2 * all.count + 3) {
                swipe(picker, 0.4 * way, over: 0.1)
                run(picker, 0.9)
                XCTAssertNotEqual(picker.stops[picker.landed].id, seen.last, "Every swipe goes on")
                seen.append(picker.stops[picker.landed].id)
            }
            XCTAssertEqual(Set(seen), all, "Every world, and not the room")
            XCTAssertEqual(Array(seen.prefix(all.count)), Array(seen.dropFirst(all.count).prefix(all.count)), "Round and round")
            XCTAssertFalse(scenery.mixes.contains { $0.from == "room" || $0.to == "room" })
            XCTAssertFalse(scenery.chosen.contains(.room))
            assertSmooth()
        }
    }

    func testTheBestWorldsAreOnBothSidesOfTheSongs() {
        let names = scenery.worlds.map(\.id), stops = picker().stops.map(\.id)
        XCTAssertEqual([stops[1], stops[2], stops.last, stops[3], stops[stops.count - 2]], [names[0], names[1], names[2], names[3], names[4]])
        XCTAssertEqual(Set(stops.dropFirst()), Set(names))
        XCTAssertEqual(stops[1 + names.count / 2], names.last, "What fits least is on the far side")
        for count in 0...7 {
            let worlds = Array(scenery.worlds.prefix(count))
            XCTAssertEqual(Set(SpacePicker.wheel(worlds)), Set(worlds))
        }
    }

    /// From the first to the last is one step, not all the way back.
    func testItTakesTheShorterWayRound() {
        let picker = picker(), last = picker.stops.count - 1
        picker.go(to: last)
        run(picker, 0.3)
        XCTAssertLessThan(picker.flight.row, 0)
        run(picker, 2)
        XCTAssertEqual(picker.landed, last)
        XCTAssertEqual(picker.flight.offset(of: 1), 1, accuracy: 0.01)
        XCTAssertEqual(picker.flight.offset(of: last - 1), -1, accuracy: 0.01)
        // The song's own passages go that way as well.
        var flight = SpaceFlight(count: 16)
        flight.begin(from: 1, to: 15, through: 0.5)
        XCTAssertEqual(flight.row, -1, accuracy: 0.001)
        flight.begin(from: 15, to: 15, through: 0)
        XCTAssertEqual(flight.row, -2, accuracy: 0.001)
        flight.begin(from: 0, to: 4, through: 0.7)
        XCTAssertEqual(flight.row, 3, accuracy: 0.001, "Out of the room, the wheel stands where it opens")
        XCTAssertEqual(flight.home, 0.3, accuracy: 0.001)
    }

    func testTheWheelRunsOnAndComesToRestOnAPlanet() {
        let picker = picker()
        for i in 1...12 { picker.roll(by: Double(i) * 0.25); run(picker, 1.0 / 60) }
        picker.spin(speed: 15)
        XCTAssertFalse(picker.isRolling)
        run(picker, 3)
        XCTAssertTrue(picker.isOpen, "Time to look around")
        XCTAssertGreaterThan(picker.flight.row, 5.5)
        XCTAssertEqual(picker.flight.row, picker.flight.row.rounded(), accuracy: 0.01)
        XCTAssertEqual(picker.landed, picker.flight.nearest)
        XCTAssertEqual(picker.choice, picker.stops[picker.landed])
        assertSmooth()
        // Three times round, and still every planet has its turn.
        for _ in 0..<12 { for i in 1...10 { picker.roll(by: -Double(i) * 0.3); run(picker, 1.0 / 60) }; picker.spin(speed: -9); run(picker, 0.4) }
        run(picker, 2)
        XCTAssertLessThan(picker.flight.row, -48)
        XCTAssertTrue(picker.stops.indices.contains(picker.landed) && picker.landed > 0)
        XCTAssertTrue(picker.stops.indices.dropFirst().allSatisfy { abs(picker.flight.offset(of: $0)) <= 8.01 })
        // Once round to the same world changes nothing.
        scenery.forget()
        let here = picker.landed
        picker.roll(by: 16.1)
        picker.spin(speed: 0)
        run(picker, 2)
        XCTAssertEqual(picker.landed, here)
        XCTAssertTrue(scenery.mixes.allSatisfy { $0.from == $0.to })
    }

    func testATouchThatWasTakenAwayLetsGoOfTheWheel() {
        let picker = picker()
        picker.roll(by: 2.2)
        run(picker, 0.1)
        picker.spin(speed: 0)
        XCTAssertFalse(picker.isRolling)
        let row = picker.flight.goal
        picker.spin(speed: 30)
        XCTAssertEqual(picker.flight.goal, row, "Only once")
        run(picker, 2)
        XCTAssertEqual(picker.landed, 3)
    }

    func testAHalfHeartedSwipeGoesBack() {
        let picker = picker()
        swipe(picker, 0.3, over: 0.6, speed: 0.1)
        run(picker, 1.5)
        XCTAssertEqual(picker.landed, 1)
        XCTAssertNil(picker.choice)
        swipe(picker, 0.7, over: 0.8, speed: 0.1)
        run(picker, 1.5)
        XCTAssertEqual(picker.landed, 2)
    }

    /// However wildly somebody swipes, nothing large flashes more than three times a second.
    func testALongWayDoesntFlashThroughEveryWorld() {
        let picker = picker()
        run(picker, 0.2)
        scenery.forget()
        picker.go(to: 8)
        run(picker, 2)
        XCTAssertEqual(Set(scenery.mixes.flatMap { [$0.from, $0.to] }), ["supernova", picker.stops[8].id])
        assertSmooth()
        scenery.forget()
        for _ in 0..<12 { swipe(picker, -0.35, over: 0.07); run(picker, 0.05) }
        run(picker, 2)
        XCTAssertEqual(picker.landed, 12, "Twelve back, over the first")
        var last = "", began = [Int]()
        for (i, mix) in scenery.mixes.enumerated() where mix.through > 0.5 && mix.to != last { last = mix.to; began.append(i) }
        // A flash is a change and a change back.
        for start in began { XCTAssertLessThan(began.count { $0 >= start && $0 < start + 60 }, 6, "More than three flashes a second") }
        assertSmooth(0.2)
    }

    func testAFingerOnTheWheelLooksBeforeItFlies() {
        let picker = picker()
        for i in 0...30 { picker.roll(by: Double(i) * 0.3); run(picker, 1.0 / 60) }
        XCTAssertTrue(scenery.mixes.allSatisfy { $0.through == 0 }, "Nothing changes while the finger moves")
        XCTAssertEqual(picker.flight.nearest, 10)
        run(picker, 1.2)
        XCTAssertEqual(picker.flight.from, 10, "It goes along once the finger rests")
        picker.spin(speed: 0)
        run(picker, 1)
        XCTAssertEqual(picker.choice, picker.stops[10])
        XCTAssertGreaterThan(picker.ticks, 7)
        assertSmooth()
    }

    func testWorldsButtonTogglesTheRow() {
        let picker = picker()
        XCTAssertFalse(picker.isOpen)
        picker.toggle()
        XCTAssertTrue(picker.isOpen)
        run(picker, 2.5)
        XCTAssertTrue(picker.isOpen, "Stays open long enough to browse")
        picker.toggle()
        XCTAssertFalse(picker.isOpen)
        picker.toggle()
        XCTAssertTrue(picker.isOpen)
        run(picker, 5)
        XCTAssertFalse(picker.isOpen, "Closes by itself when left alone")
    }

    func testNothingTradesPlacesWhileSomebodyLooksAtTheWheel() {
        let picker = picker()
        picker.toggle()
        // The name has gone, and the wheel is still there.
        run(picker, 3.6)
        XCTAssertTrue(picker.isOpen && picker.signs.all.isEmpty)
        let before = picker.stops
        scenery.play("velvet")
        run(picker, 0.3)
        XCTAssertEqual(picker.stops, before)
        run(picker, 5)
        XCTAssertEqual(picker.stops[1].id, "velvet", "Once nobody sees it")
    }

    func testVoiceOverGoesBothWaysAndHasAllTheTimeItNeeds() {
        let picker = picker()
        picker.isPatient = true
        for (way, world) in [(1, 2), (1, 3), (-1, 2), (-1, 1), (-1, 16), (1, 1)] {
            picker.go(to: picker.flight.neighbour(way))
            run(picker, 2)
            XCTAssertEqual(picker.landed, world)
        }
        run(picker, 30)
        XCTAssertTrue(picker.isOpen)
    }

    // MARK: - The room

    func testOnlyTheirButtonLeadsIntoTheRoomAndAnySwipeLeadsOut() {
        for way in [1.0, -1] {
            let picker = picker()
            picker.go(to: 3)
            run(picker, 2)
            picker.goHome()
            run(picker, 2)
            XCTAssertEqual(picker.choice, .room)
            XCTAssertEqual(picker.landed, 0)
            XCTAssertEqual(picker.flight.home, 1)
            XCTAssertEqual(picker.flight.row, 2, accuracy: 0.01, "The wheel stands still")
            swipe(picker, 0.4 * way)
            run(picker, 2)
            XCTAssertEqual(picker.landed, 3, "Back in the world they came from")
            XCTAssertEqual(picker.flight.home, 0)
            picker.goHome()
            run(picker, 2)
            picker.goHome()
            run(picker, 2)
            XCTAssertNil(picker.choice, "The button again, and the song has the say")
            assertSmooth()
            scenery.choose(nil)
            scenery.forget()
        }
    }

    /// Before the wheel, one swipe too far led into the room, and it was remembered.
    func testARoomNobodyAskedForIsForgotten() {
        defaults.set(true, forKey: "mai.space.home")
        XCTAssertNil(picker().choice)
    }

    func testOnlyTheRoomIsRemembered() {
        let first = picker()
        first.go(to: 0)
        run(first, 2)
        XCTAssertEqual(SpacePicker(scenery, defaults: defaults).choice, .room)
        first.go(to: 7)
        run(first, 2)
        XCTAssertNil(SpacePicker(scenery, defaults: defaults).choice, "Tomorrow the song chooses again")
    }

    // MARK: - From across the room

    private struct Seen { var landed: Int, took = 0 }

    /// Someone dances `act`, and holds an arm out and sweeps it across every `every` seconds.
    private func dance(_ picker: SpacePicker, _ act: ScriptedDancer.Act, _ seconds: Double, arm: Float? = nil, hasOneArm: Bool = false, height: Float = 1.72, distance: Float = 2.6) -> Seen {
        var dancer = ScriptedDancer(parts: [.init(act: act, seconds: seconds)]), reader = DancerReader(), noise = SteadyNoise(4), seen = Seen(landed: 0), had = false
        (dancer.height, dancer.distance, dancer.hasOneArm) = (height, distance, hasOneArm)
        for i in 0..<Int(seconds * 30) {
            let time = Double(i) / 30
            var pose = dancer.pose(at: time, noise: &noise)
            if let arm, time > 1.5, pose != nil { Self.sweep(&pose!, arm, at: time - 1.5) }
            _ = reader.read(MotionSample(time: time, bodies: pose.map { [$0] } ?? []))
            clock += 1.0 / 30
            picker.tick(at: clock, body: reader.dancer.isHere ? reader.body : nil, twist: reader.dancer.twist, isLeading: reader.leads.lead != nil)
            if picker.reach.side != nil, !had { seen.took += 1 }
            had = picker.reach.side != nil
        }
        seen.landed = picker.flight.goal
        return seen
    }

    /// Out to the side for 0.9 seconds, across in 0.4, and down.
    private static func sweep(_ pose: inout BodyPose, _ side: Float, at time: Double) {
        guard time < 1.7, let torso = pose.torso else { return }
        func ease(_ a: Double, _ b: Double) -> Float { let u = Float(min(1, max(0, (time - a) / (b - a)))); return u * u * (3 - 2 * u) }
        let across = 2.2 * ease(0.9, 1.3), up = ease(0, 0.3) - ease(1.4, 1.7)
        let joints: [BodyPose.Joint] = side > 0 ? [.rightShoulder, .rightElbow, .rightWrist] : [.leftShoulder, .leftElbow, .leftWrist]
        let shoulder = pose.point(joints[0]), out = SIMD2<Float>(side * cos(across), 0.03) * torso
        for (joint, long) in [(joints[1], Float(0.56)), (joints[2], 1.10)] {
            let from = pose.point(joint), to = shoulder + out * long
            pose[joint] = SIMD3(from + (to - from) * up, 0.8)
        }
    }

    func testAnArmHeldOutAndSweptAcrossTurnsThePage() {
        for (height, distance) in [(Float(1.72), Float(2.6)), (1.15, 2.2), (1.92, 3.4)] {
            for act in [ScriptedDancer.Act.stand, .nod, .groove] {
                let picker = picker()
                picker.go(to: 5)
                run(picker, 2)
                XCTAssertEqual(dance(picker, act, 4, arm: 1, height: height, distance: distance).landed, 6, "right, \(act), \(height) m")
                run(picker, 2)
                XCTAssertEqual(dance(picker, act, 4, arm: -1, height: height, distance: distance).landed, 5, "left, \(act), \(height) m")
                assertSmooth(0.35)
                scenery.forget()
            }
        }
    }

    func testOneDancerCannotFinishSomebodyElsesSweep() {
        let picker = picker()
        picker.go(to: 5)
        run(picker, 2)
        var noise = SteadyNoise(8)
        let dancer = ScriptedDancer(parts: [.init(act: .stand, seconds: 4)], jitter: 0, dropouts: 0)
        var held = false
        for i in 0..<90 {
            let time = Double(i) / 30
            var body = dancer.pose(at: time, noise: &noise)!
            Self.sweep(&body, 1, at: time)
            clock += 1.0 / 30
            picker.tick(at: clock, body: body, dancerID: time < 0.9 ? 1 : 2)
            if picker.reach.side != nil { held = true }
        }
        XCTAssertTrue(held)
        XCTAssertFalse(picker.flight.isHeld)
        XCTAssertEqual(picker.flight.goal, 5)
    }

    func testOneArmGetsEverywhere() {
        let picker = picker()
        picker.go(to: 15)
        run(picker, 2)
        XCTAssertEqual(dance(picker, .stand, 4, arm: 1, hasOneArm: true).landed, 16)
        run(picker, 2)
        XCTAssertEqual(dance(picker, .stand, 4, arm: 1, hasOneArm: true).landed, 1, "After the last one it starts again")
        let ticks = picker.ticks
        run(picker, 5)
        _ = dance(picker, .stand, 4, arm: 1)
        XCTAssertEqual(picker.ticks, ticks, "A phone on a table would rattle")
        XCTAssertTrue(picker.isShown)
        run(picker, 5)
        XCTAssertFalse(picker.isShown, "Nothing is drawn when there's nothing to see")
    }

    func testNothingInTheDanceTurnsThePage() {
        for (n, act) in ScriptedDancer.Act.allCases.enumerated() {
            for hasOneArm in [false, true] {
                scenery.choose(nil)
                let picker = picker()
                XCTAssertEqual(dance(picker, act, 6, hasOneArm: hasOneArm, height: n.isMultiple(of: 2) ? 1.72 : 1.2).landed, 1, "\(act), one arm \(hasOneArm)")
            }
        }
    }

    func testAnArmThatComesDownAgainChangesNothing() {
        var reach = SpaceReach(), leading = SpaceReach(), events = [SpaceReach.Event](), dancer = ScriptedDancer(parts: [.init(act: .stand, seconds: 4)]), noise = SteadyNoise(2)
        (dancer.jitter, dancer.dropouts) = (0, 0)
        for i in 0..<100 {
            let time = Double(i) / 30
            var pose = dancer.pose(at: time, noise: &noise)!
            let torso = pose.torso!, shoulder = pose.point(.rightShoulder), angle = Float(max(0, time - 1.6) * 2)
            let out = SIMD2<Float>(cos(angle), -sin(angle)) * torso
            pose[.rightElbow] = SIMD3(shoulder + out * 0.56, 0.8)
            pose[.rightWrist] = SIMD3(shoulder + out * 1.1, 0.8)
            XCTAssertNil(leading.advance(pose, twist: 0, isLeading: true, time: time), "That arm belongs to the move they lead")
            if angle < 1.5, let event = reach.advance(pose, twist: 0, isLeading: false, time: time) { events.append(event) }
        }
        XCTAssertEqual(events, [.took, .letGo(pace: 0)])
    }

    // MARK: - Saying so

    func testTheArmIsMentionedTwiceAtMost() {
        let picker = picker()
        for expected in [true, true, false] {
            swipe(picker, 0.4)
            XCTAssertEqual(picker.teaches, expected)
            run(picker, 6)
            XCTAssertFalse(picker.isOpen)
        }
        defaults.removeObject(forKey: SpacePicker.taught)
        _ = dance(picker, .stand, 4, arm: 1)
        run(picker, 4)
        swipe(picker, 0.4)
        XCTAssertFalse(picker.teaches, "They've just done it")
    }
}

/// The picker with the real Director behind it, the way a dance has it.
@MainActor
final class DirectedSpaceTests: XCTestCase {
    private var time = 100.0, song = "One", said = [String]()
    private let suite = "DirectedSpaceTests-\(getpid())"

    override func tearDown() async throws { UserDefaults().removePersistentDomain(forName: suite) }

    private func track(_ title: String) -> Track { Track(id: title, uri: "", title: title, artist: "Somebody", album: nil, durationSeconds: 200, provider: .appleMusic) }

    private func stage(inTheirRoom: Bool = false) throws -> (director: SpaceDirector, space: DirectedSpace, picker: SpacePicker) {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defaults.set(inTheirRoom, forKey: SpacePicker.home)
        let director = SpaceDirector(look: { track in
            var nature = SongNature()
            nature.styles = [StyleBook.index(["One": "hard rock", "Two": "techno", "Three": "bebop"][track.title]!)!: 1]
            return nature
        }, cover: { (_: URL) in nil })
        let space = DirectedSpace(director) { [unowned self] in track(song) }, picker = SpacePicker(space, defaults: defaults)
        picker.announce = { [unowned self] in said.append($0) }
        run(director, picker, 0.5)
        return (director, space, picker)
    }

    private func run(_ director: SpaceDirector, _ picker: SpacePicker, _ seconds: Double, _ see: () -> Void = {}) {
        for _ in 0..<Int(seconds * 60) {
            time += 1.0 / 60
            picker.tick(at: time)
            director.hear(SpaceSong(track(song)), levels: SIMD3(0.5, 0.4, 0.4), beats: time * 2, tempo: 2, dance: 0.4, at: time)
            see()
        }
    }

    /// From zero until the end of the dance there's always a world, through three songs and whatever they choose.
    func testAWorldStaysForTheWholeDance() throws {
        let (director, space, picker) = try stage()
        XCTAssertEqual(director.veil, 0, "Before zero it's their room")
        space.isOn = true
        var home = 1.0
        run(director, picker, 3) { XCTAssertLessThanOrEqual(picker.flight.home, home + 0.001); home = picker.flight.home }
        XCTAssertEqual(home, 0)
        XCTAssertEqual(said, [picker.stops[1].name], "Named once, when they get there")
        func dance(_ seconds: Double) { run(director, picker, seconds) { XCTAssertEqual(director.veil, 1, "\(song), \(time)") } }
        for title in ["One", "Two", "Three"] {
            song = title
            dance(12)
            XCTAssertEqual(director.world, director.suggested)
            XCTAssertEqual(picker.stops[1].id, director.world.id, "The song's own is in front")
            XCTAssertEqual(picker.stops[picker.landed].id, director.world.id)
            picker.go(to: 4)
            let chosen = picker.stops[4].id
            dance(4)
            XCTAssertEqual(director.world.id, chosen)
            picker.followTheSong()
            dance(6)
            XCTAssertEqual(director.world, director.suggested)
        }
        // The dance is over, and the room comes back.
        space.isOn = false
        run(director, picker, 3) { XCTAssertGreaterThanOrEqual(picker.flight.home, home - 0.001); home = picker.flight.home }
        XCTAssertEqual(home, 1)
        XCTAssertEqual(director.veil, 0)
    }

    func testTheirRoomStaysUntilTheyLeaveIt() throws {
        let (director, space, picker) = try stage(inTheirRoom: true)
        space.isOn = true
        run(director, picker, 6) { XCTAssertEqual(director.veil, 0) }
        for isInSpace in [true, false, true] {
            picker.goHome()
            run(director, picker, 5)
            XCTAssertEqual(director.veil, isInSpace ? 1 : 0)
        }
        XCTAssertEqual(director.world, director.suggested)
    }
}

/// Which worlds come next, for people who want another one.
final class SpaceKinTests: XCTestCase {
    private func next(to world: String) -> [String] {
        SpaceWorld.all.map(\.id).filter { $0 != world }.sorted { SpaceKin.distance(world, $0) < SpaceKin.distance(world, $1) }
    }

    func testTheNearestWorldsSoundAlike() {
        for (world, near) in [("supernova", ["whale", "boombox"]), ("eclipse", ["boombox", "pulsar"]), ("pulsar", ["retrosun", "arcade", "eclipse"]), ("mirrorball", ["bubblegum", "powder", "retrosun"]),
                              ("midnight", ["campfire", "orrery", "velvet"]), ("aurora", ["whale"]), ("rain", ["midnight", "velvet"])] {
            for other in near { XCTAssertTrue(next(to: world).prefix(4).contains(other), "\(other) next to \(world): \(next(to: world).prefix(5))") }
        }
    }

    func testTheUnknownAndTheHolidaysComeLast() {
        for world in SpaceWorld.all.map(\.id) where !["snowglobe", "fireworks", "stardust"].contains(world) {
            XCTAssertTrue(next(to: world).prefix(5).allSatisfy { !["snowglobe", "stardust"].contains($0) }, "\(world): \(next(to: world).prefix(5))")
        }
    }

    /// A new world without a place in the table still gets one in the row.
    func testANewWorldIsntLost() { XCTAssertLessThan(SpaceKin.distance("supernova", "something new"), 1) }
}
