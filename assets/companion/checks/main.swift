// Build with check.sh on macOS. Exercises only the value types used by the live renderer.
import Foundation
import simd

setvbuf(stdout, nil, _IOLBF, 0)

enum AgentState: Equatable, Sendable {
    case idle, playing, paused, listening, thinking, speaking
}

let decoder = JSONDecoder()
for invalid in ["null", "{}", #"{"character":"yeti","coat":"pink"}"#, #"{"character":2,"pads":[]}"#] {
    let look = try decoder.decode(CompanionLook.self, from: Data(invalid.utf8))
    precondition(look == CompanionLook())
}

for character in CompanionLook.Character.allCases {
    for pads in CompanionLook.Pads.allCases {
        let look = CompanionLook(character: character, pads: pads)
        let restored = try decoder.decode(CompanionLook.self, from: JSONEncoder().encode(look))
        precondition(restored == look)
    }
    let look = CompanionLook(character: character)
    var rig = CompanionRig()
    var input = CompanionFrame()
    input.isPlaying = true
    // A love reaction can earn one signature move, even across a burst of taps.
    var last: CompanionScene?
    var events = 0, flying = false
    for frame in 0..<3600 {
        input.time = Double(frame) / 120
        input.beat = (input.time * 4.8).truncatingRemainder(dividingBy: 2 * .pi)
        input.hearts = frame < 60 || (1200..<1260).contains(frame) ? 1 : 0
        let pose = rig.step(input, look: look)
        let isUp = pose.ground.y > 0.12
        if isUp && !flying && rig.choreography.figure == .step(.signature(bird: character == .chirp)) { events += 1 }
        flying = isUp
        if let last { precondition(abs(pose.trunk.z - last.trunk.z) < 0.09) }
        precondition(pose.move.x == (character == .chirp ? 1 : 0))
        last = pose
    }
    precondition(events == 1)
    input.blink = 0
    let still = rig.step(input, look: look, still: true)
    precondition(still.move.y == 0 && still.move.z == 0)
    precondition(still.strokes[0].w > 0.15)
    print(character, "passed")
}

/// Runs the signature move that a heart has earned, at an uneven tempo and with skipped ticks.
func flight(_ character: CompanionLook.Character, rate: Int, stop: Float = 2, each: (CompanionFrame, CompanionScene, Float?) -> Void) {
    var rig = CompanionRig(), f = CompanionFrame(), stopped = false
    f.isPlaying = true
    for frame in 0..<(rate * 12) {
        let dt = Double(frame % 29 == 0 ? 2 : 1) / Double(rate)
        f.time += dt
        f.beat = (f.beat + dt * (4.6 + 1.2 * sin(f.time * 2.71))).truncatingRemainder(dividingBy: 2 * .pi)
        f.hearts = f.time < 0.52 ? 1 : 0
        let isOn = rig.choreography.figure == .step(.signature(bird: character == .chirp))
        if isOn && rig.choreography.progress >= stop { stopped = true }
        if stopped { f.isPlaying = false }
        let scene = rig.step(f, look: CompanionLook(character: character))
        each(f, scene, isOn ? rig.choreography.progress : nil)
    }
}

// The tip goes around in one direction, eight times, above a body that really flies
// and comes back down on both feet, whatever the tempo and the frame rate.
for rate in [30, 60, 120] {
    var turns: Float = 0, last: Float?, top: Float = 0, ended: CompanionScene?
    flight(.stereo, rate: rate) { _, s, progress in
        if let progress, (0.33...0.78).contains(progress) {
            let angle = atan2(s.trunk.x, s.trunk.y)
            if let last {
                let step = remainder(angle - last, 2 * .pi)
                precondition(abs(step) < 1.9)
                turns += step
            }
            last = angle
            precondition(s.trunk.z > 0.97)
        }
        if progress != nil { top = max(top, s.ground.y) }
        if progress == nil && top > 0 && ended == nil { ended = s }
    }
    precondition(abs(turns) / (2 * .pi) > 5 && top > 0.2)
    let left = (ended!.left * SIMD4<Float>(-0.348, 0, 0, 1)).y, right = (ended!.right * SIMD4<Float>(0.348, 0, 0, 1)).y
    precondition(ended!.trunk.z < 0.01 && abs(min(left, right) + 0.52) < 0.02)
    print(rate, "Hz, the trunk went around", (abs(turns) / (2 * .pi) * 10).rounded() / 10, "times in the air, the body up to", top)
}

