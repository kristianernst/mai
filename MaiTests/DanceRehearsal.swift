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

/// The middle line of a body that lies down, from the shoes or the tail to the top of the head or the beak, and how high above the floor its underside is.
func line(_ s: CompanionScene) -> [(at: SIMD3<Float>, low: Float)] {
    let bird = s.move.x > 0, build = Spine.Build(bird: bird)
    return (0...25).map { k in
        let i = min(15, k), place = k < 16 ? build.bends * Float(k) / 15 : build.bends + (build.length - build.bends) * Float(k - 15) / 10
        let m = s.bent(bird ? SIMD3(0, 0.55, place - 0.54) : SIMD3(0, place, 0)), at = m.columns.3, size = build.girth(place) * SIMD2(s.girth[i].z, s.girth[i].w)
        let across = m.columns.0.y * size.x, deep = (bird ? m.columns.1.y : m.columns.2.y) * size.y
        return (SIMD3(at.x, at.y, at.z), at.y + 0.52 - (across * across + deep * deep).squareRoot())
    }
}

/// How much of the square Juju is drawn in stays free on the left, on the right and at the top, as a share of its width.
/// Goes around the body, the headphones or the shoes, the beak and the arms, with the camera of Companion.h and the tips of the coat.
func air(_ s: CompanionScene) -> SIMD3<Float> {
    let bird = s.move.x > 0, build = Spine.Build(bird: bird), lens = (bird ? 1.185 : 1.15) * (1 - 0.068 * s.detail.y), fur: Float = 0.02
    var free = SIMD3<Float>(repeating: 9)
    func see(_ q: SIMD4<Float>) {
        let zoom = lens * 7.5 / (7.5 - q.z), x = q.x * zoom, y = (q.y - (bird ? 0.053 : 0.026)) * zoom
        free = simd_min(free, (1 - SIMD3(-x, x, y) - fur) / 2)
    }
    /// A place on somebody who stands, or on something that sits at `on` and keeps its shape.
    func see(_ p: SIMD3<Float>, on: SIMD3<Float>? = nil) {
        see(s.flex.x > 0 ? s.bent(p, riding: on).columns.3 : s.transform * SIMD4(p * SIMD3(1 + 0.34 * s.body.x, 1 - s.body.x, 1 + 0.34 * s.body.x) - SIMD3(0, 0.52, 0), 1))
    }
    func ball(_ at: SIMD3<Float>, _ size: SIMD3<Float>, _ each: (SIMD3<Float>) -> Void) {
        for i in 0..<12 { for k in 0...6 { let a = Float(i) * .pi / 6, b = Float(k) * .pi / 6; each(at + size * SIMD3(cos(a) * sin(b), cos(b), sin(a) * sin(b))) } }
    }
    for k in 0...24 {
        // The cloud gets narrower towards the top.
        let place = build.length * Float(k) / 24, size = build.girth(place) * SIMD2(bird ? 1 : 1 - 0.25 * place * place * place * place, 1)
        for i in 0..<16 { let a = Float(i) * .pi / 8, x = cos(a) * size.x, deep = sin(a) * size.y; see(bird ? SIMD3(x, 0.55 - deep, place - 0.54) : SIMD3(x, place, deep)) }
    }
    if bird {
        // The tuft and the tail feather.
        for tip in [SIMD3<Float>(0.125, 1.12, -0.07), SIMD3(0.44, 0.80, -0.50)] { see(tip) }
        ball(SIMD3(0, 0.529, 0.46), SIMD3(0.13, 0.05, 0.12)) { see($0, on: SIMD3(0, 0.529, 0.40)) }
        for (foot, side) in [(s.left, Float(-1)), (s.right, 1)] { ball(SIMD3(0.219 * side, 0.091, 0.053), SIMD3(0.137, 0.091, 0.179)) { see(foot * SIMD4($0, 1)) } }
        return free
    }
    for side: Float in [-1, 1] {
        let ear = SIMD3<Float>(0.56 * side, 0.492, 0.035)
        ball(ear, SIMD3(0.098, 0.138, 0.155)) { see($0, on: ear) }
        guard s.gesture.w > 0.03 else { continue }
        // The arms, as paired() in Companion.metal draws them.
        let open = s.gesture.w, from = -0.45 + 0.80 * open, bend = 0.12 + 0.98 * open, long = 0.84 * open / bend * (1 - 0.42 * s.flex.x), on = SIMD3(0.46 * side, 0.36, 0.10)
        ball(.zero, .one) { axis in
            let t = 0.5 + 0.5 * axis.y, a = from + bend * t, fist = min(1, 1.6 * open) * (0.022 + 0.040 * t * t) + 0.052, thick = fist * (1 + 0.45 * s.flex.x)
            see(SIMD3(side * (0.44 + long * (sin(a) - sin(from)) - sin(a) * thick * axis.x), 0.22 + long * (cos(from) - cos(a)) + cos(a) * thick * axis.x, 0.19 + 0.10 * open * t * (2 - t) + thick * axis.z), on: on)
        }
    }
    return free
}

/// How far Juju reaches to either side. Standing, it's two thirds of a unit from the middle to either headphone.
func reach(_ s: CompanionScene) -> (left: Float, right: Float) {
    guard s.flex.x > 0 else { return (s.transform.columns.3.x - 0.66, s.transform.columns.3.x + 0.66) }
    let all = line(s).map(\.at.x)
    return (all.min()! - 0.2, all.max()! + 0.2)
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
