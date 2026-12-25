import CoreVideo
import Metal
import simd
import XCTest
#if os(iOS)
import UIKit
#endif
@testable import Mai

final class SpaceTests: XCTestCase {
    // MARK: - What the shaders get

    /// Asks the compiled shader, so a change in Space.h can't go unnoticed.
    func testAFrameIsLaidOutLikeTheOneInTheShaders() throws {
        let library = try Studio.library(XCTUnwrap(MTLCreateSystemDefaultDevice())), p = MTLRenderPipelineDescriptor()
        p.vertexFunction = library.makeFunction(name: "space::quad")
        p.fragmentFunction = library.makeFunction(name: "stardust_back")
        p.colorAttachments[0].pixelFormat = .rgba16Float
        var found: MTLRenderPipelineReflection?
        _ = try library.device.makeRenderPipelineState(descriptor: p, options: [.bindingInfo, .bufferTypeInfo], reflection: &found)
        let buffer = try XCTUnwrap(found?.fragmentBindings.first { $0.index == 0 && $0.type == .buffer } as? any MTLBufferBinding)
        XCTAssertEqual(MemoryLayout<SpaceFrame>.stride, 2624)
        XCTAssertEqual(buffer.bufferDataSize, MemoryLayout<SpaceFrame>.stride)
        XCTAssertLessThan(MemoryLayout<SpaceFrame>.stride, 4096, "more can't go along with a draw call")
        let theirs = Dictionary(uniqueKeysWithValues: try XCTUnwrap(buffer.bufferStructType).members.map { ($0.name, $0.offset) })
        let ours: [(String, PartialKeyPath<SpaceFrame>)] = [("view", \.view), ("time", \.time), ("beat", \.beat), ("sound", \.sound), ("mood", \.mood), ("veil", \.veil), ("eye", \.eye),
                                                            ("colours", \.colours), ("dancer", \.dancer), ("head", \.head), ("hands", \.hands), ("feet", \.feet), ("juju", \.juju), ("trail", \.trail),
                                                            ("people", \.people), ("heads", \.heads), ("steps", \.steps), ("touch", \.touch), ("reach", \.reach)]
        for (name, offset) in theirs {
            let path = try XCTUnwrap(ours.first { $0.0 == name }?.1, "\(name) is new")
            XCTAssertEqual(offset, MemoryLayout<SpaceFrame>.offset(of: path), name)
        }
    }

    func testEveryWorldIsWhole() {
        XCTAssertEqual(Set(SpaceWorld.all.map(\.id)).count, SpaceWorld.all.count)
        XCTAssertEqual(SpaceWorld.unknown.id, "stardust")
        for world in SpaceWorld.all {
            XCTAssertEqual(world.colours.count, 5, world.id)
            XCTAssertFalse(world.name.isEmpty || world.music.isEmpty, world.id)
        }
    }

    func testReduceMotionLeavesNothingThatSlidesOrTrails() {
        var frame = SpaceFrame()
        (frame.eye, frame.hands[0].z, frame.trail[3], frame.reach[0]) = (SIMD4(0.05, 0.02, 0.01, 2), 3, SIMD4(0, 0, 0.3, 2), SIMD4(-0.2, -0.1, 0.2, 0.3))
        frame.rest()
        XCTAssertEqual(frame.eye, SIMD4(0, 0, 0, 2), "the ground stays")
        XCTAssertEqual(frame.hands[0].z, 0)
        XCTAssertLessThan(frame.trail[3].z, 0)
        for h in 0..<8 { XCTAssertEqual(frame.reach[h], SIMD4(1, 1, -1, -1)) }
    }

    func testReduceMotionStopsBothHandsAndLetsNothingBurst() {
        var frame = SpaceFrame()
        (frame.hands[0].z, frame.hands[1].z, frame.touch) = (3, 3, SIMD4(0.1, 0, 0.05, 1))
        frame.rest()
        XCTAssertEqual(frame.hands[0].z, 0)
        XCTAssertEqual(frame.hands[1].z, 0)
        XCTAssertGreaterThan(frame.touch.z, 1.5, "the burst of touching hands is over, and they only glow")
    }

    func testWorldsAreLoadedOnceAndTheAwaitedOnesFirst() {
        var line = SpaceLine(), order = [String]()
        order.append(line.next()?.id ?? "")
        for _ in 0..<100 { line.hurry(.unknown) }
        order.append(line.next()?.id ?? "")
        line.hurry(.unknown)
        while let world = line.next() { order.append(world.id) }
        XCTAssertEqual(order[1], "stardust")
        XCTAssertEqual(order.count, SpaceWorld.all.count)
        XCTAssertEqual(Set(order).count, order.count, "one of them came twice")
    }

    func testAWorldThatFailedIsTriedAgainAfterTheOthers() {
        var line = SpaceLine(Array(SpaceWorld.all.prefix(3))), order = [String]()
        while let world = line.next() {
            order.append(world.id)
            if world == SpaceWorld.all[0] { line.again(world) }
        }
        XCTAssertEqual(order, [0, 1, 2, 0, 0].map { SpaceWorld.all[$0].id }, "three times at most")
    }

    func testTheVeilWaitsForTheFirstWorld() {
        var trust = SpaceTrust()
        trust.see(isCutOut: true, bodies: 1, at: 1)
        XCTAssertEqual(trust.advance(0.5, isLoaded: false), 0)
        XCTAssertEqual(trust.advance(0.09), 0.1, accuracy: 0.001)
        XCTAssertEqual(trust.advance(1), 1)
    }

    #if os(iOS)
    @MainActor private final class Camera: MotionSource {
        let picture = UIView()
        var space: SpaceFeed?
        var film: FrameTap?
        var hears = false
        func start() async throws -> AsyncStream<MotionSample> { AsyncStream { $0.finish() } }
        func stop() {}
    }

    /// The stage in a window, with a camera that delivers what a test gives it.
    @MainActor private final class Theatre {
        let stage = SpaceStage(), director = SpaceDirector(), camera = Camera(), window: UIWindow
        var cue = SpaceStage.Cue(), time = 10.0
        /// The feed lets go of a picture it has shown once. A busy chip takes it later, so somebody has to keep it.
        private var held: SpaceDancer?