// Stop the song at any moment of it. The trunk bends back without a jump, and so does everything else.
for character in CompanionLook.Character.allCases {
    for stop in stride(from: Float(0.04), through: 0.96, by: 0.04) {
        var last: CompanionScene?, time = 0.0
        flight(character, rate: 120, stop: stop) { f, s, _ in
            if let last {
                let dt = Float(f.time - time)
                let tip = SIMD2(s.trunk.x, s.trunk.y) * s.trunk.z, before = SIMD2(last.trunk.x, last.trunk.y) * last.trunk.z
                precondition(simd_distance(tip, before) < 55 * dt && abs(s.trunk.z - last.trunk.z) < 11 * dt)
                precondition(simd_distance(s.transform.columns.3, last.transform.columns.3) < 3 * dt)
            }
            (last, time) = (s, f.time)
        }
        precondition(last!.trunk.z < 0.001 && last!.ground.y < 0.02)
    }
}
print("helicopters and pecks stopped at 24 moments end softly")

// Brief thoughts stay as facial dots. Longer ones can reverse in flight.
for character in CompanionLook.Character.allCases {
    let look = CompanionLook(character: character)
    var f = CompanionFrame()
    var rig = CompanionRig()
    _ = rig.step(f, look: look)
    f.dots = 1
    f.eyes = 0
    var previous: Float = 0
    for i in 1...240 {
        f.time = Double(i) / 120
        if i == 35 || i == 153 { f.dots = 0; f.eyes = 1 }
        if i == 42 { f.dots = 1; f.eyes = 0 }
        let amount = rig.step(f, look: look).orbs.x
        precondition(abs(amount - previous) < 0.063)
        if i < 10 || i == 240 { precondition(amount < 0.001) }
        if i == 152 { precondition(amount > 0.99) }
        previous = amount
    }
    f.dots = 1
    f.eyes = 0
    let quiet = rig.step(f, look: look, still: true)
    precondition(quiet.orbs.x == 0 && quiet.trunk.z == 0 && quiet.strokes[2].w > 0)
    print(character, "interruptible thinking and Reduce Motion passed")
}

// A request can belong to a previous song. Only the merged hip hop style
// needs disambiguating. Artist metadata may include several words.
let directions: [(String?, String?, CompanionGenre)] = [
    (nil, "rap", .unmarked), ("soundtrack", "play jazz", .unmarked),
    ("RAP", nil, .rap), ("Hip-Hop", nil, .hipHop), ("hiphop", "play rap!", .rap),
    ("hip hop", "change rap to hip hop", .hipHop), ("hip hop", "scrap that", .hipHop),
    ("vocal jazz", "rap", .jazz), ("indie folk", "rap", .folk), ("indie rock", nil, .rock),
    ("classical piano", "hip hop", .classical), ("electronic", nil, .electronic),
    ("drum and bass", nil, .electronic), ("R&B", nil, .soul), ("dream pop", nil, .pop),
    ("afrobeats", nil, .percussion), ("trip hop", "rap", .ambient)
]
for (style, request, expected) in directions {
    precondition(CompanionGenre(style: style, request: request) == expected)
}

