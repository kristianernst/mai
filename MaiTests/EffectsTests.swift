import XCTest
import simd
@testable import Mai

/// The light, dust and confetti of the dance.
final class EffectsTests: XCTestCase {
    private let scene = CompanionScene(), place = EffectsPlace.alone(bird: false)

    private func moment(_ kind: DanceMoment.Kind, _ id: Int = 1, age: Float = 0, progress: Float = 0, strength: Float = 1) -> DanceMoment {
        DanceMoment(id: id, kind: kind, age: age, progress: progress, strength: strength)
    }

    private func run(_ effects: inout DanceEffects, _ seconds: Double, _ moment: DanceMoment? = nil, heat: Float = 0, isGentle: Bool = false) {
        for _ in 0..<Int((seconds * 60).rounded()) {
            effects.advance(moment, heat: heat, genre: .rock, scene: scene, place: place, isGentle: isGentle, dt: 1 / 60)
        }
    }

    // MARK: - Moments

    func testNothingAtAllWhileNothingHappens() {
        for stage in [DanceEffects.Stage.alone, .together] {
            var effects = DanceEffects(stage)
            run(&effects, 5)
            XCTAssertTrue(effects.isIdle)
            XCTAssertTrue(EffectsPicture(effects, genre: .rock, juju: place, scene: scene).isEmpty)
        }
    }

    func testDustGoesOnSettlingWhileTheNextMoveBegins() {
        var effects = DanceEffects(.together)
        run(&effects, 0.1, moment(.land, 1))
        run(&effects, 0.3, moment(.spin, 2, progress: 0.4))
        XCTAssertTrue(effects.traces.map(\.kind) == [.land, .spin])
        run(&effects, 4)
        XCTAssertTrue(effects.traces.isEmpty)
    }

    func testALandingDoesNotStartTheHelicopterAgain() throws {
        var effects = DanceEffects(.together)
        run(&effects, 0.8, moment(.helicopter, 1, progress: 0.3))
        run(&effects, 0.12, moment(.land, 2))
        run(&effects, 0.5, moment(.helicopter, 1, progress: 0.6))
        let flights = effects.traces.filter { $0.kind == .helicopter }
        XCTAssertTrue(flights.count == 1)
        XCTAssertTrue(flights.first?.ended == nil)
        XCTAssertTrue(try XCTUnwrap(flights.first).progress == 0.6)
        run(&effects, 0.5)
        XCTAssertTrue(effects.traces.first { $0.kind == .helicopter }?.ended != nil)
        run(&effects, 2)
        XCTAssertTrue(effects.isIdle)
    }

    func testAFreezeHoldsEverythingInTheAir() throws {
        var effects = DanceEffects(.together)
        run(&effects, 0.3, moment(.land, 1))
        run(&effects, 0.4, moment(.freeze, 2))
        let held = effects.clock
        run(&effects, 3, moment(.freeze, 2))
        XCTAssertTrue(effects.clock - held < 0.1)
        XCTAssertTrue(effects.traces.contains { $0.kind == .land })
        run(&effects, 6)
        XCTAssertTrue(effects.isIdle)
    }

    func testItKeepsWhatIsStillGoingOn() {
        var effects = DanceEffects(.together)
        run(&effects, 0.1, moment(.helicopter, 1, progress: 0.5))
        for id in 2..<40 {
            run(&effects, 0.04, moment(.stomp, id))
            run(&effects, 0.02, moment(.helicopter, 1, progress: 0.5))
        }
        XCTAssertTrue(effects.traces.count <= DanceEffects.limit)
        XCTAssertTrue(effects.traces.contains { $0.kind == .helicopter })
    }

    // MARK: - Restraint

    func testOnlyBigMovesCountOnTheMainStage() {
        for kind in DanceMoment.Kind.allCases {
            var effects = DanceEffects(.alone)
            run(&effects, 0.1, moment(kind, strength: 0.3), heat: 1)
            XCTAssertTrue(effects.heat == .zero)
            let isBig = [.helicopter, .spin, .drop, .stomp].contains(kind)
            XCTAssertTrue(effects.traces.isEmpty == !isBig)
            XCTAssertTrue(effects.traces.allSatisfy { $0.strength <= 0.62 })
        }
    }