        init() async throws {
            window = try UIWindow(windowScene: XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
            window.rootViewController = UIViewController()
            window.isHidden = false
            for surface in [stage.picture, stage.front] {
                surface.frame = CGRect(x: 0, y: 0, width: 72, height: 96)
                window.addSubview(surface)
            }
            cue.isOn = true
            for _ in 0..<500 where camera.space == nil { show(); try await rest() }
            XCTAssertNotNil(camera.space)
        }
        func close() { stage.close(); window.isHidden = true }
        /// A moment for the graphics chip, which is busy on a busy Mac.
        func rest() async throws { try await Task.sleep(for: .milliseconds(10)) }
        func show(_ time: Double? = nil) { self.time = time ?? self.time; stage.show(cue, director, from: camera, at: self.time) }

        /// A new picture of the camera, 30 a second. Everybody in `people` is cut out of it, and nil is one that nobody could cut anybody out of.
        func film(_ people: [SpaceDancer.Place]?) async throws {
            func buffer(_ format: OSType) throws -> CVPixelBuffer {
                var made: CVPixelBuffer?
                CVPixelBufferCreate(nil, 72, 96, format, [kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]] as CFDictionary, &made)
                return try XCTUnwrap(made)
            }
            time += 1.0 / 30
            var dancer = try SpaceDancer(picture: buffer(kCVPixelFormatType_32BGRA), matte: people == nil ? nil : buffer(kCVPixelFormatType_OneComponent8), time: time)
            if let first = people?.first { (dancer.place, dancer.others) = (first, Array(people!.dropFirst())) }
            held = dancer
            camera.space?.put(dancer, at: time)
            show()
            try await rest()
        }
    }

    @MainActor
    func testTheRoomSleepsAfterTwoSecondsAndAWorldOutlastsTheCamera() async throws {
        let theatre = try await Theatre(), stage = theatre.stage, camera = theatre.camera
        defer { theatre.close() }
        theatre.cue.isDancing = true
        theatre.show(11)
        theatre.show(12.99)
        XCTAssertNotNil(camera.space)
        theatre.cue.isFilming = true
        theatre.show(13)
        XCTAssertNotNil(camera.space)
        theatre.cue.isFilming = false
        theatre.show(13.01)
        XCTAssertNil(camera.space)
        theatre.director.hold(nil, .unknown, through: 0.1)
        theatre.show(13.02)
        let feed = try XCTUnwrap(camera.space)
        func deliver() async throws {
            try await theatre.film(nil)
            for _ in 0..<200 where stage.time != theatre.time { theatre.show(); try await theatre.rest() }
            XCTAssertEqual(stage.time, theatre.time)
        }
        try await deliver()
        // Another app takes the camera, or the phone is too hot for it. The world stays all the same.
        let last = theatre.time
        for i in 1...40 { theatre.show(last + Double(i) / 10); if i.isMultiple(of: 10) { try await theatre.rest() } }
        XCTAssertEqual(stage.time, last)
        XCTAssertTrue(camera.space === feed)
        XCTAssertFalse(stage.picture.isHidden)
        try await theatre.rest()
        try await deliver()
        XCTAssertFalse(stage.picture.isHidden)
        stage.close()
        XCTAssertNil(camera.space)
        XCTAssertNil(stage.time)
    }

    /// Everything a phone does to a world while somebody dances, all the way to the picture: they're cut out, lost, and the phone gets as hot as it can.
    @MainActor
    func testTheWorldOutlastsHeatAndGoesWhenNobodyKnowsWherePeopleAre() async throws {
        let theatre = try await Theatre(), stage = theatre.stage
        defer { theatre.close() }
        theatre.director.hold(nil, .unknown, through: 0.6)
        func veil() -> Float { stage.shown?.frame.veil.x ?? 0 }
        for _ in 0..<1500 where veil() < 0.59 { try await theatre.film([]) }
        XCTAssertEqual(veil(), 0.6, accuracy: 0.001)
        // As hot as a phone gets, for ten seconds: fewer details, and the world is still there.
        UserDefaults.standard.set(3, forKey: "MAI_HEAT")
        defer { UserDefaults.standard.removeObject(forKey: "MAI_HEAT") }
        for _ in 0..<300 { try await theatre.film([]) }
        XCTAssertEqual(veil(), 0.6, accuracy: 0.001)
        XCTAssertEqual(stage.shown?.frame.view.w ?? 1, 0.4, accuracy: 0.001)
        XCTAssertFalse(stage.picture.isHidden)
        // Vision has lost them, and nobody knows where people are. Then it's their own room.
        for _ in 0..<600 where veil() > 0 { try await theatre.film(nil) }
        XCTAssertEqual(veil(), 0)
    }

    /// The phone says Reduce Motion, and it has to arrive in what's drawn.
    @MainActor
    func testReduceMotionReachesThePicture() async throws {
        let theatre = try await Theatre(), stage = theatre.stage
        defer { theatre.close() }
        var one = SpaceDancer.Place()
        (one.presence, one.middle.x, one.left.z) = (1, 0.6, 3)
        theatre.director.hold(nil, .unknown, through: 0.6)
        for isGentle in [false, true] {
            theatre.cue.isGentle = isGentle
            for i in 0..<1500 where i < 30 || stage.shown?.frame.veil.x ?? 0 < 0.59 {
                one.leftWay.see(SIMD2(0.3 + 0.1 * Float(sin(theatre.time)), 0.6), scale: 0.2, at: theatre.time)
                try await theatre.film([one])
            }
            let shot = try XCTUnwrap(stage.shown), frame = shot.frame
            XCTAssertEqual(shot.isGentle, isGentle)
            XCTAssertEqual(frame.eye.x == 0, isGentle, "stars slide against each other")
            XCTAssertEqual(frame.hands[0].z == 0, isGentle, "hands throw light")
            XCTAssertEqual(frame.trail.indices.allSatisfy { frame.trail[$0].z < 0 }, isGentle, "and write with it")
        }
    }

    /// The camera has stopped, and the outline is gone after a second. Hands, wings and faces of people who aren't there would stay in the picture for good.
    @MainActor
    func testWhoeverWasInThePictureLeavesWhenTheCameraStops() async throws {
        let theatre = try await Theatre(), stage = theatre.stage
        defer { theatre.close() }
        var one = SpaceDancer.Place(), two = SpaceDancer.Place()
        (one.presence, two.presence, two.head.x) = (1, 1, 0.55)
        theatre.director.hold(nil, .unknown, through: 0.6)
        for _ in 0..<1500 where stage.shown?.frame.people.x != 2 || stage.shown?.frame.veil.x ?? 0 < 0.59 { try await theatre.film([one, two]) }
        XCTAssertEqual(stage.shown?.frame.people.x, 2)
        for _ in 0..<90 { theatre.show(theatre.time + 1.0 / 30); try await theatre.rest() }
        XCTAssertEqual(stage.shown?.frame.people.x, 0)
        XCTAssertEqual(stage.shown?.frame.dancer.w, 0)
        XCTAssertEqual(stage.shown?.frame.veil.x ?? 0, 0.6, accuracy: 0.001, "and the world stays")
    }

