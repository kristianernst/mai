import XCTest
import simd
@testable import Mai

/// Every move on its own, one into the other, and around for as long as somebody leads it.
final class DanceStepsTests: XCTestCase {
    func testFreestyleFlowsBetweenMovesWithoutMovingTheFeet() {
        let moves = DancePartner.Freestyle.allCases
        for character in CompanionLook.Character.allCases {
            func run(_ rate: Int, freestyle: Bool) -> [CompanionScene] {
                scenes({ partner, time in
                    partner.energy = 0.53
                    let index = Int(time / 2)
                    if freestyle, moves.indices.contains(index) { partner.freestyle = moves[index] }
                    else { partner.freestyle = nil }
                }, character: character, seconds: 2 * Double(moves.count + 1), rate: rate)
            }
            let plain = run(60, freestyle: false), flow = run(60, freestyle: true)
            for i in moves.indices {
                let frames = (120 * i + 30)..<(120 * (i + 1))
                let differences = frames.map { simd_distance(plain[$0].transform.columns.3, flow[$0].transform.columns.3) }
                XCTAssertGreaterThan(differences.max()!, 0.015, "\(moves[i])")
            }
            for (a, b) in zip(plain, flow) {
                XCTAssertEqual(a.left, b.left)
                XCTAssertEqual(a.right, b.right)
            }
            // A discontinuity would stay just as large with twice the frames.
            let slow = worst(flow), fast = worst(run(120, freestyle: true))
            XCTAssertLessThan((fast / simd_max(slow, SIMD4(repeating: 0.001))).max(), 0.62, "\(character) \(slow) \(fast)")
        }
    }

    func testMaiAmpsUpWithYou() {
        for character in CompanionLook.Character.allCases {
            let steps: [Float] = [0.02, 0.25, 0.5, 0.75, 1]
            let moves = steps.map { energy in liveliness(scenes({ partner, _ in partner.energy = energy }, character: character).dropFirst(120)) }
            for (calm, lively) in zip(moves, moves.dropFirst()) { XCTAssertGreaterThan(lively, calm * 1.15, "\(moves)") }
            XCTAssertGreaterThan(moves.last!, moves.first! * 8)
        }
    }

    func testMaiLeavesTheFloorWithinTwoFramesOfTheCue() {
        func run(jumps: Bool) -> [CompanionScene] {
            scenes({ partner, time in
                partner.energy = 0.3
                if jumps, time >= 5 { partner.cue = .init(id: 1, reply: .jump) }
            }, rate: 120)
        }
        // Compared with the same groove without a jump, so that only the answer counts.
        let all = run(jumps: true), calm = run(jumps: false), began = 600
        let visible = all.indices.first { abs(all[$0].body.x - calm[$0].body.x) > 0.012 || all[$0].ground.y - calm[$0].ground.y > 0.012 }!
        let air = all[began...].firstIndex { $0.ground.y > 0.04 }!
        print("DANCE jump: visible \(Int(Double(visible - began) / 0.12)) ms after the cue, in the air after \(Int(Double(air - began) / 0.12)) ms")
        XCTAssertLessThan(Double(visible - began) / 120, 0.034)
        XCTAssertLessThan(Double(air - began) / 120, 0.1)
        XCTAssertGreaterThan(all[began...].map(\.ground.y).max()!, 0.2)
    }

    func testNothingEverJumpsOnScreen() {
        // Every answer interrupted by every other one, at awkward moments.
        let replies: [DancePartner.Reply] = [.jump, .spin, .clap, .wave, .low, .cheer, .dizzy, .greet, .invite, .hop, .step(.pirouette), .step(.jump), .step(.somersault)]
        for character in CompanionLook.Character.allCases {
            let steps = [60, 120].map { rate in
                worst(scenes({ partner, time in
                    partner.energy = 0.5 + 0.5 * Float(sin(time * 0.7))
                    partner.sway = Float(sin(time * 3.1))
                    partner.crouch = Float(max(0, sin(time * 1.3)))
                    partner.isFrozen = Int(time) % 13 == 5
                    partner.isGone = Int(time) % 29 == 17
                    let turn = Int(time / 0.37)
                    partner.cue = .init(id: turn + 1, reply: replies[(turn * 7 + turn / 13) % 13], side: turn.isMultiple(of: 2) ? 1 : -1)
                }, character: character, seconds: 60, rate: rate))
            }
            print("DANCE smooth \(character): \(steps)")
            // Twice the frames, half the change in each. A jump would be as big at any rate.
            let ratio = steps[1] / simd_max(steps[0], SIMD4(repeating: 0.001))
            XCTAssertLessThan(ratio.max(), 0.62, "\(character) \(steps)")
            // And never faster than an eye can follow.
            XCTAssertLessThan(steps[0].x, 0.15, "\(character)")
            XCTAssertLessThan(steps[0].y, 0.055, "\(character)")
        }
    }

