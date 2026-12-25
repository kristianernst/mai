import Metal
import simd
import XCTest
@testable import Mai

/// Juju where hardly anything weighs anything. The room is where it comes from and where it goes back to, unchanged.
final class JujuInSpaceTests: XCTestCase {
    @MainActor
    func testRoomRendererWaitsForSpaceBeforeMakingItsPipelines() async throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let renderer = try CompanionRenderer(device: device, library: XCTUnwrap(device.makeDefaultLibrary()),
                                            stereoURL: XCTUnwrap(Bundle.main.url(forResource: "stereo", withExtension: "pack")),
                                            chirpURL: XCTUnwrap(Bundle.main.url(forResource: "chirp", withExtension: "pack")))
        XCTAssertFalse(renderer.hasSuit)
        let ready = await renderer.dress()
        XCTAssertTrue(ready)
        XCTAssertTrue(renderer.hasSuit)
    }

    private static let rate = 120.0
    private typealias Space = (Double) -> CompanionSpace

    private func away(_ change: (inout CompanionSpace) -> Void = { _ in }) -> CompanionSpace {
        var space = CompanionSpace()
        (space.amount, space.hasHelmet, space.margin) = (1, true, CompanionSpace.wide)
        change(&space)
        return space
    }

    /// Every picture of a move that starts at 0, after a second of plain dancing.
    private func dance(_ step: CompanionStep?, _ character: CompanionLook.Character, energy: Float = 0.4, isGentle: Bool = false, seconds: Double = 4.4,
                       in space: Space, each: (Double, CompanionScene) -> Void) {
        var rig = CompanionRig()
        for i in 0..<Int((1 + seconds) * Self.rate) {
            let t = Double(i) / Self.rate - 1
            var frame = CompanionFrame(), partner = DancePartner()
            (partner.beats, partner.tempo, partner.energy, partner.isGentle) = ((t + 1) * 2, 2, energy, isGentle)
            if t >= 0, let step { partner.cue = .init(id: 1, reply: .step(step)) }
            (frame.time, frame.isPlaying, frame.partner) = (t + 1, true, partner)
            each(t, rig.step(frame, look: CompanionLook(character: character), in: space(t)))
        }
    }
    private func pictures(_ step: CompanionStep?, _ character: CompanionLook.Character, energy: Float = 0.4, isGentle: Bool = false, seconds: Double = 4.4, in space: Space) -> [CompanionScene] {
        var all = [CompanionScene]()
        dance(step, character, energy: energy, isGentle: isGentle, seconds: seconds, in: space) { all.append($1) }
        return all
    }
    private func steps(_ character: CompanionLook.Character) -> [CompanionStep] { CompanionStep.allCases.filter { $0.suited(bird: character == .chirp) == $0 } }

    /// Everything the shaders of a room can see.
    private func numbers(_ scene: CompanionScene) -> [UInt8] {
        withUnsafeBytes(of: scene) { Array($0[0..<MemoryLayout<CompanionScene>.offset(of: \.space)!]) }
    }

    func testAfterTheFlightEverythingIsAsBefore() {
        for character in CompanionLook.Character.allCases {
            let stayed = pictures(.charleston, character) { _ in .room }
            let flew = pictures(.charleston, character) { $0 > -0.5 && $0 < 1.5 ? self.away() : .room }
            XCTAssertTrue(stayed.allSatisfy { !$0.space.isOn })
            XCTAssertNotEqual(numbers(stayed[240]), numbers(flew[240]))
            // The helmet has 1.2 seconds to burst and settle.
            for i in Int((1 + 1.5 + 1.3) * Self.rate)..<stayed.count {
                XCTAssertFalse(flew[i].space.isOn)
                guard numbers(stayed[i]) == numbers(flew[i]) else { return XCTFail("\(character) still differs in picture \(i)") }
            }
        }
    }

    func testFeetStandWhereTheyStoodAndLandOnTheBeat() {
        for character in CompanionLook.Character.allCases {
            for step in steps(character) {
                let home = pictures(step, character) { _ in .room }, space = pictures(step, character) { _ in self.away() }
                var slid: Float = 0, late = 0
                for (a, b) in zip(home, space) {
                    for foot in [\CompanionScene.left, \.right] {
                        let p = a[keyPath: foot].columns.3, q = b[keyPath: foot].columns.3
                        slid = max(slid, abs(p.x - q.x), abs(p.z - q.z))
                        // Whoever stands on their head stands on the glass now, and that's higher.
                        if a.middle.columns.1.y > 0.95, abs(p.y - q.y) > 0.004, p.y < -0.5195 { late += 1 }
                    }
                }
                XCTAssertLessThan(slid, 0.0001, "\(character) \(step) slides")
                XCTAssertEqual(late, 0, "\(character) \(step) isn't down when it should be")
            }
        }
    }

    func testJumpsAreHigherAndLandSofter() {
        for (character, step) in [(CompanionLook.Character.stereo, CompanionStep.jump), (.stereo, .frog), (.chirp, .jump), (.chirp, .stageDive)] {
            func flight(_ space: CompanionSpace) -> (top: Float, landing: Float) {
                let heights = pictures(step, character) { _ in space }.map { $0.left.columns.3.y + 0.52 }
                let top = heights.max()!, peak = heights.firstIndex(of: top)!
                // How fast it still is when it touches down.
                let down = heights[peak...].firstIndex { $0 < 0.002 }!
                return (top, (heights[down - 2] - heights[down]) * 60)
            }
            let home = flight(.room), space = flight(away())
            XCTAssertGreaterThan(space.top, home.top * 1.3, "\(step)")
            XCTAssertLessThan(space.landing, home.landing, "\(step)")
        }
    }

    /// The glass, the way glassVertex puts it on the body.
    private func glass(_ s: CompanionScene) -> [SIMD3<Float>] {
        let c = s.space, r = SIMD3(c.bowl.x, c.bowl.y, c.bowl.z), e = c.bowl.w, low = (c.neck.y - c.neck.x) / r.y
        let end = atan2(pow(1 - pow(abs(low), e), 1 / e), low), size = SIMD3(1 + 0.34 * s.body.x, 1 - 0.86 * s.body.x, 1 + 0.34 * s.body.x)
        var points = [SIMD3<Float>]()
        for i in 0...8 {
            for k in 0..<16 {
                let a = end * Float(i) / 8, b = Float(k) * .pi / 8
                var ring = SIMD2(cos(a), sin(a))
                ring *= pow(pow(abs(ring.x), e) + pow(abs(ring.y), e), -1 / e)
                let on = SIMD3(ring.y * cos(b) * r.x, ring.x * r.y + c.neck.x, ring.y * sin(b) * r.z)
                // A long body wears it on its head.
                let p = s.flex.x > 0 ? s.bent(on * size, riding: SIMD3(0, 0.55, 0)).columns.3 : s.transform * SIMD4(on * size - SIMD3(0, 0.52, 0), 1)
                points.append(SIMD3(p.x + c.seat.x, p.y + c.seat.y, p.z + c.seat.z))
            }
        }
        return points
    }

    func testTheHelmetNeverGoesThroughTheFloor() {
        for character in CompanionLook.Character.allCases {
            for step in steps(character) {
                var lowest: Float = 9, i = 0
                dance(step, character, in: { _ in self.away() }) { _, scene in
                    i += 1
                    // For the limbo it goes back into the collar. Nobody gets under a bar with a bubble on.
                    if i.isMultiple(of: 5), scene.space.glass.x > 0.05 { lowest = min(lowest, glass(scene).map(\.y).min()!) }
                }
                // As much as a loose helmet gives on a landing.
                XCTAssertGreaterThan(lowest, -0.565, "\(character) \(step)")
            }
        }
    }

    func testTheHelmetPopsOnAndOff() {
        for isGentle in [false, true] {
            let all = pictures(nil, .stereo, isGentle: isGentle, seconds: 4) { t in self.away { $0.hasHelmet = t > 0 && t < 2 } }
            func blown(_ t: Double) -> Float { all[Int((1 + t) * Self.rate)].space.glass.x }
            let most = all[Int(Self.rate)..<Int(2.9 * Self.rate)].map(\.space.glass.x).max()!
            XCTAssertFalse(all[Int(0.9 * Self.rate)].space.hasHelmet)
            if isGentle { XCTAssertLessThan(most, 1.005) } else { XCTAssertGreaterThan(most, 1.03); XCTAssertLessThan(most, 1.25) }
            XCTAssertEqual(blown(1.2), 1, accuracy: 0.01)
            XCTAssertTrue(all[Int(3.05 * Self.rate)].space.hasHelmet, "it takes a last breath first")
            XCTAssertFalse(all[Int(3.8 * Self.rate)].space.hasHelmet)
        }
    }

    func testNothingJumps() {
        for character in CompanionLook.Character.allCases {
            // Lifts off and lands in the middle of the wildest moves.
            for step in [CompanionStep.backspin, .splat, .sneeze, .cartwheel, .cancan] {
                let all = pictures(step, character, energy: 1) { t in
                    var space = self.away()
                    space.amount = Float(min(1, max(0, (t - 0.4) / 1.2)) * (1 - min(1, max(0, (t - 2.6) / 0.8))))
                    space.hasHelmet = t > 0.9 && t < 2.7
                    return space
                }
                var most = SIMD8<Float>.zero
                for (a, b) in zip(all, all.dropFirst()) {
                    let p = a.space, q = b.space
                    most = simd_max(most, SIMD8(simd_distance(p.seat.lowHalf, q.seat.lowHalf), simd_distance(p.pinch, q.pinch), simd_distance(p.tilt.lowHalf, q.tilt.lowHalf),
                                                abs(a.transform.columns.3.y - b.transform.columns.3.y), abs(p.neck.w - q.neck.w), 0, 0, 0))
                }
                XCTAssertLessThan(most[0], 0.02, "\(character) \(step): the helmet on the head")
                XCTAssertLessThan(most[1], 0.04, "\(character) \(step): the collar")
                XCTAssertLessThan(most[2], 0.03, "\(character) \(step): its tilt")
                XCTAssertLessThan(most[3], 0.045, "\(character) \(step): the body")
                XCTAssertLessThan(most[4], 0.16, "\(character) \(step): popping on")
            }
        }
    }

    func testItFogsUpOnlyWhenTheyGoAllOut() {
        XCTAssertLessThan(pictures(.charleston, .stereo, energy: 0.4, seconds: 8) { _ in self.away() }.map { $0.space.glass.z + $0.space.glass.w }.max()!, 0.02)
        XCTAssertGreaterThan(pictures(.charleston, .stereo, energy: 1, seconds: 8) { _ in self.away() }.last!.space.glass.z, 0.4)
        XCTAssertGreaterThan(pictures(.sneeze, .chirp) { _ in self.away() }.map(\.space.tilt.z).max()!, 0.95)
    }

    // Supernova, Pulsar, Midnight Ring, Aurora, Velvet and one that's nearly black.
    private static let worlds: [[SIMD3<Float>]] = [
        [SIMD3(0.007, 0.042, 0.042), SIMD3(0.156, 0.002, 0.002), SIMD3(1, 0.084, 0.005), SIMD3(1, 0.381, 0.061), SIMD3(1, 0.880, 0.716)],
        [SIMD3(0.001, 0.001, 0.003), SIMD3(0.003, 0.024, 0.323), SIMD3(0.028, 0.188, 1), SIMD3(0.456, 0.631, 1), SIMD3(0.93, 0.956, 1)],
        [SIMD3(0.001, 0.002, 0.005), SIMD3(0.033, 0.125, 0.332), SIMD3(0.745, 0.352, 0.048), SIMD3(1, 0.651, 0.301), SIMD3(1, 0.880, 0.701)],
        [SIMD3(0.002, 0.006, 0.019), SIMD3(0.028, 0.783, 0.107), SIMD3(0.231, 0.080, 0.888), SIMD3(0.807, 0.065, 0.150), SIMD3(0.723, 1, 0.791)],
        [SIMD3(0.007, 0.002, 0.005), SIMD3(0.069, 0.006, 0.037), SIMD3(0.694, 0.117, 0.209), SIMD3(1, 0.423, 0.147), SIMD3(1, 0.823, 0.644)],
        [SIMD3(0, 0, 0), SIMD3(repeating: 0.001), SIMD3(repeating: 0.002), SIMD3(repeating: 0.003), SIMD3(repeating: 0.01)]
    ]

    func testEveryWorldLightsJujuFromTwoSidesInTwoHues() {
        for (n, w) in Self.worlds.enumerated() {
            for measured in [false, true] {
                var space = away()
                (space.deep, space.body, space.accent, space.glow, space.spark) = (w[0], w[1], w[2], w[3], w[4])
                if measured {
                    let pixels: [SIMD4<Float>] = [SIMD4(0.7, 0.3, 0.6, 0.8), SIMD4(w[3], 0.3), SIMD4(w[1], 0.05), .one, SIMD4(-0.7, 0.2, 0.6, 0.5), SIMD4(w[2], 0.2), SIMD4(w[1], 0.1), .zero]
                    space.lamp = CompanionSpace.Lamp(pixels: pixels)
                }
                let light = SpaceLight(space, night: 1), bright = simd_dot(light.key, SIMD4(0.2126, 0.7152, 0.0722, 0))
                XCTAssertTrue((0.5...1).contains(bright), "world \(n)")
                XCTAssertLessThan(light.toKey.x * light.toRim.x, 0, "from both sides")
                XCTAssertLessThan(light.toRim.z, 0, "from behind")
                for part in [light.key, light.rim, light.hue, light.fill, light.shade, light.ground] { XCTAssertTrue(part.min() > -1 && part.max() < 6, "world \(n)") }
                guard n < 5 else { continue }
                func hue(_ c: SIMD4<Float>) -> SIMD3<Float> { let q = SIMD3(c.x, c.y, c.z); return q / q.max() }
                XCTAssertGreaterThan(simd_distance(hue(light.rim), hue(light.hue)), 0.2, "world \(n), measured: \(measured)")
            }
        }
    }

    func testTheHelmetFollowsTheFlight() {
        var space = CompanionSpace()
        func fly(_ veils: [Float]) -> [Bool] { veils.map { space.fly($0); return space.hasHelmet } }
        XCTAssertEqual(fly([0, 0.1, 0.3, 0.4, 0.8, 1, 1, 0.99, 1]), [false, false, false, true, true, true, true, true, true])
        XCTAssertEqual(fly([0.95, 0.9, 0.6, 0.2, 0]), [true, false, false, false, false])
        // Turned around halfway.
        XCTAssertEqual(fly([0.3, 0.5, 0.4, 0.45]), [false, true, false, true])
    }

    // MARK: - Several people

    private let left = SIMD2<Float>(-0.75, 0.8), right = SIMD2<Float>(0.8, 0.7)

    func testOnePersonIsNoCompany() {
        let juju = SIMD4<Float>(0.1, -0.2, 0.24, 0)
        var heads = [SIMD4<Float>](repeating: .zero, count: 4)
        heads[0] = SIMD4(0, 0.2, 0.05, 1)
        heads[1] = SIMD4(0.2, 0.2, 0.05, 1)
        XCTAssertNil(CompanionSpace.Company(heads: heads, people: SIMD4(1, 0, 0, 0.1), touch: SIMD4(0, 0, 0.1, 1), juju: juju))
        XCTAssertNil(CompanionSpace.Company(heads: heads, people: .zero, touch: .zero, juju: juju))
        XCTAssertEqual(CompanionSpace.Company(heads: heads, people: SIMD4(2, 0, 0, 0.1), touch: SIMD4(0, 0, -1, 0), juju: juju)?.gazes.count, 2)
        // Whoever leaves takes it all along.
        let alone = pictures(nil, .stereo, seconds: 6) { _ in .room }
        let visited = pictures(nil, .stereo, seconds: 6) { t in
            var space = CompanionSpace.room
            if t > 0, t < 2 { space.company = .init(gazes: [self.left, self.right], matched: Float(t)) }
            return space
        }
        XCTAssertNotEqual(numbers(alone[200]), numbers(visited[200]))
        XCTAssertEqual(numbers(alone.last!), numbers(visited.last!))
    }

    func testItTurnsToTheOtherOneOnTheBeat() {
        for character in CompanionLook.Character.allCases {
            func dance(swapping: Bool) -> [CompanionScene] {
                pictures(nil, character, seconds: 3) { t in
                    self.away { $0.company = .init(gazes: swapping && t >= 0.12 ? [self.right, self.left] : [self.left, self.right]) }
                }
            }
            let same = dance(swapping: false), other = dance(swapping: true), beat = Int(1.5 * Self.rate)
            // They change over just after a beat, the next one is at half a second.
            for i in 0..<(beat - 1) where numbers(same[i]) != numbers(other[i]) { return XCTFail("\(character) turned before the beat") }
            // Which way the face points.
            let before = same[beat + 40].transform.columns.2.x, after = other[beat + 40].transform.columns.2.x
            XCTAssertGreaterThan(after - before, 0.2, "\(character) should look to the right now")
        }
    }

    func testItCelebratesOnTheBeatAndNotAllTheTime() {
        for character in CompanionLook.Character.allCases {
            // Something new every second, for twelve seconds.
            let all = pictures(nil, character, seconds: 12) { t in
                self.away { $0.company = .init(gazes: [self.left, self.right], matched: t < 0 ? -1 : Float(t.truncatingRemainder(dividingBy: 1))) }
            }
            let up = all.map { $0.left.columns.3.y + 0.52 > 0.15 }, jumps = zip(up, up.dropFirst()).filter { !$0 && $1 }.count
            XCTAssertEqual(jumps, 2, "\(character)")
            XCTAssertGreaterThan(all.map(\.gesture.w).max()!, character == .stereo ? 0.9 : 0.5, "both arms up")
            // Down again exactly two beats after it began, which was on a beat itself.
            let peak = up.firstIndex(of: true)!, down = all[peak...].firstIndex { $0.left.columns.3.y + 0.52 < 0.002 }!
            let beats = Double(down) / Self.rate * 2
            XCTAssertEqual(beats, beats.rounded(), accuracy: 0.12, "\(character)")
            for (a, b) in zip(all, all.dropFirst()) where abs(a.transform.columns.3.y - b.transform.columns.3.y) > 0.045 { return XCTFail("\(character) jumps from one place to another") }
        }
    }

    func testItNeverCelebratesInTheAirOrOnReduceMotion() {
        let flying = pictures(.somersault, .stereo) { t in self.away { $0.company = .init(gazes: [self.left, self.right], touched: Float(t) - 0.5) } }
        for (i, scene) in flying.enumerated() where scene.transform.columns.1.y < 0.3 { XCTAssertEqual(scene.gesture.w, 0, "picture \(i)") }
        XCTAssertGreaterThan(flying.map(\.gesture.w).max()!, 0.5, "but once it's back on its feet")
        let nothing = pictures(nil, .stereo) { _ in self.away { $0.company = .init(gazes: [self.left, self.right], matched: 0, touched: -1) } }
        XCTAssertEqual(nothing.map(\.gesture.w).max()!, 0, "a clock that stands still says nothing")
        let gentle = pictures(nil, .stereo, isGentle: true) { t in self.away { $0.company = .init(gazes: [self.left, self.right], touched: Float(t)) } }
        XCTAssertEqual(gentle.map(\.gesture.w).max()!, 0)
    }

    func testABrokenLampIsNoLamp() {
        XCTAssertNil(CompanionSpace.Lamp(pixels: []))
        XCTAssertNil(CompanionSpace.Lamp(pixels: [SIMD4(repeating: .nan), .one, .one, .one]))
        XCTAssertNotNil(CompanionSpace.Lamp(pixels: [.one, .one, .one, .one]))
    }
}