    func testNothingIsLeftOfADancerWhoIsGone() {
        var place = SpaceDancer.Place()
        (place.presence, place.left.z, place.floor) = (1, 3, 0.2)
        for i in 0..<30 { place.leftWay.see(SIMD2(0.2 + Float(i) * 0.01, 0.6), scale: 0.2, at: Double(i) / 30) }
        let pose = SpaceDancer.Pose(place: place, aspect: 0.75, time: 29.0 / 30, bodies: [], others: [place])
        var here = SpaceFrame(), gone = SpaceFrame()
        pose.fill(&here)
        XCTAssertGreaterThanOrEqual(here.trail[3].z, 0)
        pose.empty.fill(&gone)
        XCTAssertEqual(gone.dancer.w, 0)
        XCTAssertEqual(gone.people.x, 0)
        XCTAssertEqual(gone.hands[0].z, 0)
        XCTAssertTrue(gone.trail.indices.allSatisfy { gone.trail[$0].z < 0 }, "the light they wrote")
        XCTAssertEqual(gone.veil.w, here.veil.w, "the floor stays where it was")
        XCTAssertEqual(pose.empty.time, pose.time)
    }

    func testAStoredPoseReturnsBothCameraBuffers() throws {
        weak var picture: CVPixelBuffer?, matte: CVPixelBuffer?
        func pose() throws -> SpaceDancer.Pose {
            var a: CVPixelBuffer?, b: CVPixelBuffer?
            CVPixelBufferCreate(nil, 12, 16, kCVPixelFormatType_32BGRA, nil, &a)
            CVPixelBufferCreate(nil, 12, 16, kCVPixelFormatType_OneComponent8, nil, &b)
            picture = try XCTUnwrap(a)
            matte = try XCTUnwrap(b)
            return SpaceDancer(picture: try XCTUnwrap(a), matte: b, time: 42).pose
        }
        let kept = try autoreleasepool { try pose() }
        XCTAssertNil(picture)
        XCTAssertNil(matte)
        XCTAssertEqual(kept.aspect, 0.75)
        XCTAssertEqual(kept.time, 42)
    }
    #endif

    func testTheLightTurnsWhileTheNextWorldOpens() {
        var a = SpaceFrame(), b = SpaceFrame(), shot = SpaceShot()
        a.wear(Array(repeating: SIMD3(1, 0.3, 0), count: 5))
        b.wear(Array(repeating: SIMD3(0, 0.2, 1), count: 5))
        shot.scenes = [(SpaceWorld.all[0], a), (SpaceWorld.unknown, b)]
        func light(_ through: Float) -> SIMD4<Float> { shot.through = through; return shot.frame.colours[2] }
        XCTAssertEqual(light(0.3), SIMD4(1, 0.3, 0, 1))
        XCTAssertEqual(light(0.8), SIMD4(0, 0.2, 1, 1))
        let half = light(0.565)
        XCTAssertTrue(half.x > 0.1 && half.x < 0.9 && half.z > 0.1 && half.z < 0.9, "\(half)")
        XCTAssertEqual(shot.opening, 0)
    }

    // MARK: - What a phone can take

    func testA120HzScreenDrawsAt60UnlessTheCameraHasANewPicture() {
        var budget = SpaceBudget()
        XCTAssertFalse(budget.shouldDraw(after: 1.0 / 120, newPicture: false))
        XCTAssertTrue(budget.shouldDraw(after: 1.0 / 120, newPicture: true))
        XCTAssertTrue(budget.shouldDraw(after: 1.0 / 61, newPicture: false))
        budget.adjust(after: 0, warmth: .critical, saver: false, dt: 1.0 / 120)
        XCTAssertFalse(budget.shouldDraw(after: 1.0 / 60, newPicture: false))
        XCTAssertTrue(budget.shouldDraw(after: 1.0 / 30, newPicture: false))
    }

    /// A party goes on for hours, and phones get hot.
    func testAHotPhoneKeepsItsWorldForAsLongAsTheyDance() {
        for warmth in [EffectsBudget.Warmth.cool, .fair, .serious, .critical] {
            // Up to three times too slow, even for the fewest details.
            for seconds in [0.002, 0.012, 0.050] {
                var budget = SpaceBudget(), drawn = 0.0, last = 0.0
                for i in 0..<(600 * 30) {
                    budget.adjust(after: seconds, warmth: warmth, saver: false, dt: 1.0 / 30)
                    if budget.shouldDraw(after: Double(i) / 30 - last, newPicture: true) { drawn += 1 / Double(budget.keeps); last = Double(i) / 30 }
                }
                XCTAssertGreaterThan(drawn / 600, 9.9, "\(warmth) \(seconds)")
                XCTAssertGreaterThanOrEqual(budget.share, 0.72)
                XCTAssertGreaterThanOrEqual(budget.quality, 0.4)
                XCTAssertGreaterThan(budget.sharpness, 0.6)
            }
        }
    }

    /// What's left at every step, next to a cool phone that keeps up. Measured on a Mac: 0.30 ms for the dancer, 0.40 for a world.
    func testHeatTakesMostOfTheWorkAwayAndNoneOfTheWorld() {
        func work(_ warmth: EffectsBudget.Warmth) -> Double {
            var budget = SpaceBudget(), last = -1.0, kept = 9, work = 0.0
            for i in 0..<600 {
                let time = Double(i) / 60
                budget.adjust(after: 0.005, warmth: warmth, saver: false, dt: 1.0 / 60)
                guard budget.shouldDraw(after: time - last, newPicture: i.isMultiple(of: 2)) else { continue }
                (last, kept) = (time, kept + 1)
                work += 0.30
                if kept >= budget.keeps { kept = 0; work += 0.40 }
            }
            return work
        }
        let cool = work(.cool)
        XCTAssertEqual(work(.fair) / cool, 0.5, accuracy: 0.02)
        XCTAssertLessThan(work(.serious) / cool, 0.38)
        XCTAssertLessThan(work(.critical) / cool, 0.33)
    }