    func testEveryMoveCanBeAskedForInTwoLanguages() {
        func isRequest(_ text: String) -> Bool {
            CompanionStep.requests.contains { text.range(of: "^(?:\($0))$", options: .regularExpression) != nil }
        }
        var names = [String: CompanionStep]()
        for step in CompanionStep.allCases {
            for name in step.spoken.english {
                XCTAssertTrue(isRequest("do the \(name)"), name)
                XCTAssertEqual(CompanionStep(spoken: "Can you do the \(name) for me?"), step, name)
            }
            for name in step.spoken.danish {
                XCTAssertTrue(isRequest("vis mig din \(name)"), name)
                XCTAssertEqual(CompanionStep(spoken: "Lav lige \(name)!"), step, name)
            }
            // The same word never means two moves.
            for name in Set(step.spoken.english + step.spoken.danish) { XCTAssertNil(names.updateValue(step, forKey: name), name) }
        }
        // Danish says “the” at the end of the word, and borrows the English names.
        for (text, step) in [("vis mig helikopteren", CompanionStep.helicopter), ("vis os pingvinen", .penguin), ("lav et backflip", .somersault), ("kan du lave en cartwheel", .cartwheel), ("can you do the worm", .worm), ("lav ormen", .worm)] {
            XCTAssertTrue(isRequest(text), text)
            XCTAssertEqual(CompanionStep(spoken: text), step, text)
        }
        for text in ["do the crip walk", "can you c walk", "lav en c walk", "do a crib walk for me", "show me your cwalk", "kan du lave en c walk", "kan du c walk"] {
            XCTAssertTrue(isRequest(text), text)
            XCTAssertEqual(CompanionStep(spoken: text), .cWalk, text)
        }
        XCTAssertEqual(CompanionStep(spoken: "Lav en C-walk!"), .cWalk)
        for text in ["play some west coast rap", "play crip walk", "spil noget west coast", "can you play a c walk song"] { XCTAssertFalse(isRequest(text), text) }
        XCTAssertEqual(CompanionStep(spoken: "do a stage dive"), .stageDive)
        XCTAssertEqual(CompanionStep(spoken: "lav en baglæns salto"), .somersault)
        XCTAssertNil(CompanionStep(spoken: "show me your moves"))
        for text in ["do the limbo", "limbo", "how low can you go", "kan du danse limbo"] {
            XCTAssertTrue(isRequest(text), text)
            XCTAssertEqual(CompanionStep(spoken: text), .limbo, text)
        }
        for text in ["do the twerk", "twerk for me", "can you twerk", "can you twerk for us please", "show me your twerk", "kan du twerke", "vil du lige twerke for mig"] {
            XCTAssertTrue(isRequest(text), text)
            XCTAssertEqual(CompanionStep(spoken: text), .twerk, text)
        }
        for text in ["play some twerk music", "twerk", "twerk music", "spil noget twerk"] { XCTAssertFalse(isRequest(text), text) }
        // Asking for music isn't asking for a dance.
        for text in ["play some disco", "give me some samba", "show me disco", "play the twist", "put on a waltz", "play some worm music", "spil noget samba", "jeg vil høre en vals", "do you know the robot by kraftwerk", "play some limbo music", "spil limbo rock"] { XCTAssertFalse(isRequest(text), text) }
    }

    func testTheMainStageKeepsChanging() {
        for bird in [false, true] {
            for genre in CompanionGenre.allCases {
                var score = CompanionChoreography(), frame = CompanionFrame(), all = [CompanionStep](), busy = 0
                (frame.isPlaying, frame.genre, frame.track) = (true, genre, 7)
                for i in 0..<(20 * 60 * 30) {
                    let time = Double(i) / 30, part = time.truncatingRemainder(dividingBy: 48)
                    frame.beat = (time * 4.72).truncatingRemainder(dividingBy: 2 * .pi)
                    frame.bands = SIMD3(repeating: part < 30 ? 0.42 : part < 34 ? 0.14 : 0.9)
                    let before = score.figure
                    score.advance(frame, bird: bird, active: true, free: true, dt: 1 / 30, snap: i == 0)
                    if let step = score.figure { busy += 1; if before == nil { all.append(step) } }
                }
                let name = "\(genre), chirp \(bird): \(all)"
                XCTAssertFalse(zip(all, all.dropFirst()).contains { $0 == $1 }, name)
                XCTAssertGreaterThanOrEqual(Set(all).count, 5, name)
                XCTAssertTrue(all.contains(.signature(bird: bird)), name)
                // Still a dancer who mostly just listens.
                XCTAssertLessThan(Double(busy) / Double(20 * 60 * 30), 0.22, name)
                XCTAssertTrue(all.allSatisfy { $0.suited(bird: bird) == $0 }, name)
            }
        }
    }