    func testReduceMotionGetsAGlowAndNoParticles() {
        for kind in DanceMoment.Kind.allCases {
            var effects = DanceEffects(.together)
            run(&effects, 3, moment(kind), heat: 1, isGentle: true)
            effects.see([.cheer, .land(1), .clap(.zero, 1)], of: Dancer(), juju: moment(.cheer), genre: .rock)
            effects.spin(1, of: Dancer(), genre: .rock)
            XCTAssertTrue(effects.traces.isEmpty)
            XCTAssertTrue(effects.heat.max() > 0.1)
            // Embers rise from 0.3 on.
            XCTAssertTrue(effects.heat.max() < 0.3)
        }
    }

    func testHeatBuildsUpQuicklyAndCoolsSlowly() {
        var effects = DanceEffects(.together)
        run(&effects, 1.5, heat: 1)
        XCTAssertTrue(effects.heat.x > 0.85)
        run(&effects, 1.5)
        XCTAssertTrue(effects.heat.x > 0.3)
        run(&effects, 12)
        XCTAssertTrue(effects.heat == .zero)
    }

    func testBigLightStaysBelowThreeASecond() {
        for step in [0.08, 0.15, 0.25, 0.34] {
            var effects = DanceEffects(.together), rises = [Double](), last: Float = 0, bright = [Double]()
            var time = 0.0, id = 0
            for frame in 0..<600 {
                if Double(id) * step <= time { id += 1 }
                effects.advance(moment(.stomp, id), heat: 0, genre: .rock, scene: scene, place: place, dt: 1 / 60)
                if effects.glow.flash > last + 0.02 { rises.append(time) }
                last = effects.glow.flash
                if let newest = effects.traces.last, newest.light == 1, abs(newest.born - effects.clock) < 0.001 { bright.append(time) }
                time = Double(frame + 1) / 60
            }
            for times in [rises, bright] {
                XCTAssertTrue(times.count > 5)
                for i in 3..<times.count { XCTAssertTrue(times[i] - times[i - 3] > 1) }
            }
        }
    }

    // MARK: - The person

    func testConfettiRainsOnceBothCheer() {
        var effects = DanceEffects(.together)
        run(&effects, 1)
        effects.see([.cheer], of: Dancer(), juju: nil, genre: .pop)
        XCTAssertTrue(effects.traces.isEmpty)
        run(&effects, 0.8)
        effects.see([], of: Dancer(), juju: moment(.cheer), genre: .pop)
        XCTAssertTrue(effects.traces.map(\.kind) == [.rain])
        run(&effects, 1)
        effects.see([.cheer], of: Dancer(), juju: moment(.cheer, 2), genre: .pop)
        XCTAssertTrue(effects.traces.filter { $0.kind == .rain }.count == 1)
        run(&effects, 12)
        effects.see([], of: Dancer(), juju: nil, genre: .pop)
        XCTAssertTrue(effects.traces.isEmpty)
        effects.see([.cheer], of: Dancer(), juju: moment(.cheer, 3), genre: .pop)
        XCTAssertTrue(effects.traces.map(\.kind) == [.rain])
    }

    private func body(_ change: (inout BodyPose) -> Void = { _ in }) -> BodyPose {
        var pose = BodyPose()
        let spots: [(BodyPose.Joint, Float, Float)] = [
            (.head, 0.4, 0.8), (.neck, 0.4, 0.7), (.root, 0.4, 0.5), (.leftShoulder, 0.33, 0.69), (.rightShoulder, 0.47, 0.69),
            (.leftElbow, 0.3, 0.6), (.rightElbow, 0.5, 0.6), (.leftWrist, 0.3, 0.5), (.rightWrist, 0.5, 0.5), (.leftHip, 0.37, 0.5), (.rightHip, 0.43, 0.5),
            (.leftKnee, 0.36, 0.33), (.rightKnee, 0.44, 0.33), (.leftAnkle, 0.36, 0.16), (.rightAnkle, 0.44, 0.16)
        ]
        for (joint, x, y) in spots { pose[joint] = SIMD3(x, y, 0.9) }
        change(&pose)
        return pose
    }

    func testAJumpLightsUpAndAStepDoesNot() {
        var light = DancerLight(), events = [DancerLight.Event]()
        for i in 0..<60 {
            let t = Double(i) / 30, air = Float(max(0, 0.08 * (1 - pow((t - 1) / 0.25, 2))))
            events += light.see(body { for joint in BodyPose.Joint.allCases { $0[joint].y += air } }, at: t + 0.01)
        }
        XCTAssertTrue(events.count == 1)
        guard case .land(let strength)? = events.first else { return XCTFail("No landing") }
        XCTAssertTrue(strength > 0.5)
        events = []
        for i in 0..<60 { events += light.see(body { $0[.leftAnkle].y += i % 20 < 8 ? 0.06 : 0 }, at: 3 + Double(i) / 30) }
        XCTAssertTrue(events.isEmpty)
    }