    func testAChangeOfWorldsCostsTheSameAt60And120Hz() {
        func play(_ hz: Int) -> SpaceBudget {
            var budget = SpaceBudget()
            for i in 0..<(hz * 6) {
                let t = Double(i) / Double(hz), flying = (2..<4.6).contains(t)
                let seconds = 0.017 * (0.55 + 0.45 * Double(budget.level)) * (flying ? 2 : 1)
                budget.adjust(after: seconds, warmth: .cool, saver: false, dt: 1 / Double(hz))
            }
            return budget
        }
        let a = play(60), b = play(120)
        XCTAssertTrue(a.isHalved && b.isHalved)
        XCTAssertEqual(a.keeps, b.keeps)
        XCTAssertEqual(a.level, b.level, accuracy: 0.02)
    }

    func testABusyPhoneGivesUpDetailsBeforePictures() {
        var budget = SpaceBudget(), order = [String]()
        for _ in 0..<2000 {
            budget.adjust(after: 0.040, warmth: .cool, saver: false, dt: 1.0 / 60)
            if budget.quality < 0.9, !order.contains("detail") { order.append("detail") }
            if budget.share < 0.9, !order.contains("pixels") { order.append("pixels") }
            if budget.isHalved, !order.contains("half") { order.append("half") }
            if budget.keeps == 2, !order.contains("every other") { order.append("every other") }
            if budget.keeps == 3, !order.contains("every third") { order.append("every third") }
        }
        XCTAssertEqual(order, ["detail", "pixels", "half", "every other", "every third"])
        // And back, once there's plenty of room, but not at the first good moment.
        for _ in 0..<(8 * 60) { budget.adjust(after: 0.004, warmth: .cool, saver: false, dt: 1.0 / 60) }
        XCTAssertGreaterThan(budget.keeps, 1)
        for _ in 0..<(30 * 60) { budget.adjust(after: 0.003, warmth: .cool, saver: false, dt: 1.0 / 60) }
        XCTAssertEqual(budget.keeps, 1)
        XCTAssertFalse(budget.isHalved)
    }

    func testAFastPhoneKeepsEverything() {
        var budget = SpaceBudget()
        for _ in 0..<3000 { budget.adjust(after: 0.005, warmth: .cool, saver: false, dt: 1.0 / 60) }
        XCTAssertEqual(budget.quality, 1)
        XCTAssertEqual(budget.share, 1)
        XCTAssertFalse(budget.isHalved)
        XCTAssertEqual(budget.keeps, 1)
    }

    func testAWarmPhoneStartsLowerAndComesBackSlowly() {
        var budget = SpaceBudget()
        budget.adjust(after: 0.002, warmth: .serious, saver: false, dt: 1.0 / 60)
        XCTAssertLessThan(budget.quality, 0.5)
        XCTAssertLessThan(budget.share, 0.85)
        var before = budget.share
        for _ in 0..<600 {
            budget.adjust(after: 0.002, warmth: .cool, saver: false, dt: 1.0 / 60)
            XCTAssertLessThan(budget.share - before, 0.002, "nobody may see it change")
            before = budget.share
        }
        XCTAssertEqual(budget.share, 1)
        XCTAssertEqual(budget.keeps, 1)
    }

    func testSavingPowerIsHalfOfThePicturesAndFewerDetails() {
        var budget = SpaceBudget()
        budget.adjust(after: 0.002, warmth: .cool, saver: true, dt: 1.0 / 60)
        XCTAssertLessThan(budget.quality, 0.7)
        XCTAssertFalse(budget.shouldDraw(after: 1.0 / 60, newPicture: false))
        XCTAssertTrue(budget.shouldDraw(after: 1.0 / 30, newPicture: false))
    }

    func testLightsBrighterThanWhiteNeverDazzleOrJump() {
        var glow = SpaceGlow(), was: Float = 1, step: Float = 0
        func run(_ screen: Float, isAllowed: Bool) { for _ in 0..<240 { glow.advance(screen, isAllowed: isAllowed, 1 / 60); step = max(step, abs(glow.headroom - was)); was = glow.headroom } }
        run(16, isAllowed: true)
        XCTAssertEqual(glow.headroom, 4, "a screen that can do more shows no more, right in front of a face")
        run(2, isAllowed: true)
        XCTAssertEqual(glow.headroom, 2)
        run(16, isAllowed: false)
        XCTAssertEqual(glow.headroom, 1, "a hot phone and one that saves power stay at white")
        XCTAssertLessThan(step, 0.06)
    }

    // MARK: - Who may see space

    func testTheRoomOnlyGoesWherePeopleAreKnown() {
        func settled(_ isCutOut: Bool, _ bodies: Int) -> Float {
            var trust = SpaceTrust()
            trust.see(isCutOut: isCutOut, bodies: bodies, at: 1)
            for _ in 0..<200 { _ = trust.advance(1 / 60) }
            return trust.given
        }
        XCTAssertEqual(settled(true, 1), 1)
        XCTAssertEqual(settled(true, 0), 1, "an empty cut-out says that nobody is there")
        XCTAssertEqual(settled(false, 2), 0.66, accuracy: 0.001)
        XCTAssertEqual(settled(false, 0), 0)
    }

    func testRoughShapesReachEveryLimbInSight() {
        var body = BodyPose()
        body[.neck] = SIMD3(0.4, 0.7, 1)
        body[.root] = SIMD3(0.4, 0.5, 1)
        body[.leftShoulder] = SIMD3(0.35, 0.68, 1)
        body[.leftElbow] = SIMD3(0.30, 0.75, 1)
        body[.leftWrist] = SIMD3(0.25, 0.85, 1)
        body[.rightWrist] = SIMD3(0.9, 0.9, 0.1)
        let limbs = body.limbs
        XCTAssertEqual(limbs.count, 3)
        XCTAssertTrue(limbs.contains { $0.0.z == 0.25 && $0.0.w == 0.85 })
        XCTAssertTrue(limbs.allSatisfy { $0.1 > 0.03 })
    }

    // MARK: - Steps