    func testMovesKeepTheirPaceInSlowAndFastSongs() {
        for step in CompanionStep.allCases {
            for tempo: Float in stride(from: 1.2, through: 3, by: 0.05) {
                var player = StepPlayer(step, beats: 0, tempo: tempo, side: 1, isLed: false), time = 0.0
                while !player.isOver, time < 30 { time += 1.0 / 60; player.advance(to: time * Double(tempo), tempo: tempo, pace: nil) }
                let share = time / step.seconds
                XCTAssertTrue((0.70...1.42).contains(share), "\(step) at \(tempo * 60) BPM takes \(share)")
            }
        }
    }

    func testNoMoveHasAJumpInIt() {
        for step in CompanionStep.allCases {
            for bird in [false, true] where step.suited(bird: bird) == step {
                var worst: (Float, Float, String) = (0, 0, "")
                for part in [(\DancePose.x, "x"), (\.z, "z"), (\.lift, "lift"), (\.squash, "squash"), (\.yaw, "yaw"), (\.pitch, "pitch"), (\.roll, "roll"), (\.lean, "lean"), (\.bob, "bob"), (\.turn, "turn"), (\.flip, "flip"),
                             (\.left.x, "left x"), (\.left.y, "left y"), (\.left.z, "left z"), (\.right.x, "right x"), (\.right.y, "right y"), (\.right.z, "right z")] as [(KeyPath<DancePose, Float>, String)] {
                    func change(_ n: Int) -> Float {
                        let all = (0...n).map { step.pose(Float($0) / Float(n), bird: bird, mirror: 1, style: .pop)[keyPath: part.0] }
                        return zip(all, all.dropFirst()).map { abs($1 - $0) }.max()!
                    }
                    let slow = change(2000), fast = change(8000)
                    // Four times the steps, a quarter of the change. A jump stays as big as it was.
                    if fast > 0.004, fast > slow * 0.6, fast > worst.1 { worst = (slow, fast, part.1) }
                }
                XCTAssertEqual(worst.2, "", "\(step), chirp \(bird): \(worst)")
            }
        }
    }

    func testEveryMoveRunsIntoEveryOtherWithoutAJump() async {
        for bird in [false, true] {
            let parts = 6
            let all = await withTaskGroup(of: (SIMD4<Float>, SIMD4<Float>, String).self) { group in
                for part in 0..<parts { group.addTask { let slow = chain(bird, from: part, of: parts, rate: 60), fast = chain(bird, from: part, of: parts, rate: 120); return (slow.0, fast.0, slow.1) } }
                return await group.reduce(into: [(SIMD4<Float>, SIMD4<Float>, String)]()) { $0.append($1) }
            }
            let slow = all.reduce(SIMD4<Float>.zero) { simd_max($0, $1.0) }, fast = all.reduce(SIMD4<Float>.zero) { simd_max($0, $1.1) }
            print("DANCE every move into every other, chirp \(bird): \(slow) then \(fast), worst \(all.max { $0.0.max() < $1.0.max() }!.2)")
            XCTAssertLessThan((fast / simd_max(slow, SIMD4(repeating: 0.001))).max(), 0.66, "chirp \(bird)")
            XCTAssertLessThan(slow.x, 0.17)
            XCTAssertLessThan(slow.y, 0.06)
        }
    }

    /// The tummy hangs between the feet, whichever way they go. Left where it was, it pulls the coat out of shape.
    func testTheCWalkLooksTheSameToBothSides() {
        for bird in [false, true] {
            for i in 0...160 {
                let one = CompanionStep.cWalk.pose(Float(i) / 160, bird: bird, mirror: 1, style: .rap), other = CompanionStep.cWalk.pose(Float(i) / 160, bird: bird, mirror: -1, style: .rap)
                for (a, b) in [(one.left, other.right), (one.middle, other.middle), (one.right, other.left)] {
                    XCTAssertEqual(SIMD4(a.x, a.yaw, a.roll, 0), -SIMD4(b.x, b.yaw, b.roll, 0), "step \(i / 10), chirp \(bird)")
                    XCTAssertEqual(SIMD3(a.y, a.z, a.pitch), SIMD3(b.y, b.z, b.pitch))
                }
            }
        }
    }