for character in CompanionLook.Character.allCases {
    let look = CompanionLook(character: character)
    for rate in [30, 60, 120] {
        var rig = CompanionRig()
        var input = CompanionFrame()
        var previous = rig.step(input, look: look)
        // Follow the same rig through waits, reveals, cuts and whole songs.
        func advance(_ seconds: Double, still: Bool = false) -> [CompanionGenre] {
            var openings: [CompanionGenre] = []
            for _ in 0..<Int((seconds * Double(rate)).rounded()) {
                input.time += 1.0 / Double(rate)
                input.beat = (input.time * 4.72).truncatingRemainder(dividingBy: 2 * .pi)
                let s = rig.step(input, look: look, still: still)
                if s.emblem.x != previous.emblem.x {
                    precondition(previous.emblem.y < 0.025 || still)
                }
                if previous.emblem.y <= 0.5 && s.emblem.y > 0.5 {
                    openings.append(CompanionGenre(rawValue: Int(s.emblem.x))!)
                }
                if s.emblem.y > 0 {
                    precondition(s.deck.x == 0 && s.move.y < 0.02)
                }
                precondition((0...1).contains(s.emblem.y))
                // The aura lands softly, even when it is cut short, and never outlives its emblem.
                precondition((0...1).contains(s.aura.x) && (s.emblem.y > 0 || s.aura.x == 0))
                precondition(still || abs(s.aura.x - previous.aura.x) < 7.5 / Float(rate))
                previous = s
            }
            return openings
        }
        // Inferred music still dances, without a reveal between artists.
        input.themeSelected = false
        input.isPlaying = true
        for g in CompanionGenre.allCases {
            input.genre = g
            precondition(advance(0.8).isEmpty)
        }
        input.isPlaying = false
        input.isSpeaking = true
        input.themeSelected = true
        input.genre = .folk
        precondition(advance(1).isEmpty)
        input.genre = .jazz
        precondition(advance(1).isEmpty)
        input.isSpeaking = false
        input.isPlaying = true
        precondition(advance(0.8) == [.jazz])
        precondition(previous.emblem.y == 1)
        precondition(advance(0.4).isEmpty && previous.aura.x == 1)
        precondition(advance(1.5).isEmpty && previous.emblem.y == 0)
        // Keep the stage clear through the first accent and a change of track.
        precondition(advance(25).isEmpty)
        input.track = 217
        precondition(advance(10).isEmpty)
        input.isPaused = true
        input.isPlaying = false
        precondition(advance(1).isEmpty)
        input.isPaused = false
        input.isPlaying = true
        input.genre = CompanionGenre(style: "vocal jazz")
        precondition(advance(1.2).isEmpty)
        // Supersede a new cue before it opens.
        input.genre = .rock
        precondition(advance(0.1).isEmpty)
        input.genre = .pop
        precondition(advance(4) == [.pop])
        // Wait until grounded, then interrupt an open label with a new one.
        input.isPlaying = false
        precondition(advance(0.8).isEmpty)
        input.isPlaying = true
        input.genre = .rap
        precondition(advance(0.8) == [.rap])
        input.genre = .classical
        precondition(advance(2.5) == [.classical])
        input.genre = .electronic
        precondition(advance(1, still: true).isEmpty)
        precondition(advance(2).isEmpty)
        for g in CompanionGenre.allCases {
            input.isPlaying = false
            input.genre = g
            precondition(advance(0.6).isEmpty)
            input.isPlaying = true
            let expected: [CompanionGenre] = g == .unmarked ? [] : [g]
            precondition(advance(3) == expected)
            precondition(previous.emblem.y == 0)
        }
    }

    let motion = CompanionMotion()
    var date = Date(timeIntervalSinceReferenceDate: 0)
    var actor = CompanionRig()
    @MainActor func advance(_ pose: CompanionMotion.Pose, _ frames: Int, level: Float = 0) -> CompanionScene {
        var scene = CompanionScene()
        for _ in 0..<frames {
            date += 1.0 / 120
            motion.advance(to: date, pose: pose, sound: level)
            let f = CompanionFrame(motion, tint: .white, isDark: false, pose: pose)
            scene = actor.step(f, look: look)
            precondition(scene.strokes[0].w.isFinite && scene.strokes[0].w > 0)
            if scene.forms.x > 0.5 || scene.orbs.x > 0.5 { precondition(scene.gesture.w == 0) }
        }
        return scene
    }
    _ = advance(.init(), 1)
    let listening = advance(.init(state: .listening), 90, level: 0.75)
    precondition(listening.forms.z > 0.99 && listening.gesture.z > 0.2)
    precondition(advance(.init(state: .thinking), 100).orbs.x > 0.99)
    let speech = CompanionMotion.Pose(state: .speaking)
    for _ in 0..<90 { precondition(advance(speech, 1).orbs.x > 0.99) }
    let loud = advance(speech, 10, level: 1)
    precondition(loud.voice.x > 0.99 && loud.voice.y > loud.voice.z && loud.voice.z > loud.voice.w)
    let love = CompanionMotion.Pose(state: .playing, isLoving: true)
    var pulses = 0, up = false
    for _ in 0..<140 {
        let s = advance(love, 1)
        if s.gesture.x > 0.4 && !up { pulses += 1 }
        up = s.gesture.x > 0.4
    }
    let heart = advance(love, 1)
    precondition(pulses == 2 && heart.forms.x > 0.99 && heart.orbs.x == 0)
    precondition(heart.strokes[0].w < 0.04 && heart.emblem.y == 0)
    precondition(advance(.init(isUneasy: true), 90).forms.w > 0.99)
    precondition(advance(.init(state: .paused), 90).forms.y > 0.99)
    precondition(advance(.init(isPressed: true), 55).detail.w > 0.99)
    print(character, "one-shot theme reveals at 30/60/120 Hz, ears, voice bands, two heartbeats, worry, rest and press passed")
}