    func testAStepIsWhereAFootComesToRest() {
        var steps = SpaceSteps(), frame = SpaceFrame()
        (frame.dancer.w, frame.veil.w) = (1, -0.3)
        func hold(_ x: Float, _ y: Float, from start: Double, for seconds: Double) {
            for i in 0..<Int(seconds * 30) {
                frame.feet = SIMD4(x, y, 0.1, -0.29)
                steps.see(frame, beats: 0, at: start + Double(i) / 30)
            }
        }
        hold(-0.1, -0.29, from: 0, for: 1)
        XCTAssertTrue(steps.all.allSatisfy { $0.w == 0 }, "standing isn't stepping")
        for i in 0..<6 {
            (frame.feet.x, frame.feet.y) = (-0.1 - Float(i) * 0.02, -0.29 + 0.06 * sin(Float(i) / 5 * .pi))
            steps.see(frame, beats: 0, at: 1 + Double(i) / 30)
        }
        hold(-0.2, -0.29, from: 1.2, for: 1)
        let made = steps.all.filter { $0.w != 0 }
        XCTAssertEqual(made.count, 1)
        XCTAssertLessThan(made[0].w, 0, "it was the left one")
        XCTAssertEqual(made[0].x, -0.2, accuracy: 0.03)
        XCTAssertEqual(made[0].y, -0.3)
        XCTAssertEqual(made[0].z, 0.9, accuracy: 0.2)
    }

    func testSwayingTouchesTheFloorOnTheBeatAndADropDoesOnce() {
        var steps = SpaceSteps(), frame = SpaceFrame()
        (frame.dancer.w, frame.mood.y) = (1, 0.5)
        for i in 0..<90 {
            frame.mood.z = i < 45 ? 0 : 1 - Float(i - 45) / 120
            steps.see(frame, beats: Double(i) / 15, at: Double(i) / 30)
        }
        XCTAssertEqual(steps.all.last?.w, 2)
        XCTAssertEqual(steps.all.last?.z ?? 0, 44.0 / 30, accuracy: 0.05)
        XCTAssertEqual(steps.all.dropLast().filter { $0.w != 0 }.count, 4, "five beats, and the drop is one of them")
        XCTAssertTrue(steps.all.dropLast().contains { $0.w < 0 } && steps.all.dropLast().contains { $0.w > 0 }, "feet take turns")
    }

    // MARK: - Echoes

    func testAnEchoIsKeptEveryHalfBeat() {
        var echoes = SpaceEchoes(), slices = [Int](), frame = SpaceFrame()
        frame.dancer.w = 1
        for i in 0..<600 {
            if let slice = echoes.next(frame, beats: Double(i) / 30 + 1020, at: Double(i) / 60) { slices.append(slice) }
        }
        XCTAssertEqual(slices.count, 40)
        XCTAssertEqual(Array(slices.prefix(14)), Array(0..<12) + [0, 1])
        let ages = echoes.ages(beats: 1040, at: 10)
        XCTAssertEqual(ages.count, 12)
        XCTAssertTrue(ages.allSatisfy { $0.w == 1 && $0.x >= 0 && $0.x < 3.1 && $0.y >= 0 && $0.y < 6.2 })
    }

    func testNobodyLeavesNoEcho() {
        var echoes = SpaceEchoes()
        for i in 0..<120 {
            XCTAssertNil(echoes.next(SpaceFrame(), beats: Double(i) / 30, at: Double(i) / 60))
        }
        XCTAssertTrue(echoes.ages(beats: 4, at: 2).allSatisfy { $0.w == 0 })
    }

    // MARK: - Pictures

    /// A grey room with a red person in the middle of it, seen by a camera. One arm is up, so left isn't right and up isn't down.
    private struct Studio {
        let space: SpaceRenderer, boards: SpaceBoards, page: any MTLTexture, room: any MTLTexture, matte: any MTLTexture
        static let width = 270, height = 480

        /// The app's own, or the one test.sh brings along.
        static func library(_ device: any MTLDevice) throws -> any MTLLibrary {
            try ProcessInfo.processInfo.environment["SPACE_LIBRARY"].map { try device.makeLibrary(URL: URL(fileURLWithPath: $0)) } ?? XCTUnwrap(device.makeDefaultLibrary())
        }

        init() throws {
            let device = try XCTUnwrap(MTLCreateSystemDefaultDevice()), queue = try XCTUnwrap(device.makeCommandQueue())
            space = try SpaceRenderer(device: device, queue: queue, library: Self.library(device))
            boards = try XCTUnwrap(SpaceBoards(device, width: Self.width, height: Self.height))
            func texture(_ w: Int, _ h: Int, _ format: MTLPixelFormat) throws -> any MTLTexture {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
                (d.usage, d.storageMode) = ([.renderTarget, .shaderRead], .shared)
                return try XCTUnwrap(device.makeTexture(descriptor: d))
            }
            (page, room, matte) = try (texture(Self.width, Self.height, .bgra8Unorm), texture(270, 480, .bgra8Unorm), texture(270, 480, .r8Unorm))
            var picture = [UInt8](), who = [UInt8]()
            for y in 0..<480 {
                for x in 0..<270 {
                    let isPerson = Self.isPerson(x, y)
                    picture += isPerson ? [40, 50, 190, 255] : [UInt8(90 + x / 4), 128, 140, 255]
                    who.append(isPerson ? 255 : 0)
                }
            }
            room.replace(region: MTLRegionMake2D(0, 0, 270, 480), mipmapLevel: 0, withBytes: picture, bytesPerRow: 270 * 4)
            matte.replace(region: MTLRegionMake2D(0, 0, 270, 480), mipmapLevel: 0, withBytes: who, bytesPerRow: 270)
        }

        /// In the camera's own picture, y down.
        static func isPerson(_ x: Int, _ y: Int) -> Bool { abs(x - 135) < 40 && y > 100 && y < 400 || x > 50 && x < 100 && y > 105 && y < 135 }

        func frame(_ world: SpaceWorld, veil: Float) -> SpaceFrame {
            var f = SpaceFrame()
            f.view = SIMD4(0.5625, 1.0 / 480, 0.2, 1)
            (f.time, f.beat, f.sound, f.mood) = (SIMD4(20, 20, 12, 0.4), SIMD4(0.1, 40.1, 0.02, 2), SIMD4(0.6, 0.5, 0.5, 0.7), SIMD4(0.7, 0.6, 0, 0))
            (f.dancer, f.head, f.feet) = (SIMD4(0, 0, 0.62, 1), SIMD4(0, 0.24, 0.05, 0), SIMD4(-0.05, -0.33, 0.05, -0.33))
            (f.veil.x, f.veil.w, f.eye.w) = (veil, -0.33, world.floor)
            f.wear(world.colours)
            return f
        }