    func testALedMoveGoesAroundWithoutASeam() {
        for step in CompanionStep.allCases where step.loop != nil {
            for character in CompanionLook.Character.allCases where step.suited(bird: character == .chirp) == step {
                let steps = [60, 120].map { rate in
                    worst(scenes({ partner, time in
                        partner.energy = 0.6
                        partner.lead = time < 13 ? step.loop!.cycles == 1 ? 0 : 1.3 : nil
                        if time >= 1 { partner.cue = .init(id: 1, reply: .follow(step)) }
                    }, character: character, seconds: 18, rate: rate))
                }
                let ratio = steps[1] / simd_max(steps[0], SIMD4(repeating: 0.002))
                XCTAssertLessThan(ratio.max(), 0.62, "\(step) \(character) \(steps)")
            }
        }
    }

    /// Whatever comes in between, the behind shrinks back without a jump, and nothing of it is left.
    func testATwerkLeavesNothingBehind() {
        for character in CompanionLook.Character.allCases {
            for cut in stride(from: 2.3, through: 9, by: 0.7) {
                func run(_ rate: Int) -> [CompanionScene] {
                    scenes({ partner, time in
                        if time >= 1 { partner.cue = .init(id: 1, reply: .step(.twerk)) }
                        if time >= cut { partner.cue = .init(id: 2, reply: .jump) }
                    }, character: character, seconds: cut + 2, rate: rate)
                }
                func change(_ all: [CompanionScene]) -> Float {
                    zip(all, all.dropFirst()).map { a, b in max(simd_reduce_max(simd_abs(a.leftHalf - b.leftHalf)), simd_reduce_max(simd_abs(a.rightHalf - b.rightHalf)), abs(a.rump.y - b.rump.y), simd_distance(a.neck.w * a.neck, b.neck.w * b.neck)) }.max()!
                }
                let slow = run(60), fast = run(120), after = slow.last!
                XCTAssertGreaterThan(slow.map(\.rump.x).max()!, 0, "There was one")
                XCTAssertEqual([after.leftHalf, after.rightHalf, after.neck, after.rump], Array(repeating: .zero, count: 4), "\(character) after \(cut) s")
                XCTAssertLessThan(change(fast), change(slow) * 0.66, "\(character) after \(cut) s")
            }
        }
    }

    func testStepsStayInThePictureNextToAnEdge() {
        for step in CompanionStep.allCases {
            for (room, side) in [(SIMD2<Float>(0.08, 0.3), Float(-1)), (SIMD2(0.3, 0.08), 1)] {
                let far = scenes({ partner, time in
                    partner.room = room
                    if time >= 1 { partner.cue = .init(id: 1, reply: .step(step), side: side) }
                }, seconds: 6).map(reach)
                XCTAssertGreaterThan(far.map(\.left).min()!, -room.x - 0.77, "\(step)")
                XCTAssertLessThan(far.map(\.right).max()!, room.y + 0.77, "\(step)")
            }
        }
    }

    func testTheHelicopterStaysUpForAsLongAsYouCircle() {
        for (character, step) in [(CompanionLook.Character.stereo, CompanionStep.helicopter), (.chirp, .hummingbird)] {
            var moments = Set<Int>()
            let all = scenes({ partner, time in
                partner.energy = 0.4
                partner.lead = time < 10 ? 1.2 : nil
                if time >= 1 { partner.cue = .init(id: 1, reply: .follow(step)) }
            }, character: character, seconds: 14) { if let moment = $0, moment.kind == .helicopter { moments.insert(moment.id) } }
            XCTAssertGreaterThan(all[180..<600].map(\.ground.y).min()!, 0.12, "\(character)")
            // Back on the floor within two seconds.
            XCTAssertLessThan(all[(12 * 60)...].map(\.ground.y).max()!, 0.03, "\(character)")
            XCTAssertEqual(moments.count, 1, "\(character), one flight for the effects")
        }
    }

    func testAPlantedFootStaysPut() {
        for energy: Float in [0.15, 0.45, 0.62] {
            let all = scenes({ partner, _ in partner.energy = energy }, rate: 120).dropFirst(240)
            var slid: Float = 0
            for (a, b) in zip(all, all.dropFirst()) {
                for (before, after, side) in [(a.left, b.left, Float(-1)), (a.right, b.right, 1)] {
                    let sole = SIMD4<Float>(side * 0.348, 0, 0, 1), from = before * sole, to = after * sole
                    if from.y < -0.5195, to.y < -0.5195 { slid = max(slid, simd_distance(from, to)) }
                }
            }
            XCTAssertLessThan(slid, 0.002, "\(energy)")
        }
    }