// Capture a phrase with fixed tempo. The two characters use different
// ankle locations, but share the same world coordinates and beat clock.
for character in CompanionLook.Character.allCases {
    let look = CompanionLook(character: character)
    let bird = character == .chirp
    var mirror: Float = 1
    func phrase(_ genre: CompanionGenre, _ target: CompanionStep, rate: Int) -> [CompanionScene] {
        var rig = CompanionRig()
        var input = CompanionFrame()
        input.genre = genre
        input.isPlaying = true
        var scenes = [CompanionScene]()
        for tick in 0...30*rate {
            input.time = Double(tick) / Double(rate)
            input.beat = (input.time * 1.5 * .pi).truncatingRemainder(dividingBy: 2 * .pi)
            if target != .scratch && target != .moonwalk {
                input.bands = SIMD3(repeating: input.time < 8 ? 0.18 : 0.91)
            }
            let scene = rig.step(input, look: look)
            if rig.choreography.figure == .step(target) {
                scenes.append(scene)
                mirror = rig.choreography.direction
            } else if !scenes.isEmpty {
                scenes.append(scene)
                break
            }
        }
        precondition(!scenes.isEmpty)
        let quiet = rig.step(input, look: look, still: true)
        precondition(quiet.deck.x == 0 && quiet.gesture.w == 0 && quiet.emblem.y == 0)
        precondition(quiet.ground.y == 0 && abs(quiet.middle.columns.1.y - 1) < 0.0001)
        return scenes
    }
    for rate in [30, 60, 120] {
        let jump = phrase(.unmarked, .jump, rate: rate)
        let spin = phrase(.classical, .pirouette, rate: rate)
        let freeze = phrase(.rap, .backspin, rate: rate)
        let scratch = phrase(.hipHop, .scratch, rate: rate)
        precondition(jump.contains { $0.ground.y > 0.21 && $0.middle.columns.2.z < -0.75 })
        precondition(freeze.contains { $0.middle.columns.1.y < -0.95 })
        precondition(spin.contains { $0.middle.columns.2.z < -0.97 })
        // Measure the toe against the floor even when the head bobs on the beat.
        precondition(spin.allSatisfy { s in
            let x: Float = bird ? 0.219 : 0.348
            let z: Float = bird ? 0.053 : 0
            let left = s.left * SIMD4(-x, 0, z, 1)
            let right = s.right * SIMD4(x, 0, z, 1)
            let centre = bird ? Float.infinity : s.middle.columns.3.y
            return abs(min(left.y, right.y, centre) + 0.52) < 0.0001
        })
        // The label follows the hand while it grips the record. Check
        // travel in both directions, along with an independent fader cut.
        let deck = scratch[((scratch.count-1)*22/100)...((scratch.count-1)*74/100)].map(\.deck)
        let hand = deck.map(\.z), fader = deck.map(\.w)
        let angle = deck[0].y - 0.96 * deck[0].z
        precondition(deck.allSatisfy { $0.x > 0.99 && abs($0.y - 0.96 * $0.z - angle) < 0.0001 })
        precondition(hand.min()! < -0.8 && hand.max()! > 0.8 && fader.min()! < -0.8 && fader.max()! > 0.6)
        precondition(scratch.last!.deck.x == 0)

        // The spin passes through a rear view before the small rebound.
        let rear = jump.min { $0.middle.columns.2.z < $1.middle.columns.2.z }!
        precondition(rear.middle.columns.2.z < -0.98 && rear.ground.y > 0.21)
        precondition(jump[Int((0.642 * Double(jump.count - 1)).rounded())].ground.y < 0.001)

        // During each glide the supporting toe stays planted while the
        // other shoe moves backwards. Alternate the support four times.
        let moonwalk = phrase(.pop, .moonwalk, rate: rate)
        for slide in 0..<4 {
            let support = slide.isMultiple(of: 2) ? mirror : -mirror
            func position(_ side: Float, at fraction: Double) -> SIMD4<Float> {
                let t = 0.18 + (Double(slide) + fraction) * 0.152
                let pose = moonwalk[Int((t * Double(moonwalk.count-1)).rounded())]
                let toe = SIMD4<Float>(side * (bird ? 0.219 : 0.348), 0, bird ? 0.053 : 0, 1)
                return (side < 0 ? pose.left : pose.right) * toe
            }
            precondition(simd_distance(position(support, at: 0.17), position(support, at: 0.83)) < 0.0001)
            precondition(mirror * (position(-support, at: 0.17).x - position(-support, at: 0.83).x) > 0.19)
        }
    }
    // A cut just before the inverted spin ends used to resume mid-trick.
    var rig = CompanionRig()
    var f = CompanionFrame()
    f.genre = .rap
    var last: CompanionScene?
    var stop: Int?
    for i in 0..<900 {
        if rig.choreography.figure == .step(.backspin) && rig.choreography.progress >= 0.46 { stop = i }
        f.bands = SIMD3(repeating: i < 480 ? 0.18 : 0.91)
        f.isPlaying = i >= (stop ?? -5) + 5
        f.isPaused = !f.isPlaying
        f.time = Double(i) / 60
        f.beat = (f.time * 4.72).truncatingRemainder(dividingBy: 2 * .pi)
        let s = rig.step(f, look: look)
        if let last {
            let a = simd_quatf(s.transform), b = simd_quatf(last.transform)
            precondition(abs(simd_dot(a.vector, b.vector)) > 0.96)
            precondition(simd_distance(s.transform.columns.3, last.transform.columns.3) < 0.10)
        }
        last = s
    }
    precondition(stop != nil)
    print(character, "jump, spin, freeze, record grip, fader, four planted slides and fast replay passed")
}