        /// Blue, green, red and alpha, row by row from the top.
        func draw(_ worlds: [SpaceWorld], veil: Float, isRough: Bool = false, through: Float = 0, share: Float = 1, at time: Double = 1, touch: Float = -1, isTaken: Bool = true,
                  isGentle: Bool = false, camera: [any MTLTexture]? = nil, how: SIMD4<Float> = .zero, change: (inout SpaceFrame) -> Void = { _ in }) throws -> [SIMD4<UInt8>] {
            worlds.forEach(space.load)
            let c = try XCTUnwrap(space.queue.makeCommandBuffer())
            boards.fit(270, 480, space.device)
            var shot = SpaceShot()
            shot.scenes = worlds.map { ($0, frame($0, veil: veil)) }
            if touch >= 0 {
                shot.scenes[0].frame.people.x = 2
                shot.scenes[0].frame.touch = SIMD4(0.085, 0, touch, 1)
                for i in [0, 32] { shot.scenes[0].frame.trail[i] = SIMD4(0.085, 0, 0, 0) }
            }
            for i in shot.scenes.indices { change(&shot.scenes[i].frame) }
            (shot.isRough, shot.isGentle, shot.through) = (isRough, isGentle, through)
            let person: [(SIMD4<Float>, Float)] = [(SIMD4(0.28, 0.75, 0.28, 0.2), 0.09)]
            if isTaken { space.take(camera ?? [room], how: how, matte: isRough ? nil : matte, limbs: isRough ? person : [], frame(worlds[0], veil: veil), on: boards, c) }
            if shot.opening > 0 { space.draw(shot, ages: Array(repeating: .zero, count: 12), share: share, at: time, on: boards, c) }
            let pass = MTLRenderPassDescriptor(), size = MTLSize(width: Self.width, height: Self.height, depth: 1)
            pass.colorAttachments[0].texture = page
            (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (.clear, .store)
            let e = try XCTUnwrap(c.makeRenderCommandEncoder(descriptor: pass))
            space.finish(shot, from: boards, onto: size, e)
            space.lens(shot, from: boards, onto: size, e)
            e.endEncoding()
            c.commit()
            c.waitUntilCompleted()
            XCTAssertNil(c.error)
            var bytes = [SIMD4<UInt8>](repeating: .zero, count: Self.width * Self.height)
            page.getBytes(&bytes, bytesPerRow: Self.width * 4, from: MTLRegionMake2D(0, 0, Self.width, Self.height), mipmapLevel: 0)
            return bytes
        }

        /// The camera's own pixel, mirrored.
        func camera(_ x: Int, _ y: Int) -> SIMD4<Int> {
            let u = 269 - x
            return Self.isPerson(u, y) ? SIMD4(40, 50, 190, 255) : SIMD4(90 + u / 4, 128, 140, 255)
        }
    }

    private func distance(_ a: SIMD4<UInt8>, _ b: SIMD4<Int>) -> Int { (0..<4).map { abs(Int(a[$0]) - b[$0]) }.max()! }

    func testHalfSizeRevealRendersDuringOpeningAndClearsWhenOpen() throws {
        let studio = try Studio()
        let during = try studio.draw([.unknown], veil: 0.45)
        XCTAssertTrue(studio.boards.hasReveal)
        XCTAssertGreaterThan(Set(during.map { $0.x / 8 }).count, 6)
        let chest = during[240 * 270 + 135]
        XCTAssertGreaterThan(Int(chest.z), Int(chest.x) + 25)
        _ = try studio.draw([.unknown], veil: 1)
        XCTAssertFalse(studio.boards.hasReveal)
    }

    func testStageWritesAllEightLampPixelsAndAlternatesTextures() throws {
        let studio = try Studio(), boards = studio.boards
        XCTAssertEqual(boards.lamps.count, 2)
        for lamp in boards.lamps {
            XCTAssertEqual(lamp.width, 8)
            XCTAssertEqual(lamp.height, 1)
        }
        _ = try studio.draw([.unknown], veil: 1)
        let first = boards.lit, pixels = boards.lamp.pixels
        XCTAssertEqual(pixels.last?.w, 1, "light_lamp writes the old room's light at (7, 0)")
        XCTAssertTrue(pixels.allSatisfy { $0.min() > -100 && $0.max() < 100 })
        _ = try studio.draw([SpaceWorld.all[0]], veil: 1, at: 1.01)
        XCTAssertNotEqual(first, boards.lit)
        XCTAssertLessThan(simd_distance(pixels[1], boards.lamp.pixels[1]), 0.3)
    }

    func testHoldingHandsStillGlowsAfterFourSeconds() throws {
        let studio = try Studio()
        _ = try studio.draw([.unknown], veil: 1)
        let before = try studio.draw([.unknown], veil: 1)
        let holding = try studio.draw([.unknown], veil: 1, touch: 5)
        let edge = 240 * 270 + 176
        XCTAssertGreaterThan(distance(holding[edge], SIMD4<Int>(truncatingIfNeeded: before[edge])), 3)
    }

    func testBeforeTheRoomGivesWayItIsTheCamerasPictureToThePixel() throws {
        let studio = try Studio(), picture = try studio.draw([.unknown], veil: 0)
        for y in stride(from: 3, to: 480, by: 11) {
            for x in stride(from: 2, to: 270, by: 7) where [-2, 2].allSatisfy({ studio.camera(x + $0, y).z == studio.camera(x, y).z && studio.camera(x, y + $0).z == studio.camera(x, y).z }) {
                XCTAssertLessThanOrEqual(distance(picture[y * 270 + x], studio.camera(x, y)), 1, "\(x) \(y)")
            }
        }
    }

    /// The camera's picture and Vision's mask lie the same way round, or an arm would be a hole in the room somewhere else.
    func testTheOutlineLiesWhereThePersonIs() throws {
        let studio = try Studio(), picture = try studio.draw([.unknown], veil: 1)
        func isRed(_ x: Int, _ y: Int) -> Bool { let c = picture[y * 270 + x]; return Int(c.z) > Int(c.x) + 60 }
        XCTAssertEqual(studio.camera(195, 120).z, 190, "that's the arm")
        XCTAssertTrue(isRed(195, 120), "the arm is gone")
        for (x, y) in [(74, 120), (195, 359), (74, 359)] {
            XCTAssertGreaterThan(distance(picture[y * 270 + x], studio.camera(x, y)), 12, "\(x) \(y) is a hole into the room")
        }
    }