    /// Feet that merely slide about aren't a C-walk. Between two hops some heel or ball always holds its place.
    func testAHeelOrABallHoldsThroughoutTheCWalk() {
        for character in CompanionLook.Character.allCases {
            let ankle: Float = character == .chirp ? 0.219 : 0.348, points: [SIMD2<Float>] = character == .chirp ? [SIMD2(0.023, -0.094), SIMD2(0.023, 0.200)] : [SIMD2(0.02, -0.155), SIMD2(0, 0.095)]
            func spots(_ scene: CompanionScene) -> [SIMD2<Float>] {
                var all = [SIMD2<Float>]()
                for (foot, side) in [(scene.left, -ankle), (scene.right, ankle)] {
                    for point in points { let q = foot * SIMD4<Float>(side, point.x, point.y, 1); all.append(SIMD2(q.x, q.z)) }
                }
                return all
            }
            func slips(_ a: CompanionScene, _ b: CompanionScene) -> Bool { zip(spots(a), spots(b)).allSatisfy { simd_distance($0, $1) > 0.0004 } }

            for (tempo, side) in [(1.2, Float(1)), (2.1, -1), (2.9, 1)] {
                let beats = Double(CompanionStep.cWalk.beats(at: Float(tempo)))
                var last: CompanionScene?, frame = 0, slipped = [Double]()
                act(.step(.cWalk), character, tempo: tempo, side: side, seconds: beats / tempo) { scene, _ in
                    let step = Double(frame) / 120 * tempo / beats * 16
                    if let last, (1.2...11.2).contains(step) || (12.1...14.6).contains(step), slips(last, scene) { slipped.append(step) }
                    (last, frame) = (scene, frame + 1)
                }
                XCTAssertEqual(slipped, [], "\(character) at \(tempo * 60) BPM: nothing stands still at these of its sixteen steps")
            }
            // Led, it goes around on the same spot. A shoe that stands still may not be somewhere else a frame later.
            let led = scenes({ partner, time in
                partner.lead = 1.6
                if time >= 1 { partner.cue = .init(id: 1, reply: .follow(.cWalk)) }
            }, character: character, seconds: 14, rate: 120).map(spots)
            for point in 0..<4 {
                let moved = zip(led, led.dropFirst()).map { simd_distance($0[point], $1[point]) }
                let jumps = (240..<moved.count - 1).filter { moved[$0] > 0.004 && moved[$0 - 1] < 0.0008 && moved[$0 + 1] < 0.0008 }
                XCTAssertEqual(jumps.map { Double($0) / 120 }, [], "\(character), led: seconds at which a shoe jumps")
            }
        }
    }

    /// Juju gets ahead like a real worm: what lies on the floor stays there, and what's in the air moves on.
    func testWhateverCarriesTheWormStandsStill() {
        for (character, side) in [(CompanionLook.Character.stereo, Float(1)), (.chirp, 1), (.stereo, -1)] {
            var before: [(at: SIMD3<Float>, low: Float)]?, slid: Float = 0, places = [Float]()
            act(.step(.worm), character, tempo: 128 / 60, side: side) { scene, moment in
                guard scene.flex.x > 0.99, scene.ground.y < 0.001 else { before = nil; return }
                let now = line(scene), low = now.map(\.low).min()!, shares = now.map { exp((low - $0.low) / 0.01) }, all = shares.reduce(0, +)
                XCTAssertLessThan(abs(low), 0.10, "\(character) lies on the floor")
                if let before { slid += simd_length(zip(shares, zip(now, before)).reduce(SIMD3<Float>.zero) { $0 + ($1.1.0.at - $1.1.1.at) * ($1.0 / all) } * SIMD3(1, 0, 1)) }
                before = now
                if let moment, moment.kind == .stomp, moment.age == 0 {
                    places.append(moment.place.x)
                    XCTAssertLessThan(now.map { abs($0.at.x - moment.place.x) }.min()!, 0.15, "The dust is where it touches the floor")
                }
            }
            // Three waves take it a third of its own length.
            XCTAssertLessThan(slid, 0.32, "\(character)")
            XCTAssertGreaterThan((places.max() ?? 0) - (places.min() ?? 0), 0.4, "\(character): the weight goes back and forth between chest and shoes")
        }
    }