// Long sessions at different frame rates should stay mostly in one groove.
// A louder section must follow a quieter stretch. Steady loudness, a flat
// meter, or a single kick drum must never keep firing the big moves.
for rate in [30, 60, 120] {
    var quietTicks = 0, unmeteredTicks = 0, surprises = 0, accents = 0
    let seconds = 300
    for genre in CompanionGenre.allCases {
        var f = CompanionFrame()
        f.isPlaying = true
        f.genre = genre
        f.track = 1073 + genre.rawValue
        var score = CompanionChoreography()
        var lastRare = -100 * rate, lastEnd = -100 * rate, regular: CompanionChoreography.Figure?
        var count = 0
        for i in 0..<(seconds * rate) {
            f.beat = (Double(i) / Double(rate) * 4.72).truncatingRemainder(dividingBy: 2 * .pi)
            let previous = score.figure
            score.advance(f, bird: false, active: true, free: true, dt: 1 / Float(rate), snap: i == 0)
            unmeteredTicks += 1
            if score.figure == nil {
                if previous != nil { lastEnd = i }
                quietTicks += 1
            } else if previous == nil {
                precondition(i >= 12*rate && i-lastEnd >= 7*rate)
                if score.rare {
                    precondition(i >= 68*rate && i-lastRare >= 81*rate)
                    lastRare = i
                    count += 1
                } else {
                    if let regular { precondition(score.figure == regular) }
                    regular = score.figure
                    accents += 1
                }
            }
        }
        precondition(regular != nil)
        if genre == .classical || genre == .ambient { precondition(count == 0) }
        else { precondition((1...3).contains(count)) }
        surprises += count
    }
    let share = Double(quietTicks) / Double(unmeteredTicks)
    precondition(share > 0.80)
    print(rate, "Hz, one hour across 12 styles without levels", (share * 1000).rounded()/10,
          "% groove,", accents, "familiar phrases,", surprises, "rare moves")

    for sample in 0...5 {
        var score = CompanionChoreography()
        var f = CompanionFrame()
        f.genre = .rock
        f.isPlaying = true
        var rare = [Int]()
        for i in 0..<(180 * rate) {
            let time = Double(i)/Double(rate)
            let t = time.truncatingRemainder(dividingBy: 10)
            f.beat = (time * 4.7).truncatingRemainder(dividingBy: 2 * .pi)
            switch sample {
            case 0: f.bands = .zero
            case 1: f.bands = SIMD3(repeating: 0.91)
            case 2: f.bands = SIMD3(repeating: (8..<8.05).contains(t) ? 0.97 : 0.16)
            case 3: f.bands = t >= 8 ? SIMD3(1,0.07,0.07) : .zero
            case 4: f.bands = SIMD3(repeating: t >= 8 ? 0.94 : 0.16)
            default:
                // Changing songs from quiet to loud is not a musical drop.
                f.track = Int(time)/2
                f.bands = SIMD3(repeating: t >= 8 ? 0.94 : 0.16)
            }
            let previous = score.figure
            score.advance(f, bird: false, active: true, free: true, dt: 1/Float(rate), snap: i == 0)
            if sample == 0 { precondition(score.figure == nil) }
            if previous == nil && score.rare {
                precondition(score.figure == .step(.stageDive) || score.figure == .step(.signature(bird: false)))
                if let last = rare.last { precondition(i-last >= 55*rate) }
                rare.append(i)
            }
        }
        if sample == 4 {
            precondition((2...3).contains(rare.count) && (8*rate...10*rate).contains(rare[0]))
            print(rate, "Hz, 18 lifts over three minutes, rock highlights at", rare.map { Double($0)/Double(rate) })
        } else { precondition(rare.isEmpty) }
    }
}