    /// A phone's camera sends light and colour apart, in one of three ways. With the wrong one every face is green or pale.
    func testTheCamerasColoursAreTheRealOnes() throws {
        let studio = try Studio(), colours: [SIMD3<Double>] = [SIMD3(0.75, 0.2, 0.16), SIMD3(0.85, 0.62, 0.5), SIMD3(0.1, 0.35, 0.7), SIMD3(1, 1, 1), SIMD3(0, 0, 0)]
        func plane(_ format: MTLPixelFormat, _ bytes: [UInt8]) throws -> any MTLTexture {
            let t = try XCTUnwrap(studio.space.device.makeTexture(descriptor: .texture2DDescriptor(pixelFormat: format, width: 1, height: 1, mipmapped: false)))
            t.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: bytes, bytesPerRow: 4)
            return t
        }
        for (name, red, blue, isFull, how) in [("video range", 0.2126, 0.0722, false, SIMD4<Float>(1, 0, 0, 0)), ("full range", 0.2126, 0.0722, true, SIMD4(1, 0, 1, 0)), ("BT.601", 0.299, 0.114, true, SIMD4(1, 1, 1, 0))] {
            for c in colours {
                // As the standards write them down.
                let y = red * c.x + (1 - red - blue) * c.y + blue * c.z, cb = (c.z - y) / (2 - 2 * blue), cr = (c.x - y) / (2 - 2 * red)
                func byte(_ v: Double) -> UInt8 { UInt8(min(255, max(0, v.rounded()))) }
                let light = byte(isFull ? y * 255 : 16 + y * 219), wide = isFull ? 255.0 : 224
                let picture = try studio.draw([.unknown], veil: 0, camera: [plane(.r8Unorm, [light]), plane(.rg8Unorm, [byte(128 + cb * wide), byte(128 + cr * wide)])], how: how)
                XCTAssertLessThanOrEqual(distance(picture[240 * 270 + 135], SIMD4(Int(c.z * 255), Int(c.y * 255), Int(c.x * 255), 255)), 4, "\(name) \(c)")
            }
        }
    }

    /// Reduce Motion: the next world opens around the dancer without a flight, so the old one hardly moves until then.
    func testWithReduceMotionAChangeOnlyOpens() throws {
        let studio = try Studio(), worlds = [SpaceWorld.named("whale")!, .unknown]
        _ = try studio.draw([worlds[0]], veil: 1)
        let before = try studio.draw([worlds[0]], veil: 1)
        /// The upper corners, where the next world comes last.
        func moved(_ isGentle: Bool) throws -> Double {
            let picture = try studio.draw(worlds, veil: 1, through: 0.3, isGentle: isGentle)
            return apart(Array(picture[0..<270 * 60]), Array(before[0..<270 * 60]))
        }
        let gentle = try moved(true), usual = try moved(false)
        XCTAssertGreaterThan(usual, gentle * 2 + 1, "usual \(usual), gentle \(gentle)")
    }

    func testAWorldThatIsNotThereYetShowsTheRoom() throws {
        let studio = try Studio(), stranger = SpaceWorld(id: "nowhere", name: "Nowhere", music: "", ground: "none", echoes: 1, colours: SpaceWorld.unknown.colours)
        _ = try studio.draw([.unknown], veil: 1)
        let picture = try studio.draw([stranger], veil: 1)
        XCTAssertLessThanOrEqual(distance(picture[30 * 270 + 20], studio.camera(20, 30)), 1)
        XCTAssertLessThanOrEqual(distance(picture[240 * 270 + 135], studio.camera(135, 240)), 1)
    }

    /// The camera has stopped, so nobody is cut out any more. The world fills their place.
    func testWithoutACameraTheWorldGoesOnAlone() throws {
        let studio = try Studio()
        _ = try studio.draw([.unknown], veil: 1)
        let c = try XCTUnwrap(studio.space.queue.makeCommandBuffer())
        studio.space.empty(studio.boards, studio.frame(.unknown, veil: 1), c)
        c.commit()
        c.waitUntilCompleted()
        let picture = try studio.draw([.unknown], veil: 1, isTaken: false), chest = picture[240 * 270 + 135], corner = picture[30 * 270 + 20]
        XCTAssertGreaterThan(distance(chest, studio.camera(135, 240)), 40, "nobody is left")
        XCTAssertGreaterThan(distance(corner, studio.camera(20, 30)), 12, "and the room isn't back")
    }

    func testEveryWorldTakesTheRoomAndLeavesThePerson() throws {
        let studio = try Studio()
        for world in SpaceWorld.all {
            let picture = try studio.draw([world], veil: 1)
            let corner = picture[30 * 270 + 20], chest = picture[240 * 270 + 135]
            XCTAssertGreaterThan(distance(corner, studio.camera(20, 30)), 12, "\(world.id) still shows the room")
            XCTAssertGreaterThan(Int(chest.z), Int(chest.x) + 25, "\(world.id) lost the red of the shirt")
            XCTAssertGreaterThan(Set(picture.map { $0.x / 8 }).count, 6, "\(world.id) is empty")
        }
    }

    func testWithoutACutOutTheWorldStaysAwayFromPeople() throws {
        let studio = try Studio(), picture = try studio.draw([.all[0]], veil: 0.66, isRough: true)
        for y in stride(from: 130, to: 380, by: 10) {
            for x in stride(from: 105, to: 165, by: 6) {
                let seen = picture[y * 270 + x]
                XCTAssertGreaterThan(Int(seen.z), Int(seen.x) + 60, "\(x) \(y)")
            }
        }
        XCTAssertGreaterThan(distance(picture[12 * 270 + 12], studio.camera(12, 12)), 40, "the room should have opened up here")
    }

    private func apart(_ a: [SIMD4<UInt8>], _ b: [SIMD4<UInt8>]) -> Double {
        zip(a, b).reduce(0) { $0 + Double(distance($1.0, SIMD4<Int>(truncatingIfNeeded: $1.1))) } / Double(a.count)
    }