    /// On a phone the square is five percent wider than the screen, so a good two hundredths on either side can't be seen.
    func testTheWormFitsIntoItsSquare() {
        func least(_ character: CompanionLook.Character, playing: Bool = true, partner change: ((inout DancePartner, Double) -> Void)? = nil) -> SIMD3<Float> {
            var rig = CompanionRig(), partner = DancePartner(), least = SIMD3<Float>(repeating: 9)
            for i in 0..<(11 * 60) {
                let time = Double(i) / 60 - 1
                var frame = CompanionFrame()
                (frame.time, frame.isPlaying) = (time + 1, playing)
                if let change { change(&partner, time); frame.partner = partner } else { (frame.trick, frame.trickStep) = (time < 0 ? 1 : Float(min(1, time / CompanionStep.worm.seconds)), .worm) }
                let scene = rig.step(frame, look: CompanionLook(character: character))
                if time >= 0 { least = simd_min(least, air(scene)) }
            }
            return least
        }
        for character in CompanionLook.Character.allCases {
            // Somebody asks for it, without music and with it. Without, the camera is closer.
            var all = [false, true].map { ("asked for, music \($0)", least(character, playing: $0)) }
            for (tempo, side) in [(1.2, Float(1)), (1.2, -1), (3, 1), (3, -1)] {
                all.append(("for two, \(tempo * 60) BPM, side \(side)", least(character) { partner, time in
                    (partner.tempo, partner.beats, partner.energy) = (Float(tempo), (time + 1) * tempo, 0.4)
                    if time >= 0 { partner.cue = .init(id: 1, reply: .step(.worm), side: side) }
                }))
            }
            for (name, air) in all { XCTAssertGreaterThan(air.min(), 0.02, "\(character) \(name): left, right and top \(air)") }
        }
    }

    /// Its shoes hang on the end of the worm. They may rest on the floor and go around that end, but never through the coat.
    func testChirpsShoesStayOutsideTheWorm() {
        /// How far the middle of a shoe is from the coat, below 0 inside of it.
        func outside(_ foot: simd_float4x4, _ side: Float, _ s: CompanionScene) -> Float {
            let p = foot * SIMD4(0.219 * side, 0.091, 0.053, 1)
            return (0...60).map { k in
                let place = 0.06 + 0.42 * Float(k) / 60, m = s.bent(SIMD3(0, 0.55, place - 0.54)), i = min(15, Int((place * 30).rounded())), d = p - m.columns.3
                let size = Spine.Build(bird: true).girth(place) * SIMD2(s.girth[i].z, s.girth[i].w), along = simd_dot(d, m.columns.2)
                let far = (simd_length(SIMD2(simd_dot(d, m.columns.0), simd_dot(d, m.columns.1)) / size) - 1) * (size.x + size.y) / 2
                return far > 0 ? (far * far + along * along).squareRoot() : abs(along) < 0.012 ? far : 9
            }.min()!
        }
        func least(_ tempo: Double, _ side: Float, cut: Double? = nil, where isCounted: (CompanionScene) -> Bool) -> Float {
            var least: Float = 9
            scenes({ partner, time in
                (partner.tempo, partner.beats) = (Float(tempo), time * tempo)
                if time >= 1 { partner.cue = .init(id: 1, reply: .step(.worm), side: side) }
                if let cut, time >= cut { partner.cue = .init(id: 2, reply: .step(.twist), side: side) }
            }, character: .chirp, seconds: cut.map { $0 + 0.6 } ?? 9).forEach { s in
                if isCounted(s) { least = min(least, outside(s.left, -1, s), outside(s.right, 1, s)) }
            }
            return least
        }
        for (tempo, side) in [(100.0 / 60, Float(1)), (128 / 60, 1), (128 / 60, -1)] {
            XCTAssertGreaterThan(least(tempo, side) { $0.flex.x > 0.99 }, 0.02, "\(tempo) \(side)")
            // On its way down and up again, and whenever something else comes up, a shoe is hardly deeper in it than on somebody who stands.
            XCTAssertGreaterThan(least(tempo, side) { $0.flex.x > 0.02 }, -0.045, "\(tempo) \(side)")
        }
        for cut in stride(from: 1.4, through: 6.8, by: 0.3) { XCTAssertGreaterThan(least(128 / 60, 1, cut: cut) { $0.flex.x > 0.02 }, -0.055, "cut off after \(cut - 1) s") }
    }

