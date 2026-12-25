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
        for (text, step) in [("vis mig helikopteren", CompanionStep.helicopter), ("vis os pingvinen", .penguin), ("lav et backflip", .somersault), ("kan du lave en cartwheel", .cartwheel)] {
            XCTAssertTrue(isRequest(text), text)
            XCTAssertEqual(CompanionStep(spoken: text), step, text)
        }
        XCTAssertEqual(CompanionStep(spoken: "do a stage dive"), .stageDive)
        XCTAssertEqual(CompanionStep(spoken: "lav en baglæns salto"), .somersault)
        XCTAssertNil(CompanionStep(spoken: "show me your moves"))
        // Asking for music isn't asking for a dance.
        for text in ["play some disco", "give me some samba", "show me disco", "play the twist", "put on a waltz", "spil noget samba", "jeg vil høre en vals", "do you know the robot by kraftwerk"] { XCTAssertFalse(isRequest(text), text) }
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

    func testStepsStayInThePictureNextToAnEdge() {
        for step in CompanionStep.allCases {
            for (room, side) in [(SIMD2<Float>(0.08, 0.3), Float(-1)), (SIMD2(0.3, 0.08), 1)] {
                let far = scenes({ partner, time in
                    partner.room = room
                    if time >= 1 { partner.cue = .init(id: 1, reply: .step(step), side: side) }
                }, seconds: 6).map { $0.transform.columns.3.x }
                XCTAssertGreaterThan(far.min()!, -room.x - 0.11, "\(step)")
                XCTAssertLessThan(far.max()!, room.y + 0.11, "\(step)")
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