    /// Stars get softer, but everything stays where it is.
    func testFewerPixelsShowTheSamePicture() throws {
        let studio = try Studio()
        func blocks(_ share: Float) throws -> [SIMD4<Float>] {
            let picture = try studio.draw([.unknown], veil: 1, share: share)
            return (0..<80 * 45).map { i in
                var sum = SIMD4<Float>.zero
                for y in 0..<6 { for x in 0..<6 { sum += SIMD4<Float>(picture[(i / 45 * 6 + y) * 270 + i % 45 * 6 + x]) } }
                return sum / 36
            }
        }
        let whole = try blocks(1)
        for share: Float in [0.99, 0.72] {
            let off = try zip(blocks(share), whole).reduce(0) { $0 + abs($1.0 - $1.1).max() } / Float(whole.count)
            XCTAssertLessThan(off, 5, "\(share)")
        }
    }

    func testEchoesGoFromOneWorldToTheNext() {
        var shot = SpaceShot()
        func world(_ echoes: Float) -> SpaceWorld { SpaceWorld(id: "a", name: "A", music: "", ground: "none", echoes: echoes, colours: []) }
        shot.scenes = [(world(1), SpaceFrame()), (world(0), SpaceFrame())]
        shot.through = 0.25
        XCTAssertEqual(shot.echoes, 0.75)
        shot.isGentle = true
        XCTAssertEqual(shot.echoes, 0)
    }

    func testAChangeEndsOnTheNextWorld() throws {
        let studio = try Studio(), worlds = [SpaceWorld.all[0], .unknown]
        /// The floor mirrors the light of the picture before, so every one is drawn twice.
        func settled(_ worlds: [SpaceWorld], _ through: Float = 0) throws -> [SIMD4<UInt8>] {
            _ = try studio.draw(worlds, veil: 1, through: through)
            return try studio.draw(worlds, veil: 1, through: through)
        }
        let first = try settled([worlds[0]]), last = try settled([worlds[1]])
        XCTAssertGreaterThan(apart(first, last), 20)
        XCTAssertLessThan(try apart(settled(worlds, 0), first), 5)
        XCTAssertLessThan(try apart(settled(worlds, 1), last), 5)
    }

    #if os(iOS)
    // MARK: - Flashes

    /// WCAG 2.3.1: more than three flashes within a second over a quarter of any 10 degrees of what one sees can start a seizure. A flash is light
    /// that goes up and down again by a tenth of the brightest, with the darker side below 0.8. On a phone at 30 cm, 10 degrees are a third of its height.
    /// The most of them in one second. `film` has 30 pictures a second, each 18 by 32 places of linear light.
    private func flashes(_ film: [[Float]]) -> Int {
        let wide = 18, high = 32, side = high / 3
        var turned = Array(repeating: [Int](repeating: 0, count: wide * high), count: film.count)
        for c in 0..<wide * high {
            var low = film[0][c], top = low, way = 0
            for (i, picture) in film.enumerated() {
                let v = picture[c]
                (low, top) = (min(low, v), max(top, v))
                if v - low >= 0.1, low < 0.8, way <= 0 { (turned[i][c], way, top) = (1, 1, v) } else if top - v >= 0.1, v < 0.8, way >= 0 { (turned[i][c], way, low) = (-1, -1, v) }
                if way > 0 { low = v < top - 0.1 ? low : max(low, top - 0.1) } else if way < 0 { top = v > low + 0.1 ? top : min(top, low + 0.1) }
            }
        }
        var most = 0
        for y in stride(from: 0, through: high - side, by: 3) {
            for x in stride(from: 0, through: wide - side, by: 2) {
                var turns = [Int](), last = 0
                for i in film.indices {
                    // Whatever happens within an eighth of a second happens at once.
                    var net = 0
                    for j in max(0, i - 3)...i { for b in y..<y + side { for a in x..<x + side { net += turned[j][b * wide + a] } } }
                    let way = net * 4 >= side * side ? 1 : net * 4 <= -side * side ? -1 : 0
                    if way != 0, way != last { (last, turns) = (way, turns + [i]) }
                }
                for (n, i) in turns.enumerated() { most = max(most, turns[n...].prefix { $0 - i < 30 }.count / 2) }
            }
        }
        return most
    }

    func testFlashesAreCounted() {
        func film(_ hz: Int, _ light: Float, places: Int = 18 * 32) -> [[Float]] { (0..<60).map { i in (0..<18 * 32).map { $0 < places && i * hz * 2 / 30 % 2 == 0 ? light : 0.1 } } }
        XCTAssertEqual(flashes(film(5, 0.9)), 5)
        XCTAssertEqual(flashes(film(2, 0.9)), 2)
        XCTAssertEqual(flashes(film(5, 0.15)), 0, "too weak to be one")
        XCTAssertEqual(flashes(film(5, 0.9, places: 18)), 0, "too small to be one")
    }

    /// The fastest song there is, from its held breath over the drop, as the director hands it to every world.
    @MainActor
    func testNoWorldFlashesMoreThanThreeTimesASecond() throws {
        let studio = try Studio(), song = PaperSong.club(174), drop = song.drops[0]
        let light = (0..<256).map { v -> Float in let x = Float(v) / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        for world in SpaceWorld.all {
            let director = SpaceDirector(look: { _ in SongNature() }, cover: { _ in nil })
            director.choose(world)
            director.isHome = false
            var noise = SteadyNoise(5), film = [[Float]]()
            for i in 0..<Int((drop + 2.2) * 60) {
                let time = Double(i) / 60
                director.hear(SpaceSong(nil), levels: song.levels(at: time, noise: &noise), beats: time * song.bpm / 60, tempo: song.bpm / 60, dance: 0.6, at: time)
                guard time > drop - 0.8, i.isMultiple(of: 2) else { continue }
                XCTAssertEqual(director.world, world)
                let picture = try studio.draw([world], veil: 1, at: time) { director.fill(&$0, next: false, at: time) }
                film.append((0..<18 * 32).map { c in
                    var sum: Float = 0
                    for y in stride(from: 2, to: 15, by: 5) { for x in stride(from: 2, to: 15, by: 5) {
                        let p = picture[(c / 18 * 15 + y) * 270 + c % 18 * 15 + x]
                        sum += 0.0722 * light[Int(p.x)] + 0.7152 * light[Int(p.y)] + 0.2126 * light[Int(p.z)]
                    } }
                    return sum / 9
                })
            }
            XCTAssertLessThanOrEqual(flashes(film), 3, world.id)
        }
    }
    #endif
}