    func testNoEmblemOrAuraShowsUpInADance() {
        var rig = CompanionRig(), frame = CompanionFrame()
        (frame.isPlaying, frame.themeSelected) = (true, true)
        func highest(_ partner: DancePartner?) -> Float {
            frame.partner = partner
            // A new genre every three seconds, each of them picked by hand.
            return (0..<1800).map { _ in
                frame.time += 1.0 / 60
                frame.genre = CompanionGenre.allCases[Int(frame.time / 3) % CompanionGenre.allCases.count]
                let scene = rig.step(frame, look: CompanionLook())
                return max(scene.emblem.y, scene.aura.x)
            }.max()!
        }
        XCTAssertGreaterThan(highest(nil), 0.9, "On the main stage they do")
        // The one that was just there goes first.
        _ = highest(DancePartner())
        XCTAssertEqual(highest(DancePartner()), 0)
    }

    func testReduceMotionKeepsBothFeetDown() {
        let all = scenes({ partner, time in
            (partner.energy, partner.isGentle) = (1, true)
            partner.cue = .init(id: Int(time / 1.5) + 1, reply: [.jump, .spin, .cheer, .invite][Int(time / 1.5) % 4])
        })
        XCTAssertLessThan(all.map(\.ground.y).max()!, 0.02)
        XCTAssertGreaterThan(all.map { $0.stage.columns.0.x * $0.transform.columns.0.x }.min()!, 0.6)
        XCTAssertGreaterThan(liveliness(all[...]), 0.5)
    }

    func testTheHelicopterFliesAndTellsTheEffects() {
        for tempo in [1.3, 2, 2.9] {
            var moments = [DanceMoment](), top: Float = 0, turns: Float = 0, last: Float?
            act(.step(.helicopter), .stereo, tempo: tempo) { scene, moment in
                if let moment, !moments.contains(where: { $0.id == moment.id }) { moments.append(moment) }
                guard moment?.kind == .helicopter else { return }
                top = max(top, scene.ground.y)
                let angle = atan2(scene.trunk.x, scene.trunk.y)
                if let last, scene.trunk.z > 0.9 { turns += remainder(angle - last, 2 * .pi) }
                last = angle
            }
            XCTAssertEqual(moments.drop { $0.kind != .helicopter }.prefix(3).map(\.kind), [.helicopter, .takeOff, .land], "\(tempo) \(moments.map(\.kind))")
            XCTAssertGreaterThan(top, 0.2)
            XCTAssertGreaterThan(abs(turns) / (2 * .pi), 5)
            XCTAssertEqual(moments.first { $0.kind == .land && $0.strength > 0.5 }?.place.y, -0.52)
        }
    }

    func testChirpPecksInsteadOfFlying() {
        var pecks = [DanceMoment](), lowest: Float = 1
        act(.step(.peck), .chirp) { scene, moment in
            XCTAssertEqual(scene.trunk.z, 0)
            // The tip of the beak reaches the floor and never goes through it.
            let beak = (scene.transform * SIMD4(0, 0.07 - 0.6 * scene.body.x, 0.5, 1)).y
            lowest = min(lowest, beak)
            if let moment, moment.kind == .stomp, pecks.last?.id != moment.id { pecks.append(moment) }
        }
        XCTAssertEqual(pecks.count, 10)
        XCTAssertGreaterThan(lowest, -0.53)
        XCTAssertLessThan(lowest, -0.42)
        // The drum roll goes from one side to the other.
        XCTAssertGreaterThan(abs(pecks[2].place.x - pecks[8].place.x), 0.15)
    }

    func testEveryMoveTellsTheEffectsWhatItsDoing() {
        for step in CompanionStep.allCases {
            for character in CompanionLook.Character.allCases where step.suited(bird: character == .chirp) == step {
                var ids = Set<Int>(), kinds = Set<DanceMoment.Kind>()
                act(.step(step), character, seconds: 6) { _, moment in
                    guard let moment else { return }
                    ids.insert(moment.id)
                    kinds.insert(moment.kind)
                    XCTAssertTrue((0...1).contains(moment.progress), "\(step) \(moment)")
                    XCTAssertLessThan(abs(moment.place.x), 0.9, "\(step) \(moment)")
                    if [.takeOff, .land, .stomp].contains(moment.kind) { XCTAssertEqual(moment.place.y, -0.52, accuracy: 0.001, "\(step)") }
                }
                XCTAssertFalse(kinds.isEmpty, "\(step)")
                XCTAssertLessThan(ids.count, 26, "\(step) \(kinds)")
            }
        }
    }