    func testBothArmsUpIsOneCheer() {
        var light = DancerLight(), events = [DancerLight.Event]()
        for i in 0..<90 {
            events += light.see(body { if i > 20 { $0[.leftWrist].y = 0.95; $0[.rightWrist].y = 0.95 } }, at: 1 + Double(i) / 30)
        }
        XCTAssertTrue(events == [.cheer])
    }

    func testTheTrailStartsAtTheHand() throws {
        // A hand going round in circles, seen 30 times a second.
        func hand(_ t: Double) -> SIMD2<Float> { SIMD2(0.5 + 0.12 * cos(Float(t) * 6), 0.6 + 0.12 * sin(Float(t) * 6)) }
        var trail = HandTrail()
        for i in 0..<40 { trail.see(hand(Double(i) / 30), at: Double(i) / 30) }
        let last = 39.0 / 30
        for ahead in [0.0, 0.016, 0.033, 0.05] {
            let at = try XCTUnwrap(trail.position(at: last + ahead))
            XCTAssertTrue(simd_distance(at, hand(last + ahead)) < 0.012)
        }
        let path = try XCTUnwrap(trail.path(at: last + 0.03, size: 0.02))
        XCTAssertTrue(path.count == HandTrail.count)
        XCTAssertTrue(simd_distance(SIMD2(path[0].x, path[0].y), hand(last + 0.03)) < 0.01)
        XCTAssertTrue(path.last!.z < 0.001)
    }

    func testAHandThatWasMistakenDrawsNoStreakAcrossThePicture() {
        var trail = HandTrail()
        func hand(_ i: Int) -> SIMD2<Float> { SIMD2(i < 20 ? 0.1 : 0.7, 0.3 + 0.012 * Float(i)) }
        for i in 0..<30 { trail.see(hand(i), at: Double(i) / 30) }
        let path = trail.path(at: 29.0 / 30, size: 0.02) ?? []
        XCTAssertFalse(path.isEmpty)
        XCTAssertTrue(path.allSatisfy { $0.x > 0.65 }, "It starts anew where the hand really is")
    }

    func testAHandAtRestHasNoTrail() {
        var trail = HandTrail()
        for i in 0..<40 { trail.see(SIMD2(0.5 + 0.002 * Float(i % 2), 0.6), at: Double(i) / 30) }
        XCTAssertTrue(trail.path(at: 1.3, size: 0.02) == nil)
        XCTAssertTrue(trail.position(at: 2) == nil)
        XCTAssertTrue(HandTrail().path(at: 1, size: 0.02) == nil)
    }

    // MARK: - Cost

    func testAWarmPhoneGetsLess() {
        var budget = EffectsBudget()
        budget.adjust(after: 0.0008, warmth: .cool, saver: false)
        XCTAssertTrue(budget.amount == 1)
        budget.adjust(after: 0.0008, warmth: .cool, saver: true)
        XCTAssertTrue(budget.amount <= 0.5)
        for (warmth, most) in [(EffectsBudget.Warmth.fair, Float(0.75)), (.serious, 0.45), (.critical, 0.2)] {
            budget.adjust(after: 0.0008, warmth: warmth, saver: false)
            XCTAssertTrue(budget.amount <= most)
        }
        let low = budget.amount
        budget.adjust(after: 0.0008, warmth: .cool, saver: false)
        XCTAssertTrue(budget.amount < low + 0.01)
        for _ in 0..<600 { budget.adjust(after: 0.005, warmth: .cool, saver: false) }
        XCTAssertTrue(budget.amount == 0.2)
        XCTAssertTrue(budget.isCoarse)
        for _ in 0..<150 { budget.adjust(after: 0.0008, warmth: .cool, saver: false) }
        XCTAssertTrue(budget.isCoarse && budget.amount > 0.5)
        for _ in 0..<100 { budget.adjust(after: 0.0008, warmth: .cool, saver: false) }
        XCTAssertTrue(!budget.isCoarse && budget.amount == 1)
    }
}
