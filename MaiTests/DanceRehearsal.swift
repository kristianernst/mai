import simd
@testable import Mai

// What the dance tests have in common: a routine played from joints to scenes, and a way to measure it.

/// Plays a routine through everything but the camera and the screen.
func dance(_ parts: [(ScriptedDancer.Act, Double)], view: Float = 0.5, gentle: Bool = false, distance: Float = 2.6, height: Float = 1.72, seated: Bool = false,
                   fold: ClosedRange<Float>? = nil, fps: Double = 60, bird: Bool = false, busy: Double = 0, frame each: (Double, DanceFloor) -> Void = { _, _ in }) -> [(time: Double, reply: DancePartner.Reply)] {
    var dancer = ScriptedDancer(parts: parts.map { .init(act: $0.0, seconds: $0.1) }), noise = SteadyNoise(11)
    (dancer.distance, dancer.height, dancer.isSeated) = (distance, height, seated)
    var floor = DanceFloor(isGentle: gentle, isBird: bird), cues = [(time: Double, reply: DancePartner.Reply)](), seen = 0, last = 0
    floor.frame = DanceFrame(picture: 0.75, view: view, fold: fold)
    floor.isOn = true
    for i in 0..<Int(dancer.length * fps) {
        let time = Double(i) / fps
        // A phone with a lot to do leaves frames out.
        if busy > 0, i > 0, Double.random(in: 0...1, using: &noise) < busy { continue }
        while Double(seen) / 30 <= time - 0.05 {
            let at = Double(seen) / 30
            floor.see(MotionSample(time: at, bodies: dancer.pose(at: at, noise: &noise).map { [$0] } ?? []))
            seen += 1
        }
        floor.advance(to: time, levels: nil)
        if let cue = floor.partner.cue, cue.id != last { last = cue.id; cues.append((time, cue.reply)) }
        each(time, floor)
    }
    return cues
}

func scenes(_ change: (inout DancePartner, Double) -> Void, character: CompanionLook.Character = .stereo, seconds: Double = 12, rate: Int = 60, moment each: (DanceMoment?) -> Void = { _ in }) -> [CompanionScene] {
    var rig = CompanionRig(), partner = DancePartner(), all = [CompanionScene]()
    for i in 0..<Int(seconds * Double(rate)) {
        var frame = CompanionFrame()
        frame.time = Double(i) / Double(rate)
        frame.isPlaying = true
        partner.beats = frame.time * 2
        partner.tempo = 2
        change(&partner, frame.time)
        frame.partner = partner
        all.append(rig.step(frame, look: CompanionLook(character: character)))
        each(rig.moment)
    }
    return all
}

/// How much the body moves altogether.
func liveliness(_ scenes: ArraySlice<CompanionScene>) -> Float {
    zip(scenes, scenes.dropFirst()).reduce(0) { $0 + simd_distance($1.0.transform.columns.3, $1.1.transform.columns.3) + simd_distance($1.0.transform.columns.1, $1.1.transform.columns.1) }
}

/// The biggest change from one frame to the next: turn, place, squash and trunk.
func worst(_ scenes: [CompanionScene]) -> SIMD4<Float> {
    zip(scenes, scenes.dropFirst()).reduce(into: SIMD4<Float>.zero) { worst, pair in
        let (a, b) = pair
        let turn = max(0, 1 - abs(simd_dot(simd_quatf(a.transform).vector, simd_quatf(b.transform).vector))).squareRoot()
        let trunk = simd_distance(SIMD2(a.trunk.x, a.trunk.y) * a.trunk.z, SIMD2(b.trunk.x, b.trunk.y) * b.trunk.z)
        worst = simd_max(worst, SIMD4(turn, simd_distance(a.transform.columns.3, b.transform.columns.3), abs(a.body.x - b.body.x), trunk))
    }
}

/// Runs one step after another, each of them interrupted by the next at another point.
func chain(_ bird: Bool, from first: Int, of parts: Int, rate: Int) -> (SIMD4<Float>, String) {
    let all = CompanionStep.allCases.filter { $0.suited(bird: bird) == $0 }
    var found = SIMD4<Float>.zero, name = ""
    for (i, a) in all.enumerated() where i % parts == first {
        for (j, b) in all.enumerated() {
            var rig = CompanionRig(), partner = DancePartner(), log = [CompanionScene]()
            let cut = 1 + 0.35 + Double((i * 7 + j * 3) % 17) * 0.2
            for n in 0..<Int((cut + 0.8) * Double(rate)) {
                var frame = CompanionFrame()
                (frame.time, frame.isPlaying) = (Double(n) / Double(rate), true)
                (partner.beats, partner.tempo, partner.energy) = (frame.time * 2, 2, 0.7)
                if frame.time >= 1 { partner.cue = .init(id: 1, reply: .step(a)) }
                if frame.time >= cut { partner.cue = .init(id: 2, reply: .step(b), side: -1) }
                frame.partner = partner
                let scene = rig.step(frame, look: CompanionLook(character: bird ? .chirp : .stereo))
                if frame.time > cut - 0.1 { log.append(scene) }
            }
            let step = worst(log)
            if step.max() > found.max() { name = "\(a) into \(b)" }
            found = simd_max(found, step)
        }
    }
    return (found, name)
}

/// Runs one answer from its first moment, a second into a dance.
func act(_ reply: DancePartner.Reply, _ character: CompanionLook.Character, tempo: Double = 2, side: Float = 1, seconds: Double = 8,
                 _ each: (CompanionScene, DanceMoment?) -> Void) {
    var rig = CompanionRig(), partner = DancePartner()
    for i in 0..<Int((seconds + 1) * 120) {
        var frame = CompanionFrame()
        (frame.time, frame.isPlaying) = (Double(i) / 120, true)
        (partner.beats, partner.tempo, partner.energy) = (frame.time * tempo, Float(tempo), 0.9)
        if i >= 120 { partner.cue = .init(id: 1, reply: reply, side: side) }
        frame.partner = partner
        let scene = rig.step(frame, look: CompanionLook(character: character))
        if i >= 120 { each(scene, rig.moment) }
    }
}