    func testAnswersTellTheEffectsToo() {
        let expected: [(DancePartner.Reply, DanceMoment.Kind)] = [(.jump, .land), (.spin, .spin), (.clap, .clap), (.wave, .wave), (.low, .drop), (.cheer, .cheer), (.hop, .takeOff)]
        for (reply, kind) in expected {
            for character in CompanionLook.Character.allCases {
                var kinds = Set<DanceMoment.Kind>()
                act(reply, character, seconds: 3) { _, moment in if let moment { kinds.insert(moment.kind) } }
                XCTAssertTrue(kinds.contains(kind), "\(reply) \(character) \(kinds)")
            }
        }
    }

    func testTheTrunkNeverCoversAnEye() {
        for reply in [DancePartner.Reply.step(.helicopter), .step(.sprinkler), .step(.trumpet), .step(.sneeze), .wave, .invite, .cheer, .greet] {
            for side: Float in [-1, 1] {
                var closest: Float = 9
                act(reply, .stereo, side: side) { scene, _ in
                    guard scene.trunk.z > 0.3 else { return }
                    func screen(_ point: SIMD3<Float>) -> SIMD2<Float> {
                        let q = scene.transform * SIMD4(point, 1)
                        return SIMD2(q.x, q.y) * 7.5 / (7.5 - q.z)
                    }
                    let radius = 0.170 + 0.25 * (1 - scene.trunk.z), bend = 0.258 / radius
                    for eye in [scene.strokes[0], scene.strokes[4]] {
                        let middle = screen(SIMD3(eye.x + scene.face.z, scene.face.w - 0.52, 0.36))
                        for step in 1...8 {
                            let a = bend * Float(step) / 8, out = radius * (1 - cos(a)) * scene.trunk.z
                            let point = screen(SIMD3(scene.trunk.x * out, -0.179 + scene.trunk.y * out, 0.36 + radius * sin(a) * scene.trunk.z))
                            closest = min(closest, simd_length((point - middle) / SIMD2(0.05 + 0.058, 0.075 + 0.058)))
                        }
                    }
                }
                XCTAssertGreaterThan(closest, 1, "\(reply) \(side)")
                print("DANCE trunk and eyes, \(reply) \(side): \(closest)")
            }
        }
    }

    /// A mirror again: the trunk waves on the side they waved on, and Juju leans and looks where they are.
    func testJujusBodyGoesToTheirSide() {
        for side: Float in [-1, 1] {
            var waved = [Float]()
            act(.wave, .stereo, side: side, seconds: 2) { scene, _ in if scene.trunk.z > 0.6 { waved.append((scene.transform * SIMD4(scene.trunk.x, scene.trunk.y, 0, 0)).x) } }
            XCTAssertGreaterThan(waved.reduce(0, +) / Float(max(1, waved.count)) * side, 0.4, "the trunk")
            for character in CompanionLook.Character.allCases {
                let turned = scenes({ partner, time in if time >= 1 { partner.cue = .init(id: 1, reply: .spin, side: side) } }, character: character, seconds: 1.2).last!.transform.columns.2.x
                XCTAssertGreaterThan(turned * side, 0.3, "\(character) spins that way")
                let still = scenes({ _, _ in }, character: character, seconds: 3).last!
                let leaning = scenes({ partner, _ in partner.sway = 0.8 * side }, character: character, seconds: 3).last!
                XCTAssertGreaterThan((leaning.transform.columns.3.x - still.transform.columns.3.x) * side, 0.03, "\(character) leans")
                let looking = scenes({ partner, _ in partner.gaze.x = side }, character: character, seconds: 3).last!
                XCTAssertGreaterThan((looking.face.z - still.face.z) * side, 0.02, "\(character) looks")
            }
        }
    }

    func testAWaveIsAnsweredWithTheTrunkAndAFreezeWithAFreeze() {
        let wave = scenes { partner, time in if time >= 3 { partner.cue = .init(id: 1, reply: .wave) } }
        XCTAssertGreaterThan(wave.map(\.trunk.z).max()!, 0.95)
        XCTAssertLessThan(wave.last!.trunk.z, 0.001)
        let statue = scenes { partner, time in (partner.energy, partner.isFrozen) = (0.9, time >= 5 && time < 7) }
        XCTAssertLessThan(liveliness(statue[330..<400]), liveliness(statue[200..<270]) * 0.08)
        XCTAssertGreaterThan(statue[200..<270].map(\.ground.y).max()!, 0.04)
        XCTAssertLessThan(statue[330..<400].map(\.ground.y).max()!, 0.012)
        XCTAssertGreaterThan(liveliness(statue[470..<540]), liveliness(statue[200..<270]) * 0.6)
    }
}
