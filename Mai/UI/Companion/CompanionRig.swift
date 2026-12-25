import simd

/// Mirrors Uniforms in Companion.metal. No storage is created per pose.
struct CompanionScene {
    var transform = matrix_identity_float4x4
    var stage = matrix_identity_float4x4
    var left = matrix_identity_float4x4, middle = matrix_identity_float4x4, right = matrix_identity_float4x4
    var trunk = SIMD4<Float>.zero      // swing direction, reach, angular speed
    var orbs = SIMD4<Float>.zero       // thinking amount and three heights
    var forms = SIMD4<Float>.zero      // heart, nest, ears, bristling
    var voice = SIMD4<Float>.zero      // speech shape, centre and two delayed levels
    var gesture = SIMD4<Float>.zero    // heartbeat, left and right ear, wing
    var detail = SIMD4<Float>.zero     // sleep or smile, framing, ruffle, tap
    var body = SIMD4<Float>.zero       // compression, trailing roll and pitch, hop
    var pads = SIMD4<Float>.zero       // sRGB, pulse
    var light = SIMD4<Float>.zero      // album colour, night
    var face = SIMD4<Float>.zero       // hearts, centre stroke, gaze x, gaze y
    var ground = SIMD4<Float>.zero     // shift, lift, wing beat, pixel size
    var move = SIMD4<Float>.zero       // bird, special, beat, voice
    var emblem = SIMD4<Float>.zero     // emblem, reveal, musical phase, age
    var deck = SIMD4<Float>.zero       // reveal, vinyl angle, scratch, fader
    var sneakers = SIMD4<Float>.zero   // how far they're on, with the legs that belong to them
    var aura = SIMD4<Float>.zero       // how far it wraps around Mai, the emblem's place, a layer in front
    var strokes = InlineArray<5, SIMD4<Float>>(repeating: .zero)
    var leftHalf = SIMD4<Float>.zero, rightHalf = SIMD4<Float>.zero    // how far they swing, how round they are
    var neck = SIMD4<Float>.zero       // the head's own tilt: axis, angle
    var rump = SIMD4<Float>.zero       // on, how far the head has turned, tail fan, its sway
    var flex = SIMD4<Float>.zero       // bent, how soft it lies, size of the head, hands that grow with the arms
    var ahead = SIMD4<Float>.zero      // where a bent body looks, how much more room the picture has
    var root = matrix_identity_float4x4
    var spine = InlineArray<16, SIMD4<Float>>(repeating: .zero), girth = InlineArray<16, SIMD4<Float>>(repeating: .zero)
    var bend = SIMD4<Float>.zero       // limbo: how far over backwards, how flat, how far the camera looks down, smoke
    var barFrom = SIMD4<Float>.zero, barTo = SIMD4<Float>.zero  // the ends of the bar, how much of it is there, how far it's lit
    var fire = SIMD4<Float>.zero       // how high it burns, how hot, sparks and where along the bar
    var ember = SIMD4<Float>.zero      // where the bar is going, a clock
    var wick = SIMD4<Float>.zero       // the top of the head, and how large a flame is on it
    /// Not part of Uniforms. Nothing reads it in a room.
    var space = SpaceLight()

    /// How much larger than Juju's square the picture has to be: the fire of the limbo goes past it on every side.
    /// In space there's more room already, and no bar burns while an emblem is up.
    var room: Float { barFrom.w + wick.w + bend.w > 0 && !space.isOn && emblem.y == 0 ? 1.6 : 1 }

    /// One of the moves is on that need the larger shader: feet or halves of a peach, a body that bends, sneakers, arms or a flame.
    var isReshaped: Bool { rump.x > 0 || flex.x > 0 || flex.w > 0 || bend.x > 0 || sneakers.x > 0 || barFrom.w > 0 || wick.w > 0 || move.x == 0 && gesture.w > 0 }
}

/// Mirrors Cosmos in Space/Starlight.h. The room and the world are already mixed in here.
struct SpaceLight {
    var key = SIMD4<Float>.zero, rim = SIMD4<Float>.zero, fill = SIMD4<Float>.zero, shade = SIMD4<Float>.zero, side = SIMD4<Float>.zero, hue = SIMD4<Float>.zero, pads = SIMD4<Float>.zero, ground = SIMD4<Float>.zero
    var toKey = SIMD4<Float>.zero, toRim = SIMD4<Float>.zero
    var deep = SIMD4<Float>.zero, body = SIMD4<Float>.zero, accent = SIMD4<Float>.zero, glow = SIMD4<Float>.zero, spark = SIMD4<Float>.zero
    var frame = SIMD4<Float>.zero, drift = SIMD4<Float>.zero
    var glass = SIMD4<Float>.zero, bowl = SIMD4<Float>.zero, neck = SIMD4<Float>.zero, pinch = SIMD4<Float>.zero, seat = SIMD4<Float>.zero, tilt = SIMD4<Float>.zero
    var puffs = InlineArray<3, SIMD4<Float>>(repeating: .zero)

    /// Zero in a room, where Juju is drawn exactly as it always was.
    var margin: Float { frame.x }
    var isOn: Bool { frame.x > 0 }
    var hasHelmet: Bool { neck.w > 0.12 }

    init() {}

    init(_ space: CompanionSpace, night: Float) {
        let gone = min(1, max(0, space.amount))
        func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }
        /// The hue of a colour at a brightness of our choice, so that every world lights Juju equally well.
        func lamp(_ c: SIMD3<Float>, white: Float, bright: Float) -> SIMD3<Float> {
            let pure = mix(c / max(0.0001, c.max()), .one, white)
            return pure * (bright / simd_dot(pure, SIMD3(0.2126, 0.7152, 0.0722)))
        }
        // The light is where the picture is brightest, and in a dark world Juju is darker too.
        var to = simd_normalize(space.light), shine = mix(space.spark, space.glow, 0.5), bright: Float = 0.66
        if let seen = space.lamp {
            // A sky that's bright all around says little about the way. Then it's the way light falls in most pictures.
            let way = SIMD3(seen.way.x * 1.3, max(0.06, seen.way.y), max(0.28, min(0.50, seen.way.z)))
            to = simd_normalize(mix(to, simd_normalize(way), DancePose.ramp(seen.way.w, 0.12, 0.60)))
            shine = mix(SIMD3(seen.key.x, seen.key.y, seen.key.z), shine, 0.25)
            bright = 0.56 + 0.28 * DancePose.ramp(seen.rest.w, 0.03, 0.26)
        }
        key = SIMD4(mix(SIMD3(1, 0.902, 0.79), lamp(shine, white: 0.40, bright: bright), gone), 1 / (1.54 - 0.50 * gone))
        // From the right shines the world's accent, from the left whatever of its colours is most unlike it.
        func pure(_ c: SIMD3<Float>) -> SIMD3<Float> { c / max(0.0001, c.max()) }
        let first = pure(space.accent)
        var other = SIMD3<Float>.zero, all: Float = 0.0001
        for c in [space.deep, space.body, space.glow] {
            let q = pure(c), vivid = 1 - q.min(), weight = pow(simd_distance(q, first) * vivid, 5) + 0.0001
            other += q * weight
            all += weight
        }
        // Further apart than they are, for worlds that only know one colour.
        other = pure(other / all)
        other = pure(simd_max(other + 0.45 * (other - first), SIMD3(repeating: 0.02)))
        /// As bright as an eye allows. Blue needs more light than yellow to look the same, but not all of it.
        func gel(_ c: SIMD3<Float>, _ bright: Float) -> SIMD3<Float> {
            let q = mix(c, .one, 0.03), seen = simd_dot(q, SIMD3(0.2126, 0.7152, 0.0722))
            return q * (bright / pow(seen, 0.62))
        }
        var across = first, graze = other
        if let seen = space.lamp {
            /// What was measured is a mix of everything over there, and pale. Without its grey it's the light again.
            func rgb(_ c: SIMD4<Float>) -> SIMD3<Float> { let q = SIMD3(c.x, c.y, c.z); return simd_max(q - 0.82 * q.min(), SIMD3(repeating: 0.02)) }
            graze = mix(pure(rgb(seen.key)), other, 0.18)
            across = seen.other.w > 0 ? pure(rgb(seen.other)) : first
            ground = SIMD4(rgb(seen.floor) * (min(0.5, seen.floor.w * 2.2) * gone), 0)
        } else { ground = SIMD4(space.body / max(0.0001, space.body.max()) * (0.10 * gone), 0) }
        rim = SIMD4(mix(SIMD3(0.70, 0.82, 1), gel(across, 0.62), gone), 1.10 * gone)
        hue = SIMD4(mix(SIMD3(1, 0.902, 0.79), gel(graze, 0.96), gone), 0.85 * gone)
        let sky = lamp(mix(space.deep, space.body, 0.4), white: 0.05, bright: 0.066)
        shade = SIMD4(sky * gone, gone)
        let day = SIMD3<Float>(0.185, 0.195, 0.223), dusk = SIMD3<Float>(0.091, 0.112, 0.16)
        let indoors: SIMD3<Float> = mix(day, dusk, night)
        fill = SIMD4(mix(indoors, sky * 0.75, gone), 0)
        toKey = SIMD4(simd_normalize(mix(SIMD3(-0.724, 0.612, 0.319), to, gone)), 0)
        side = SIMD4(-0.90 * min(1, max(-1, -2 * toKey.x)), 0.19, -0.38, (0.42 - 0.50 * gone) * key.w)
        toRim = SIMD4(simd_normalize(mix(SIMD3(0.838, 0.458, -0.294), simd_normalize(SIMD3(-to.x * 1.35, 0.42, -0.55)), gone)), 0)
        (deep, body, accent) = (SIMD4(space.deep, 0), SIMD4(space.body, 0), SIMD4(space.accent, 0))
        (glow, spark) = (SIMD4(space.glow, 0), SIMD4(space.spark, 0))
        frame = SIMD4(max(1, space.margin), 1 + (space.shadow - 1) * gone, 0, 0)
    }
}

/// Secondary motion runs on CompanionMotion's accumulated time. In particular,
/// changing tracks can't restart the step or change the plant foot.
struct CompanionRig {
    private var lastTime: Double?
    private var weight = Spring(), accent = Spring(), bubbles = Spring()
    private var forms = Spring(), ear = Spring(), signal = Spring(), focus = Spring()
    private var style = Spring()
    private var emblem = ThemeReveal()
    private var betweenMoves = true
    private var posture = Spring(), followThrough = Spring(), followStep = Spring()
    private var orientation = Spring()
    private(set) var choreography = CompanionChoreography()
    /// For the effects around the dancer: what it's doing, and how worked up the dance is, 0 to 1.
    var moment: DanceMoment? { teller.current }
    private(set) var heat: Float = 0
    private var teller = MomentTeller()
    private var character: CompanionLook.Character?
    private var dance = Dance(), duet = PartnerDance()
    private var weightless = Weightless(), host = Host()
    private var rump = Rump()
    private var thoughtAge: Float = 0
    private var lastLove = false
    private var hopAge: Float = 1
    private var barWas: SIMD3<Float>?, candle: Float = 0, smoke: Float = 1

    struct Spring {
        var value = SIMD4<Float>.zero, velocity = SIMD4<Float>.zero

        mutating func follow(_ goal: SIMD4<Float>, frequency: Float, damping: Float = 0.88, dt: Float, snap: Bool = false) {
            if snap { value = goal; velocity = .zero; return }
            let n = max(1, Int(ceil(dt * 240))), step = dt / Float(n)
            for _ in 0..<n {
                velocity += ((goal - value) * (frequency * frequency) - velocity * (2 * frequency * damping)) * step
                value += velocity * step
            }
        }
    }

    mutating func step(_ f: CompanionFrame, look: CompanionLook, still: Bool = false, in space: CompanionSpace = .room) -> CompanionScene {
        let dt = Float(min(1 / 15.0, max(0, f.time - (lastTime ?? f.time))))
        let snap = still || lastTime == nil || character != look.character
        character = look.character
        lastTime = f.time
        let t = still ? 0 : Float(f.time)
        let love = saturate(f.hearts), level = saturate(f.level)
        let clear = f.isUneasy ? Float.zero : 1 - love
        let attention = saturate(f.attention * f.eyes) * clear
        let rest: Float = f.isPaused ? clear : 0
        let bird = look.character == .chirp
        let dancing = !still && f.isPlaying && !f.isUneasy && love <= 0.01 && f.partner == nil
        emblem.advance(f, playing: dancing, free: betweenMoves, dt: dt, snap: snap, still: still)
        let show = emblem.amount
        let active = dancing && !emblem.busy
        choreography.advance(f, bird: bird, active: active, free: betweenMoves, dt: dt, snap: snap)
        let phase = still ? 0 : choreography.phase
        var d = dance.sample(choreography, bird: bird, active: active, snap: snap, dt: dt)
        if let partner = f.partner {
            d = duet.sample(partner, genre: f.genre, blink: f.blink, bird: bird, dt: dt, snap: snap)
            host.entertain(space.company, &d, partner, bird: bird, dt: dt, snap: snap)
        } else if f.trick < 1, !still {
            d = (f.trickStep ?? .somersault).suited(bird: bird).pose(f.trick, bird: bird, mirror: 1, style: f.genre)
            d.mix = DancePose.ramp(f.trick, 0, 0.07) * DancePose.ramp(f.trick, 1, 0.93)
        }
        let flies = weightless.enter(space, bird: bird, isGentle: still || f.partner?.isGentle == true, ducks: d.bar.spread * d.mix > 0.05 || candle > 0 || smoke < 1, dt: dt, snap: snap)
        if flies { weightless.lighten(&d, dt: dt) }
        /// What the pair leaves of a soloist's own beat.
        let solo = f.partner == nil ? 1 : 1 - d.mix
        betweenMoves = d.mix < 0.005
        let mix = d.mix, ordinary = 1 - mix
        // Listening is also entered by holding the character. Give the
        // ears room to rise and let the pressed pose release into that pose.
        let listening: Float = f.isListening ? clear : 0
        let target = SIMD4(love, rest, listening, f.isUneasy ? Float(1) : 0)
        forms.follow(still ? .zero : target, frequency: 15, damping: 0.88, dt: dt, snap: snap)
        let settled = simd_clamp(forms.value, .zero, .one)
        let shape = settled.replacing(with: Float.zero, where: settled .< SIMD4(repeating: 0.0001))
        let heart = shape.x, nest = shape.y, ears = shape.z
        let sound = level * listening
        let flick = max(0, sin(t * 3.2)) * ears
        let leftEar = sound * 0.34 + 0.15 * flick
        let rightEar = sound * 0.47 - 0.09 * flick
        ear.follow(SIMD4(leftEar, rightEar, level, signal.value.y), frequency: 21, damping: 0.62, dt: dt, snap: snap)
        signal.follow(SIMD4(level, ear.value.z, ear.value.w, saturate(f.press)), frequency: 25, damping: 0.84, dt: dt, snap: snap)
        let press = 0.53 * saturate(f.press) + 0.47 * saturate(signal.value.w)
        let groove: Float = f.isPlaying && !f.isUneasy && !still ? (1 - love) : 0
        weight.follow(SIMD4(groove, f.isUneasy ? 1 : 0, rest, attention), frequency: 19, dt: dt, snap: snap)
        accent.follow(SIMD4(look.pads.rgb(f.tint), f.isDark ? 1 : 0), frequency: 21, dt: dt, snap: snap)
        // One foot stays under the centre of mass while the other toe taps.
        // Shift the emphasis between the shoulders and feet over several bars.
        let breadth = 0.5 + 0.5 * sin(0.39*t + 0.46*sin(0.21*t))
        let energy = choreography.drive
        let weightShift = 0.44 + 0.34*energy + 0.18*breadth
        let play = saturate(weight.value.x) * weightShift * (1 - 0.88 * show)
        let worry = weight.value.y, sleep = weight.value.z, listen = weight.value.w
        // Lean onto the supporting foot *before* freeing the other foot.
        // Leave both on the ground through the change of support.
        let music = music(f, play: play, dt: dt, snap: snap)
        let swing = phase + music.x * sin(phase * 2)
        let sway = sin(swing) * play
        let downbeat = cos(phase * 2) * play
        // The gaze finds its target first. The head follows on a longer
        // spring, with held beats of stillness between the two glances.
        let quiet = saturate(1 - play - sleep - worry - love - f.dots - f.bars - listen)
        let cycle = t.truncatingRemainder(dividingBy: 10.4)
        let gaze = ease((cycle - 1.32) / 0.11) - ease((cycle - 2.45) / 0.15)
        let back = ease((cycle - 5.84) / 0.14) - ease((cycle - 6.84) / 0.12)
        let aim = (gaze - back) * quiet
        focus.follow(SIMD4(aim, focus.value.x, abs(aim), 0), frequency: 23, damping: 0.90, dt: dt, snap: snap)
        let breath = sin(t * 1.65) * (1 - play) * (1 - sleep * 0.65)
        orientation.follow(SIMD4(f.turn, still ? 0 : f.shake, 0, 0), frequency: 27, damping: 0.84, dt: dt, snap: snap)
        let shake = orientation.value.y
        let voice = level * saturate(f.bars)
        let grooveWidth: Float = bird ? 0.084 : 0.076

        // Gather, take off, coast under gravity, then absorb the landing.
        if snap { hopAge = 1 }
        else if love > 0.18 && !lastLove && hopAge > 0.4 { hopAge = 0 }
        else { hopAge = min(1, hopAge + dt) }
        lastLove = love > 0.18
        let travel = saturate((hopAge - 0.096) / 0.35)
        let arc = 4 * travel * (1 - travel)
        let end = 1 - arc
        let hop = 0.111 * arc * (1 - end * end * end)
        let gather = pulse(hopAge / 0.125)
        let landing = pulse((hopAge - 0.422) / 0.145)
        let crouch = 0.047 * gather + 0.035 * landing + 0.073 * press * (1 - ears)
        let headWeight = 0.72 + 0.46 * (1 - breadth) + 0.19 * cos(swing - 0.6)
        let nod = -0.078 * headWeight * (1 + music.y) * cos(2 * swing - 0.49) * play
            + 0.021 * music.w * sin(phase * 4 - 0.8)
        let shift = sway * grooveWidth + 0.009 * shake + f.lean * 0.63
        let tilt = -f.tilt * 0.013 + 0.026 * worry - 0.028 * shake
        let rock = -sin(swing - 0.47) * play * (1 + music.z) * 0.117
        let turn = sin(phase + 0.61) * play * (0.165 + 0.059 * breadth)
        let idle = 1 - play
        let seek = 0.118 * focus.value.y + 0.045 * sin(t * 2.19) * ears
        let yaw = seek + turn + 0.043 * sin(t * 0.88) * idle * (1 - sleep) + 0.294 * listen + 0.17 * shake
        let pitch = nod + 0.024 * breath + 0.042 * sleep - 0.032 * focus.value.z - 0.104 * listen - 0.093 * voice
        let bow = 0.17 * (gather + landing) - 0.124 * arc + 0.106 * press * (1 - ears)
        let cock = 0.074 * ears - 0.055 * focus.value.y + 0.05 * worry
        let roll = cock + tilt + rock + 0.022 * sin(t * 1.33) * idle + 0.075 * arc

        // Roll the torso as a single mass. The small after-motion lives in the
        // flexible crest and ear cushions, never in the length of the spine.
        // Follow the emblem up with the eyes, then tip the head to meet it.
        let glanceUp = SIMD4<Float>(0.53, -0.31, 0.115, 0) * show
        posture.follow(SIMD4(yaw, pitch + bow, roll, voice) + glanceUp, frequency: 29, damping: 0.77, dt: dt, snap: snap)
        followThrough.follow(posture.value, frequency: 17, damping: 0.64, dt: dt, snap: snap)
        let facing = orientation.value.x - 0.166
        let facingRotation = simd_quatf(angle: facing, axis: SIMD3(0, 1, 0))
        let attitude = posture.value
        let trailing = followThrough.value - attitude
        let floor = facingRotation * simd_slerp(simd_quatf(real: 1, imag: .zero), d.root, mix)
        let spin = floor * rotation(yaw: ordinary * attitude.x + mix * d.yaw,
                                    pitch: ordinary * (0.068 + attitude.y) + mix * d.pitch,
                                    roll: ordinary * attitude.z + mix * d.roll)
        let bounce = (bird ? 0.015 : 0.019) * (play - downbeat)
        let lift = hop + bounce + 0.005 * breath + 0.018 * attitude.w - 0.016 * sleep
        var travelOffset = SIMD3(d.x, d.lift, d.z) * mix
        if d.stride != 0 { travelOffset += floor.act(SIMD3(0, 0, d.stride * mix)) }
        let resting = SIMD3(shift, lift, 0.057 * listen - 0.018 * downbeat)
        var translation = travelOffset + floor.act(resting * ordinary + SIMD3(d.lean, d.bob, d.hips) * mix)
        if flies {
            // Glass doesn't go through the floor. Upside down all of Juju stands on it, on its feet only the head gives way.
            let rise = weightless.rise(spin, at: translation, squash: crouch * ordinary + d.squash * mix, dt: dt)
            translation.y += rise
            travelOffset.y += rise * (1 - DancePose.ramp(floor.act(SIMD3(0, 1, 0)).y, 0.55, 0.95))
        }

        var s = CompanionScene()
        s.transform = simd_float4x4(spin)
        s.transform.columns.3 = SIMD4(translation, 1)
        s.stage = simd_float4x4(facingRotation)
        let trunk = Trunk(axis: d.trunk.axis, reach: d.trunk.reach * mix, whirl: d.trunk.whirl * mix)
        s.trunk = SIMD4(trunk.axis.x, trunk.axis.y, trunk.reach, trunk.whirl)
        let kick = max(-1, min(1, (d.left.y - d.right.y) * 9))
        let step = sin(phase - 0.42) * play * ordinary + kick * mix
        s.move = SIMD4(bird ? 1 : 0, ease(trunk.reach / 0.62), step, voice + d.beak * mix)
        // Sample the axes, not an angle that wraps at the end of a turn.
        // The soft parts lag and settle after the dancer has already stopped.
        let upper = SIMD4(d.roll, d.pitch, sin(d.turn), cos(d.turn) - 1) * mix
        followStep.follow(upper, frequency: 25, damping: 0.72, dt: dt, snap: snap)
        let drift = followStep.value - upper
        let lag = drift.z * cos(d.turn) - drift.w * sin(d.turn)
        let cushion = min(0.19, max(-0.19, drift.x * 0.61 + lag * 0.078))
        let crest = min(0.21, max(-0.21, drift.y * 0.71))
        s.body = SIMD4(crouch * ordinary + d.squash * mix, trailing.z * ordinary + cushion,
                       trailing.y * ordinary + crest, hop + max(0, travelOffset.y))
        s.deck = d.deck
        s.deck.x *= mix
        s.sneakers.x = saturate(d.sneakers * mix)
        s.emblem = SIMD4(Float(emblem.label.rawValue), show, phase, emblem.age)
        s.aura = SIMD4(emblem.wrap, emblem.place.x, emblem.place.y, 0)
        s.forms = shape
        let heartBeat = pulse((hopAge - 0.48) / 0.24) + 0.53 * pulse((hopAge - 0.74) / 0.19)
        let wing = bird && !still ? 0.28 * play : 0
        s.gesture = SIMD4(heartBeat, ear.value.x, ear.value.y, bird ? wing * ordinary + mix * d.wing : mix * d.arms)
        let tuft = saturate(1.45 * abs(shake) + 0.55 * worry)
        s.detail = SIMD4(ease((nest - 0.26) / 0.65) - mix * d.grin, max(saturate(weight.value.x), saturate(d.view * mix)), max(tuft, saturate(d.ruffle) * mix), signal.value.w)
        let pump = -0.032 * downbeat * solo + 0.078 * attitude.w + 0.071 * love + d.pump * mix
        s.pads = SIMD4(accent.value.x, accent.value.y, accent.value.z, pump)
        s.light = SIMD4(simd_clamp(f.tint, .zero, .one), accent.value.w)

        if bird, let body = d.spine {
            // On their way to the end of a long body and back the shoes go around the belly, not through it. First back, then up.
            let down = min(1, body.down * mix), late = down * down * down
            for shoe in [\DancePose.left, \.right] {
                d[keyPath: shoe].y += body.shoes.x * late
                d[keyPath: shoe].z += body.shoes.y
                d[keyPath: shoe].pitch += body.shoes.z
            }
        }
        let stride = sin(swing - 0.28)
        func foot(_ side: Float) -> simd_float4x4 {
            let up = ease((-stride * side - 0.17) / 0.83) * play * (0.72 + 0.28*breadth)
            let ankle = SIMD3<Float>((bird ? 0.219 : 0.348) * side, 0, bird ? 0.053 : 0)
            let toe = (bird ? 0.071 : 0.048) * up
            let height = hop + toe + (side == 0 ? 0.32 * bounce : 0)
            let forward = (bird ? 0.071 : 0.029) * up
            let out = (bird ? 0.027 : 0.015) * up + arc * 0.026
            let offset = SIMD3(side * out, height, forward + arc * 0.022)
            let shoe = side < 0 ? d.left : (side > 0 ? d.right : d.middle)
            let kick = rotation(yaw: 0.14 * side * up * ordinary + shoe.yaw * mix,
                                pitch: (-0.32 * up - 0.21 * arc) * ordinary + shoe.pitch * mix,
                                roll: 0.105 * side * up * ordinary + shoe.roll * mix)
            var matrix = simd_float4x4(floor * kick)
            let step = offset * ordinary + SIMD3(shoe.x, shoe.y, shoe.z) * mix
            let foot = ankle + step - kick.act(ankle) - SIMD3(0, 0.52, 0)
            matrix.columns.3 = SIMD4(travelOffset + floor.act(foot), 1)
            return matrix
        }
        s.left = foot(-1)
        s.right = foot(1)
        s.middle = foot(0)
        rump.shape(&s, d, dt: dt, snap: snap)
        var lying: SIMD3<Float>?
        if let spine = d.spine, mix > 0 {
            var place = simd_float4x4(floor)
            place.columns.3 = SIMD4(travelOffset - floor.act(SIMD3(0, 0.52, 0)), 1)
            lying = s.bend(spine, by: mix, place: place, bird: bird)
            if flies { weightless.float(&s, dt: dt) }
            if bird {
                // Chirp's feet are at the end of it, not under it. Getting up on them lifts the body, and only somebody who lies there lifts their feet.
                let feet = [ride(s.left, -1, s, from: place), ride(s.right, 1, s, from: place)], sunk = feet.map(\.sunk), up = sunk.max()! * DancePose.ramp(spine.down * mix, 1, 0.85) * DancePose.ramp(travelOffset.y, 0.02, 0)
                s.root.columns.3.y += up
                (s.left, s.right) = (feet[0].foot, feet[1].foot)
                s.left.columns.3.y += max(up, sunk[0])
                s.right.columns.3.y += max(up, sunk[1])
            }
        }
        teller.advance(d, s, lying: lying, dt: dt, snap: snap)
        // On its own the music sets the temperature, in a dance for two you both do.
        let warmth = f.partner.map { $0.isGone ? 0 : $0.energy } ?? (dancing ? choreography.drive * (choreography.rare ? 1 : 0.5) : 0)
        heat += (warmth - heat) * (1 - exp(-dt * (warmth > heat ? 0.7 : 0.35)))
        if snap { heat = 0 }
        if flies { weightless.finish(&s, space, moment: teller.current, sneezes: f.partner?.cue?.reply.step == .sneeze && d.ruffle > 0.3, heat: heat, beats: f.partner?.beats, dt: dt) }
        rump.makeRoom(in: &s)

        // Longer thoughts roll up into three bouncing beads. This second
        // spring lets short replies pass through the ordinary facial dots.
        let thinking = saturate(f.dots) * (1 - love)
        thoughtAge = !snap && thinking > 0.66 ? min(0.18, thoughtAge + dt) : 0
        let round = ease((thoughtAge - 0.09) / 0.08)
        // The floating beads become the waveform directly. Keep each
        // channel's momentum when a reply interrupts a thought.
        let speak = !still && f.isSpeaking ? clear : 0
        let wave = ease((saturate(f.bars) - 0.14) / 0.72) * speak
        let carry = speak * saturate(bubbles.value.x * 2)
        let cluster = max(round, max(wave, carry))
        bubbles.follow(SIMD4(cluster, speak, 0, 0), frequency: 15, damping: 0.91, dt: dt, snap: snap)
        let amount = bubbles.value.x < 0.0001 ? 0 : saturate(bubbles.value.x)
        // Fold the wing and ear roots inside the torso before its contour
        // changes. This also handles a tap in the middle of a reply.
        let tucked = 1 - ease((amount + heart + nest) * 2)
        s.gesture.w *= tucked * (1 - ears)
        s.forms.z *= (1 - ease(amount * 1.8)) * (1 - mix)
        let talk = saturate(bubbles.value.y)
        let syllables = simd_clamp(signal.value, .zero, .one)
        s.voice = SIMD4(talk, syllables.x, syllables.y, syllables.z)
        func bob(_ delay: Float) -> Float {
            let wave = max(0, sin(t * 4.65 - delay))
            return wave * wave
        }
        let offset = SIMD3<Float>(-0.069, -0.037, -0.069)
        let heights = SIMD3<Float>(0.18 * bob(0), 0.152 * bob(1.11), 0.18 * bob(2.22))
        let dots = (offset + heights) * (1 - talk)
        s.orbs = SIMD4(amount, dots.x, dots.y, dots.z)
        s.ground = SIMD4(translation.x * (1 - amount), max(0, lift * ordinary + travelOffset.y),
                          sin(2 * phase - 0.31) * (1 - d.flutter * mix) + d.flap * d.flutter * mix, 0)
        let glance = 0.028 * focus.value.x + 0.014 * sin(1.59 * t) * (1 - listen) + f.lean * 0.47 + 0.010 * sin(phase + 1.1) * play
        let raised = bird ? 0.063 * (f.dots + f.bars) : 0
        let center: Float = (bird ? 0.607 : 0.481) + raised - f.rise * 0.55 - 0.024 * worry
        let lookAround = (bird ? Float(0.024) : 0.049) * sin(t * 4.65 - 0.42) * amount * (1 - talk)
        let faceY = center + 0.088 * min(1, trunk.reach) + ((bird ? 0.635 : 0.498) - center) * amount
        let transformFace = ease((amount - 0.17) / 0.78)
        let grin = ease((heart - 0.25) / 0.72)
        let marks = saturate(f.bars + f.dots) * (1 - transformFace)
        s.face = SIMD4(love * (1 - grin), marks, glance * ordinary + d.gaze * mix + lookAround + 0.044 * show,
                       faceY + 0.038 * heart + 0.032 * show + d.look * mix)
        drawFace(f, time: t, blink: still ? 1 : f.blink * ordinary + (1 - d.blink) * mix, wink: mix * d.wink, level: level, scene: &s)
        limbo(d, &s, mix: mix, bird: bird, dt: dt)
        return s
    }

    /// Feet that belong to a body lying down, and how deep they are in the floor there. `place` is where the body was before it bent.
    private func ride(_ foot: simd_float4x4, _ side: Float, _ s: CompanionScene, from place: simd_float4x4) -> (foot: simd_float4x4, sunk: Float) {
        let ankle = SIMD3<Float>(0.219 * side, 0.091, 0.053), stands = place.inverse * foot, at = stands * SIMD4(ankle, 1), on = SIMD3(at.x, at.y, at.z)
        var home = matrix_identity_float4x4
        home.columns.3 = SIMD4(-on, 1)
        let size = simd_float4x4(diagonal: SIMD4(SIMD3(repeating: s.flex.z), 1))
        let foot = s.bent(on) * size * home * stands
        // It rests on the floor and never goes through it.
        let down = SIMD3(foot.columns.0.y * 0.137, foot.columns.1.y * 0.091, foot.columns.2.y * 0.179)
        return (foot, max(0, simd_length(down) - 0.52 - (foot * SIMD4(ankle, 1)).y))
    }

    /// Juju with several people: it has an eye for everybody, and something special for what they do together.
    private struct Host {
        private var gaze = Spring(), seen = [SIMD2<Float>](), current: SIMD2<Float>?, waits = false
        private var beat = 0.0, turned: Float = 9, weight: Float = 0
        private var clocks = SIMD2<Float>(repeating: -1), due: Party?, party: (kind: Party, from: Double)?, last = -100.0
        private enum Party { case jump, spin }
        /// Beats from one celebration to the next, and how long one takes.
        private static let pause = 12.0, length: Float = 4

        mutating func entertain(_ company: CompanionSpace.Company?, _ d: inout DancePose, _ partner: DancePartner, bird: Bool, dt: Float, snap: Bool) {
            if snap { self = Host() }
            guard company != nil || weight > 0 || party != nil else { return }
            let isNew = partner.beats.rounded(.down) > beat
            beat = partner.beats.rounded(.down)
            weight += ((company != nil && !partner.isGone ? 1 : 0) - weight) * (1 - exp(-dt * 5))
            if company == nil, weight < 0.002, party == nil { self = Host(); return }
            if let company { look(company, d, partner, isNew: isNew, dt: dt) }
            turned += dt
            // How much it faces the front. In the middle of a turn there's nobody to look at.
            let front = d.root.act(SIMD3<Float>(0, 0, 1)).z, up = d.root.act(SIMD3<Float>(0, 1, 0)).y
            let k = weight * (1 - d.bar.spread) * DancePose.ramp(front, 0.55, 0.95) * DancePose.ramp(up, 0.6, 0.95), at = gaze.value - SIMD4(partner.gaze.x, partner.gaze.y, 0, 0)
            d.yaw += k * (0.30 * gaze.value.x + 0.10 * at.x)
            d.roll -= k * 0.05 * gaze.value.x
            d.gaze += k * 0.030 * at.x
            d.look += k * 0.018 * at.y
            // Hello, you.
            let hello = k * DancePose.accent(turned, 0, 0.42)
            d.squash += 0.045 * hello
            d.pitch += 0.09 * hello
            d.grin = max(d.grin, k * DancePose.ramp(turned, 0.06, 0.16) * DancePose.ramp(turned, 0.95, 0.75))
            celebrate(&d, partner, isNew: isNew, bird: bird)
        }

        private mutating func look(_ company: CompanionSpace.Company, _ d: DancePose, _ partner: DancePartner, isNew: Bool, dt: Float) {
            // Somebody else comes first now. Turn to them on the next beat.
            if let first = company.gazes.first {
                if let before = seen.first, simd_distance(first, before) > 0.35, seen.dropFirst().contains(where: { simd_distance($0, first) < 0.25 }) { waits = true }
                if !waits { current = first }
                if waits, isNew { (waits, current, turned) = (false, first, 0) }
            }
            seen = company.gazes
            // One beat in eight belongs to each of the others in turn.
            let count = Int(beat), others = company.gazes.count - 1
            var goal = current ?? partner.gaze
            if !waits, others > 0, count % 8 == 5 || count % 8 == 6 && others > 1 { goal = company.gazes[1 + (count / 8 + count % 8) % others] }
            gaze.follow(SIMD4(goal.x, goal.y, 0, 0), frequency: 15, damping: 0.72, dt: dt)

            for (i, now) in [company.matched, company.touched].enumerated() {
                // The clock starts again with every new one. One that stands at 0 isn't running.
                if now > 0, now < 0.6, clocks[i] <= 0 || now < clocks[i] - 0.02 { due = i == 0 && due != .spin ? .jump : .spin }
                clocks[i] = now
            }
        }

        /// Up with both arms, on the beat: a jump for the same move, a spin between them for touching hands.
        private mutating func celebrate(_ d: inout DancePose, _ partner: DancePartner, isNew: Bool, bird: Bool) {
            if due != nil, partner.beats - last < Self.pause || partner.isGentle { due = nil }
            // Not in the middle of a somersault.
            let stands = d.lift < 0.02 && d.root.act(SIMD3<Float>(0, 1, 0)).y > 0.98 && d.root.act(SIMD3<Float>(0, 0, 1)).z > 0.95 && d.bar.spread == 0
            if let kind = due, party == nil, isNew, stands, !partner.isFrozen { (party, last, due) = ((kind, beat), beat, nil) }
            guard let party else { return }
            let b = Float(partner.beats - party.from)
            guard b < Self.length else { self.party = nil; return }
            var p = Self.pose(b, spins: party.kind == .spin, bird: bird)
            p.gaze = d.gaze * 0.5
            p.blink = max(p.blink, d.blink)
            let amount = DancePose.ramp(b, 0, 0.3) * DancePose.ramp(b, Self.length, Self.length - 0.7) * (1 - d.bar.spread)
            d.blend(from: p, amount: amount)
            if amount > 0.4 { d.doing = p.doing }
        }

        private static func pose(_ b: Float, spins: Bool, bird: Bool) -> DancePose {
            let ramp = DancePose.ramp, accent = DancePose.accent
            var p = DancePose()
            // Down, up, down on the second beat, and one more little hop onto the third.
            let u = min(1, max(0, (b - 0.42) / 1.58)), fly = 4 * u * (1 - u), v = min(1, max(0, (b - 2.22) / 0.78)), hop = 4 * v * (1 - v)
            let load = accent(b, 0.02, 0.62), land = accent(b, 1.93, 2.45) + 0.6 * accent(b, 2.95, 3.4), up = ramp(b, 0.40, 0.85) * ramp(b, 3.75, 3.2)
            p.lift = (spins ? 0.27 : 0.30) * fly + 0.10 * hop
            p.squash = 0.16 * load + 0.13 * land - 0.07 * fly - 0.03 * hop
            p.pitch = 0.14 * load - 0.16 * fly + 0.12 * land - 0.06 * up
            if spins { p.turn = 2 * .pi * 2 * ramp(b, 0.36, 2.04) }
            p.roll = spins ? 0.10 * accent(b, 1.9, 2.7) : 0.12 * sin(b * 2 * .pi) * up
            p.look = 0.02 * up
            p.grin = ramp(b, 0.5, 0.7) * ramp(b, 3.8, 3.5)
            p.pump = 0.30 * max(fly, hop) - 0.1 * load
            // Waving them about is half the fun.
            p.arms = up * (0.90 + 0.10 * sin(b * 4 * .pi))
            p.wing = max(0.3 * load, up * (0.88 + 0.12 * sin(b * 4 * .pi)))
            (p.flutter, p.flap) = (up, 1.35 + 0.35 * sin(b * 4 * .pi))
            func shoe(_ side: Float) -> Shoe {
                let open = max(fly, 0.7 * hop)
                return Shoe(x: side * 0.07 * open, y: 0.03 * open, z: 0.03 * open, yaw: side * 0.25 * open, pitch: -0.28 * open, roll: side * 0.45 * open)
            }
            (p.left, p.right) = (shoe(-1), shoe(1))
            if b > 0.42, b < 2.6 { p.doing = DancePose.Doing(kind: .cheer, progress: (b - 0.42) / 2.18, strength: 1, spot: .chest) }
            return p
        }
    }

    /// Where hardly anything weighs anything: higher jumps, soft landings, a coat that drifts, and a helmet.
    private struct Weightless {
        private var bird = false, isGentle = false, clock: Float = 0
        /// How much of the weight is gone.
        private var light: Float = 0
        private var hung: Float = 0, raised: Float = 0, held: Float = 0, carries: Float = 0, trunk = Trunk()
        private var last: SIMD3<Float>?, loose = Spring(), slack = Spring(), seat = SIMD3<Float>.zero, quiet: Float = 1
        private var wears = false, age: Float = 9, collar = Spring(), glass = Spring()
        private var lamp: CompanionSpace.Lamp?
        private var fog: Float = 0, sneeze: Float = 0, breath: Float = 0
        private var puffs = InlineArray<3, SIMD4<Float>>(repeating: SIMD4(0, 0, 9, 0)), next = 0, heard: Int?

        /// The bubble takes a last breath before it bursts, and this long to be gone.
        private static let swell: Float = 0.11, pop: Float = 0.30

        /// The glass in the space of the models: three radii and how square it is. Then its middle, the collar and how thick that is.
        private var bowl: SIMD4<Float> { bird ? SIMD4(0.635, 0.665, 0.665, 2.15) : SIMD4(0.672, 0.690, 0.620, 2.50) }
        private var neck: SIMD3<Float> { bird ? SIMD3(0.610, 0.262, 0.056) : SIMD3(0.590, 0.222, 0.056) }

        /// False in a room, where none of this may touch anything.
        mutating func enter(_ space: CompanionSpace, bird: Bool, isGentle: Bool, ducks: Bool, dt: Float, snap: Bool) -> Bool {
            if snap {
                self = Weightless()
                wears = space.hasHelmet
                if wears { (collar.value, glass.value) = (.one, .one) }
            }
            let isLeaving = age < 1.2
            guard !space.isRoom || isLeaving || light > 0 else { return false }
            (self.bird, self.isGentle) = (bird, isGentle)
            light = isGentle ? 0 : min(1, max(0, space.amount))
            clock = (clock + dt).truncatingRemainder(dividingBy: 1024)
            age += dt
            if wears != space.hasHelmet { (wears, age) = (space.hasHelmet, 0) }
            // First the collar pops out of the coat, then the glass grows from it like a bubble.
            // Nobody gets under a bar with a bubble on. It goes back into the collar until the limbo is over.
            let gone = Self.swell + Self.pop, holds = !ducks && (wears || age < gone - 0.12), blows = wears && !ducks
            collar.follow(SIMD4(holds ? 1 : 0, 0, 0, 0), frequency: 24, damping: isGentle ? 1 : 0.46, dt: dt, snap: snap)
            glass.follow(SIMD4(blows ? (age > 0.09 ? 1 : 0) : age < gone && !wears ? 1.09 : 0, 0, 0, 0), frequency: blows ? 15 : 30, damping: isGentle ? 1 : blows ? 0.56 : 1,
                         dt: dt, snap: snap || !wears && age >= gone)
            return true
        }

        /// Higher and softer, and still down on the beat.
        mutating func lighten(_ d: inout DancePose, dt: Float) {
            let up = max(0, d.lift)
            // The higher it goes the more it gains, and the last bit down is the slowest.
            if up > 0 {
                let over = min(1, 1 - d.root.act(SIMD3(0, 1, 0)).y) * DancePose.ramp(up, 0.26, 0.16)
                let more = up * (0.52 + 1.45 * up * up / (up * up + 0.0081)) - up
                d.lift += light * (more > 0 ? 0.17 * tanh(more / 0.17) : more) * (1 - over)
            }
            // The feet touch down first. The rest of it takes its time.
            hung += (d.lift - hung) * (1 - exp(-dt * (d.lift > hung ? 16 : 6)))
            let sinks = min(1, max(0, (hung - d.lift) / 0.06))
            d.bob += 0.042 * light * sinks
            if d.squash > 0 { d.squash *= 1 - 0.45 * light * sinks }
            // A trunk that's no longer needed floats back.
            let falls = trunk.reach > 0.001 ? min(1, max(0, 1 - d.trunk.reach / trunk.reach)) * light : 0
            trunk.reach += (d.trunk.reach - trunk.reach) * (1 - exp(-dt * (falls > 0.02 ? 5.5 : 240)))
            trunk.axis += (d.trunk.axis + 0.5 * falls * SIMD2(sin(2.3 * clock), cos(1.9 * clock)) - trunk.axis) * (1 - exp(-dt * (240 + (3 - 240) * min(1, falls * 4))))
            trunk.whirl = d.trunk.whirl
            if light > 0, trunk.reach > 0.004 { d.trunk = d.trunk.blended(with: trunk, light) }
        }

        /// How far everything has to come up for the helmet to stay above the floor.
        /// Soft on both ends, also when the bubble bursts under a dancer who stands on it.
        mutating func rise(_ spin: simd_quatf, at place: SIMD3<Float>, squash: Float, dt: Float) -> Float {
            carries += ((wears ? min(1, max(0, glass.value.x)) : 0) - carries) * (1 - exp(-dt * 11))
            if carries < 0.002 { (carries, raised) = (0, 0); return 0 }
            let size = SIMD3(1 + 0.34 * squash, 1 - 0.86 * squash, 1 + 0.34 * squash), r = SIMD3(bowl.x, bowl.y, bowl.z) * size
            let middle = neck.x * size.y - 0.52, cut = neck.y * size.y - 0.52, down = spin.inverse.act(SIMD3(0, -1, 0))
            // The furthest point of a soft square lies on the glass, or on the collar if the glass ends before it.
            let q = bowl.w / (bowl.w - 1), a = abs(r.y * down.y), b = simd_length(SIMD2(r.x * down.x, r.z * down.z)), far = pow(pow(a, q) + pow(b, q), 1 / q)
            let height = middle + (down.y < 0 ? -1 : 1) * r.y * pow(a / far, q - 1)
            let open = pow(1 - pow((middle - cut) / r.y, bowl.w), 1 / bowl.w)
            let ring = -(open * b + cut * down.y) - neck.z, bubble = -(far + middle * down.y)
            let low = place.y + ring + (bubble - ring) * DancePose.ramp(height - cut, -0.04, 0.04)
            raised += (max(0, -0.516 - low) * carries - raised) * (1 - exp(-dt * 30))
            return raised
        }

        /// A long body wears the helmet on its head, and hangs from it where there isn't enough room for both.
        mutating func float(_ s: inout CompanionScene, dt: Float) {
            guard carries > 0 else { return }
            let middle = s.bent(SIMD3(0, neck.x, 0), riding: SIMD3(0, 0.55, 0)).columns.3
            held += (max(0, -0.516 - (middle.y - bowl.y * s.flex.z)) * carries - held) * (1 - exp(-dt * 30))
            s.root.columns.3.y += held
        }

        /// Stereo's legs are as wide as all of it, and wider in a big step. The collar is soft and lets them.
        private func stretch(for s: CompanionScene) -> SIMD4<Float> {
            let home = s.transform.inverse, wide = 1 + 0.34 * s.body.x, rest: Float = 0.587
            /// How far the coat reaches at the height of the collar, seen from the middle of the body.
            func reach(_ foot: simd_float4x4, _ side: Float) -> Float {
                // On legs the coat doesn't go where the feet go.
                let at = SIMD4(side * rest, neck.y, 0, 1), q = home * (foot * at + (s.middle * at - foot * at) * s.sneakers.x)
                return rest + 0.74 * (min(0.86, max(0.40, side * q.x / wide)) - rest)
            }
            let left = reach(s.left, -1), right = reach(s.right, 1), open: Float = 0.612, need = (left + right) / 2 + 0.030
            // Never tighter than it's made, and without a corner where it starts to give.
            let more = need - open, half = open + 0.5 * (more + (more * more + 0.0004).squareRoot())
            return SIMD4(1 - half / open, 0.20, (right - left) / 2, 0)
        }

        mutating func finish(_ s: inout CompanionScene, _ space: CompanionSpace, moment: DanceMoment?, sneezes: Bool, heat: Float, beats: Double?, dt: Float) {
            // The floor pushes body and helmet alike, so that says nothing about how loose it sits.
            let c = s.transform.columns.3, at = SIMD3(c.x, c.y - raised, c.z)
            let speed = dt > 0 ? (at - (last ?? at)) / dt : .zero
            if last == nil { slack.value = SIMD4(at, 0) }
            last = at
            quiet += ((simd_length(speed) + 6 * abs(s.body.y) < 0.6 ? 1 : 0) - quiet) * (1 - exp(-dt * 2.4))
            // Everything loose trails behind and swings on. In between it drifts.
            loose.follow(SIMD4(simd_clamp(speed * -0.40, SIMD3(repeating: -0.9), SIMD3(repeating: 0.9)), 0), frequency: 6.5, damping: 0.52, dt: dt)
            let idle = quiet * light, wind = SIMD3(sin(0.83 * clock) + 0.5 * sin(1.31 * clock + 2), 0.8 * sin(0.61 * clock + 1), 0.6 * sin(0.72 * clock + 4))
            s.body.y = min(0.24, max(-0.24, s.body.y + light * 0.10 * loose.value.x + 0.050 * idle * wind.x))
            s.body.z = min(0.24, max(-0.24, s.body.z + light * 0.08 * loose.value.z + 0.055 * idle * wind.y))
            // A helmet a size too large is always a little late.
            slack.follow(SIMD4(at, 0), frequency: 27, damping: 0.42, dt: dt)
            func give(_ x: Float, _ most: Float) -> Float { most * tanh(x / most) }
            let lag = slack.value - SIMD4(at, 0), sits = SIMD3(give(lag.x, 0.022), give(lag.y, 0.034), give(lag.z, 0.022))
            seat += (sits - seat) * (1 - exp(-dt * 48))

            for i in 0..<3 { puffs[i].z = min(9, puffs[i].z + dt) }
            if let moment, moment.id != heard {
                heard = moment.id
                if [.takeOff, .land].contains(moment.kind), !isGentle {
                    puffs[next] = SIMD4(moment.place.x, moment.place.z, 0, moment.kind == .takeOff ? 1 : 0.35 + 0.4 * moment.strength)
                    next = (next + 1) % 3
                }
            }
            // It fogs up when they go all out, and all at once with a sneeze.
            fog += (DancePose.ramp(heat, 0.58, 0.92) - fog) * (1 - exp(-dt * 0.9))
            sneeze = sneezes ? 1 : max(0, sneeze - dt / 2.4)
            breath += dt * (0.32 + 0.42 * heat)
            let puff = max(0, sin(2 * .pi * breath))

            // Wings fold in a little under the glass. Stereo's arms are outside.
            if bird { s.gesture.w *= 1 - 0.36 * min(1, max(0, glass.value.x)) }

            // The light of a beat is over in no time. A coat that jumped along would only flicker.
            var space = space
            if let seen = space.lamp {
                if lamp == nil { lamp = seen } else { lamp?.follow(seen, by: 1 - exp(-dt * 3.2)) }
            } else { lamp = nil }
            space.lamp = lamp
            var out = SpaceLight(space, night: s.light.w)
            let pulse = beats.map { Float(exp(-5 * ($0 - $0.rounded(.down)))) } ?? 0, blown = max(0, glass.value.x)
            (out.toKey.w, out.toRim.w) = (clock, pulse)
            // The headphones breathe with the song, the brighter the harder the two of them dance.
            let shine = light * (0.05 + (0.24 + 0.50 * heat) * pulse)
            let accent = space.accent / max(0.001, space.accent.max())
            out.pads = SIMD4(accent * shine, shine)
            (out.frame.z, out.frame.w) = (light, bird ? 0 : 0.165 * collar.value.x)
            out.drift = SIMD4(light * SIMD3(loose.value.x, loose.value.y, loose.value.z) + 0.30 * idle * wind, 0)
            out.glass = SIMD4(blown, wears ? 0 : min(1, max(0, (age - Self.swell) / Self.pop)), fog, puff * puff * fog)
            (out.bowl, out.neck) = (bowl, SIMD4(neck, max(0, collar.value.x)))
            out.pinch = bird ? SIMD4(0.115, 0.115, 0, 0) : stretch(for: s)
            out.seat = SIMD4(seat, wears ? 9 : age - Self.swell)
            out.tilt = SIMD4(0.32 * s.body.y, 0.26 * s.body.z, sneeze, 0.105)
            for i in 0..<3 { out.puffs[i] = puffs[i]; out.puffs[i].w *= light }
            s.space = out
        }
    }

    /// One emblem per chosen musical family. A new request may land during
    /// speech or mid-turn. Hold it until the dancer has both feet back.
    private struct ThemeReveal {
        private var selected = CompanionGenre.unmarked
        private var pending = false
        private var exit: Float = 0, atExit = SIMD2<Float>.zero
        private(set) var label = CompanionGenre.unmarked
        private(set) var age: Float = 0, amount: Float = 0, wrap: Float = 0
        var busy: Bool { label != .unmarked }
        /// It climbs past its resting place, settles and keeps floating.
        var place: SIMD2<Float> {
            SIMD2(0.475, 0.22) + SIMD2(-0.019, 0.22) * amount + SIMD2(0, 0.046 * sin(amount * .pi) + 0.011 * sin(6.2 * age - 1))
        }

        mutating func advance(_ f: CompanionFrame, playing: Bool, free: Bool,
                              dt: Float, snap: Bool, still: Bool) {
            let choice: CompanionGenre = f.themeSelected ? f.genre : .unmarked
            if snap {
                // Mounting an already playing or paused stage isn't a new pick.
                self = ThemeReveal()
                selected = choice
                pending = !still && !playing && !f.isPaused && choice != .unmarked
                return
            }
            if selected != choice {
                selected = choice
                pending = choice != .unmarked
            }
            if busy {
                if !playing || label != choice || exit > 0 {
                    // Interrupted emblems retire from their actual angle and
                    // height. A newer choice can only replace a hidden one.
                    if exit == 0 { atExit = SIMD2(amount, wrap) }
                    exit = min(1, exit + dt / 0.22)
                    age += dt
                    let left = atExit * DancePose.ramp(exit, 1, 0)
                    (amount, wrap) = (left.x, left.y)
                    if exit >= 1 { label = .unmarked }
                    return
                }
                // The emblem lands, its aura closes around Mai and lets go first.
                age += dt
                amount = DancePose.ramp(age, 0.06, 0.44) * DancePose.ramp(age, 2.6, 2.2)
                wrap = DancePose.ramp(age, 0.26, 0.86) * DancePose.ramp(age, 2.48, 1.78)
                if age >= 2.6 { label = .unmarked }
            } else if pending && playing && free {
                pending = false
                label = choice
                age = 0
                exit = 0
            }
        }
    }

    /// The groove changes even for an inferred artist style.
    private mutating func music(_ f: CompanionFrame, play: Float, dt: Float, snap: Bool) -> SIMD4<Float> {
        let motion: SIMD4<Float>
        switch f.genre {
        case .jazz: motion = SIMD4(0.35, -0.08, 0.23, -0.28)
        case .hipHop: motion = SIMD4(0.10, 0.40, 0.17, 0.06)
        case .rap: motion = SIMD4(0, 0.26, -0.24, 0.85)
        case .classical: motion = SIMD4(0.22, -0.55, -0.25, -0.56)
        case .electronic, .percussion: motion = SIMD4(-0.15, 0.23, 0.07, 0.68)
        case .ambient, .folk: motion = SIMD4(0.07, -0.54, -0.18, -0.40)
        case .rock, .pop: motion = SIMD4(0.08, 0.21, 0.16, 0.32)
        case .soul: motion = SIMD4(0.26, -0.22, 0.21, 0.08)
        case .unmarked: motion = .zero
        }
        style.follow(motion * play, frequency: 14, dt: dt, snap: snap)
        return style.value
    }

    /// What only the limbo has. The bar stands in the room, so nothing that moves Juju moves it.
    private mutating func limbo(_ d: DancePose, _ s: inout CompanionScene, mix: Float, bird: Bool, dt: Float) {
        let bar = d.bar.leaving(mix), isBurning = bar.light > 0.002
        // Once the flame on its head is out, it smokes for a while, whatever Juju does by then.
        if candle > 0.5, d.candle * mix <= 0.5 { smoke = 0 }
        (candle, smoke) = (d.candle * mix, dt > 0 ? min(1, smoke + dt / 1.1) : 1)
        s.bend = SIMD4(max(0, d.arch * mix), max(0, d.flat * mix), sin(d.crane * mix), smoke < 1 ? smoke : 0)
        s.flex.w = saturate(d.tucks * mix)
        if !isBurning { barWas = nil }
        guard isBurning || s.bend != .zero || candle > 0 else { return }
        s.ember.w = Float((lastTime ?? 0).truncatingRemainder(dividingBy: 1024))
        // Looking down on it turns everything around the line where Juju stands.
        let tip = simd_quatf(angle: d.crane * mix, axis: SIMD3(1, 0, 0)), floor = SIMD3<Float>(0, -0.52, 0)
        func seen(_ p: SIMD3<Float>) -> SIMD3<Float> { floor + tip.act(p - floor) }
        if d.crane != 0 {
            for part in [\CompanionScene.transform, \.left, \.middle, \.right, \.root] as [WritableKeyPath<CompanionScene, simd_float4x4>] {
                let m = s[keyPath: part], at = seen(SIMD3(m.columns.3.x, m.columns.3.y, m.columns.3.z))
                s[keyPath: part] = simd_float4x4(tip) * m
                s[keyPath: part].columns.3 = SIMD4(at, 1)
            }
        }
        // The outside of a bend stretches. Eyes shouldn't.
        for i in 0..<5 { s.strokes[i].w /= 1 + 0.38 * s.bend.x * (1 - s.bend.y) }
        let crown = (bird ? SIMD3<Float>(0.125, 1.115, -0.07) : SIMD3(-0.235, 1.04, 0.045)) * SIMD3(1, 1 - s.body.x, 1)
        // On its way down into a worm the head is somewhere else.
        let top = s.flex.x > 0 ? s.bent(crown).columns.3 : s.transform * SIMD4(crown - SIMD3(0, 0.52, 0), 1)
        s.wick = SIMD4(top.x, top.y, top.z, candle)
        guard isBurning else { return }
        let (from, to) = bar.ends, middle = (from + to) / 2
        s.barFrom = SIMD4(seen(from), bar.light)
        s.barTo = SIMD4(seen(to), bar.spread)
        s.fire = SIMD4(bar.blaze, bar.heat, bar.flare, bar.spot)
        if dt > 0, let barWas { s.ember = SIMD4((middle - barWas) / dt, s.ember.w) }
        barWas = middle
    }

    private func rotation(yaw: Float, pitch: Float, roll: Float) -> simd_quatf {
        simd_quatf(angle: roll, axis: SIMD3(0, 0, 1))
            * simd_quatf(angle: pitch, axis: SIMD3(1, 0, 0))
            * simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0))
    }

    private func ease(_ value: Float) -> Float {
        let v = saturate(value)
        return v * v * (3 - 2 * v)
    }

    private func pulse(_ value: Float) -> Float {
        let s = sin(Float.pi * saturate(value))
        return s * s
    }

    private func saturate(_ x: Float) -> Float { min(1, max(0, x)) }

    /// The same five marks move apart and merge on the actual curved surface.
    private func drawFace(_ f: CompanionFrame, time: Float, blink: Float, wink: Float, level: Float, scene s: inout CompanionScene) {
        let reveal = ease((s.orbs.x - 0.17) / 0.78)
        let weights = simd_max(SIMD3(f.eyes + reveal * (f.dots + f.bars),
                                     f.dots * (1 - reveal), f.bars * (1 - reveal)), .zero)
        let w = weights / max(0.001, weights.sum())
        let smile = ease((s.forms.x - 0.25) / 0.72)
        let closed = max(smile, abs(s.detail.x))
        let press = s.detail.w * (1 - s.forms.z)
        let open = max(0.14, f.openness * ease(blink) * (1 - 0.51 * press))
        for i in 0..<5 {
            let k = Float(i - 2), side: Float = k == 0 ? 0 : (k > 0 ? 1 : -1)
            let dotHop = max(0, sin(5.2 * time - (side + 1) * 0.9))
            let wave = 0.55 + 0.45 * sin(time * 9 + k * 1.9)
            let amplitude = 0.054 + 0.235 * level * wave
            let voice = 0.065 + amplitude * (1 - 0.31 * abs(k))
            let eyeX: Float = s.move.x > 0 ? 0.179 + 0.018 * s.orbs.x : 0.179 + 0.062 * s.trunk.z
            let width = 0.089 + 0.032 * closed + 0.011 * s.forms.w
            let height = 0.165 * open * (1 - 0.13 * s.trunk.z) * (side > 0 ? 1 - 0.86 * wink : 1)
            let eyes = SIMD4<Float>(side * eyeX, 0, k == 0 ? 0 : width, k == 0 ? 0 : height + (0.027 - height) * closed)
            let dot = SIMD4<Float>(side * 0.128, 0.053 * dotHop, 0.072, 0.072)
            let bar = SIMD4<Float>(k * 0.092, 0, 0.061, voice)
            var mark = eyes * w.x + dot * w.y + bar * w.z
            // Merge pairs before the cleft of each heart opens.
            let merge = saturate(s.face.x * 1.65)
            if k == 0 {
                mark *= 1 - merge
            } else {
                mark.x += (eyes.x - mark.x) * merge
            }
            s.strokes[i] = mark
        }
    }
}


// MARK: - Playback choreography

/// All offsets are in model units. Rotate the whole skeleton for a turn or
/// a flip. The smaller rotations belong to the torso above the planted feet.
struct Shoe {
    var x: Float = 0, y: Float = 0, z: Float = 0
    var yaw: Float = 0, pitch: Float = 0, roll: Float = 0
}

/// Where the tip points, seen from the front, and how far. Beyond 1 it stretches.
struct Trunk {
    var axis = SIMD2<Float>(0, -1), reach: Float = 0, whirl: Float = 0

    /// Halfway between up and down it points at you, so that it never jumps.
    func blended(with other: Trunk, _ k: Float) -> Trunk {
        let reach = reach + (other.reach - reach) * k
        guard reach > 0.001 else { return Trunk() }
        let axis = (axis * self.reach * (1 - k) + other.axis * other.reach * k) / reach
        return Trunk(axis: axis, reach: reach, whirl: whirl + (other.whirl - whirl) * k)
    }
}

struct DancePose {
    var x: Float = 0, z: Float = 0, lift: Float = 0, squash: Float = 0
    var turn: Float = 0, yaw: Float = 0, pitch: Float = 0, roll: Float = 0
    var lean: Float = 0, bob: Float = 0, gaze: Float = 0, blink: Float = 0, wing: Float = 0
    var left = Shoe(), right = Shoe(), middle = Shoe()
    var flip: Float = 0, grin: Float = 0, wink: Float = 0
    var deck = SIMD4<Float>.zero
    /// Where heels and toes do the talking, Stereo puts on a pair of sneakers, and both of them get legs.
    var sneakers: Float = 0
    var mix: Float = 0
    /// A glance up, the pads, wings that beat faster than the music, an open beak and ruffled fur.
    var look: Float = 0, pump: Float = 0, flap: Float = 0, flutter: Float = 0, beak: Float = 0, ruffle: Float = 0
    var trunk = Trunk()
    /// Two short arms that only Stereo has, and only when there's something to celebrate.
    var arms: Float = 0
    /// For the twerk: how round it is behind, the head's own yaw, pitch and roll, and Chirp's tail.
    var rump: Float = 0, neck = SIMD3<Float>.zero, fan: Float = 0, wag: Float = 0
    /// Only for somebody who lies down.
    var spine: Spine?
    /// 1 when the camera has to step back to get all of it into the picture. While music plays it's there already.
    var view: Float = 0
    /// The limbo: straight ahead wherever it faces, hips in front of the feet, over backwards, and flat.
    var stride: Float = 0, hips: Float = 0, arch: Float = 0, flat: Float = 0
    /// How far the camera looks down on it, and a flame on the head.
    var crane: Float = 0, candle: Float = 0
    /// Hands that grow with the arms, instead of coming out of the coat as they are.
    var tucks: Float = 0
    var bar = LimboBar()
    var doing: Doing?
    /// The turn and flip of an interrupted pose.
    var facing: simd_quatf?
    var root: simd_quatf {
        facing ?? simd_quatf(angle: turn, axis: SIMD3(0,1,0)) * simd_quatf(angle: flip, axis: SIMD3(0,0,1))
    }

    static func ramp(_ t: Float, _ a: Float, _ b: Float) -> Float {
        let u = min(1, max(0, (t-a)/(b-a)))
        return u*u*(3-2*u)
    }
    static func accent(_ t: Float, _ a: Float, _ b: Float) -> Float {
        let u = min(1, max(0, (t-a)/(b-a)))
        let y = 4*u*(1-u)
        return y*y
    }
    static func arc(_ t: Float, _ a: Float, _ b: Float) -> Float {
        let u = min(1, max(0, (t-a)/(b-a)))
        let height = 4*u*(1-u)
        let h = 1-height
        return height*(1-h*h*h)
    }
}

/// One continuous step. Accents are exceptions, always separated by a stretch
/// back in the groove. Track hashes vary the spacing within a session.
struct CompanionChoreography {
    private(set) var figure: CompanionStep?
    private(set) var progress: Float = 0
    private(set) var direction: Float = 1
    private(set) var style = CompanionGenre.unmarked
    private(set) var phase: Float = 0
    private(set) var drive: Float = 0
    private(set) var rare = false
    private var beat: Double?
    private var track: Int?
    private var random = DanceRandom(seed: 0)
    private var rest: Float = 0, cooldown: Float = 0, surprise: Float = 0
    private var breathingRoom: Float = 6, patience: Float = 0
    private var loved = false
    private var repertoire = Repertoire()
    private var swell = Swell()
    private var tempo: Float = 0.74

    /// A fast rise after a quieter passage, with enough energy above
    /// the bass to distinguish it from an isolated kick drum.
    private struct Swell {
        var soft: Float = 0, window: Float = 0, strong: Float = 0
        var accent: Float = 0, level: Float = 0
        var grace: Float = 0

        mutating func listen(_ bands: SIMD3<Float>?, dt: Float) -> Bool {
            // The player publishes 25 ms bins. A late bin should neither
            // erase the build-up nor count as evidence for a drop.
            guard let bands else {
                if grace > 0 {
                    grace -= dt
                    if grace <= 0 { self = Swell() }
                }
                return false
            }
            grace = 0.12
            let power = 0.52 * bands.x + 0.31 * bands.y + 0.17 * bands.z
            level += (power - level) * (1 - exp(-dt * 3.2))
            accent = max(accent * exp(-dt * 7), min(1, max(0, (power-level) * 2.2)))
            soft = power < 0.34 ? min(1, soft + dt) : 0
            window = soft >= 0.74 ? 0.85 : max(0, window - dt)
            let hit = window > 0 && power > 0.60 && bands.x > 0.63
            strong = hit ? strong + dt : 0
            if strong < 0.115 { return false }
            window = 0
            return true
        }
    }

    // Only draw a new interval when something happens, never once per frame.
    private mutating func wait(_ low: Float, _ high: Float) -> Float {
        low + (high-low) * Float(random.next() >> 40) / 16777216
    }

    private mutating func settle() {
        figure = nil
        progress = 0
        rare = false
        rest = wait(15, 27)
        breathingRoom = 7
    }

    mutating func advance(_ f: CompanionFrame, bird: Bool, active: Bool, free: Bool, dt: Float, snap: Bool) {
        let changed = track != f.track
        if snap { self = CompanionChoreography() }
        if snap || changed {
            track = f.track
            random = DanceRandom(seed: UInt64(truncatingIfNeeded: f.track ?? 947) ^ 0xA731)
            if snap { repertoire = Repertoire(seed: random.seed) }
            rest = max(rest, wait(12, 21))
            if snap { surprise = wait(68, 107) }
            breathingRoom = max(6, breathingRoom)
            patience = 0
            swell = Swell()
            loved = false
        }
        let delta = f.beat - (beat ?? f.beat)
        beat = f.beat
        let tick = Float(delta < 0 ? delta + 2 * .pi : delta)
        let calm = f.genre == .ambient || f.genre == .classical
        let speed: Float = calm ? 0.61 : 0.735
        tempo += (speed-tempo) * (1-exp(-dt*1.6))
        let previous = phase
        phase = (phase + tick * tempo).truncatingRemainder(dividingBy: 2 * .pi)
        let downbeat = previous < .pi && phase >= .pi || phase < previous

        if !active {
            // Love gets an answer only once the heart has unfolded. A pause
            // or a voice request cancels it, and never resets the cooldown.
            if !f.isPlaying || f.isUneasy { loved = false }
            else if f.hearts > 0.5 && cooldown <= 0 { loved = true }
            if figure != nil { settle() }
            rest = max(rest, 6)
            breathingRoom = max(breathingRoom, 6)
            patience = 0
            swell = Swell()
            drive *= exp(-dt*4)
            return
        }

        let rise = swell.listen(f.bands, dt: dt)
        let metered = swell.grace > 0
        let intensity = min(1, max(0, f.energy))
        let lift = metered ? min(1, swell.level + 0.38*swell.accent) : intensity
        drive += (lift-drive)*(1-exp(-dt*4.5))
        cooldown = max(0, cooldown-dt)
        if let figure {
            // Keep the tempo of a move throughout a style handover.
            let cycles = tick / (2 * .pi)
            progress += cycles * (style == .ambient || style == .classical ? 0.61 : 0.735) / figure.cycles
            if progress >= 1 { settle() }
            return
        }

        // Let quiet passages breathe. Don't spend the wait for a phrase
        // or a surprise in silence, on a pause, or during another move.
        breathingRoom = max(0, breathingRoom-dt)
        let audible = !metered || swell.level >= 0.23
        if audible { rest = max(0, rest-dt) }
        if !metered && !calm { surprise = max(0, surprise-dt) }
        if rise && breathingRoom <= 0 && cooldown <= 0 { patience = 1.6 }
        else { patience = max(0, patience-dt) }

        guard free, downbeat, !snap else { return }
        let timed = surprise <= 0 && !metered && !calm
        let special = cooldown <= 0 && (loved || (breathingRoom <= 0 && (patience > 0 || timed)))
        guard special || (rest <= 0 && audible) else { return }
        style = f.genre
        direction = wait(0, 1) < 0.5 ? -1 : 1
        rare = special
        if special {
            let isSignature = loved || wait(0, 1) < 0.4
            let best = CompanionStep.signature(bird: bird)
            if isSignature { repertoire.note(best) }
            figure = isSignature ? best : repertoire.pick(from: style.highlights, bird: bird)
            cooldown = wait(55, 81)
            surprise = wait(81, 142)
            loved = false
            patience = 0
        } else {
            // A few familiar phrases belong to each style and take turns.
            figure = repertoire.pick(from: style.accents, bird: bird)
        }
    }
}

private struct Dance {
    private var performing = false
    private var style = CompanionGenre.unmarked
    private var last = DancePose()
    private var release: Float = 0, coast: Float = 0
    private var time: Float = 0, rate: Float = 0, direction: Float = 1
    private var step = CompanionStep.jump

    mutating func sample(_ score: CompanionChoreography, bird: Bool,
                         active: Bool, snap: Bool, dt: Float) -> DancePose {
        if snap {
            self = Dance()
            return last
        }
        if !active || release > 0 {
            // Recover from the pose that was actually displayed, including
            // an upside-down dancer. The shortest arc avoids unwinding a spin.
            if performing {
                performing = false
                release = 1
                coast = 0.058
            }
            if coast > 0 {
                // Brake along the authored path for a few frames. Integrate
                // the linear speed ramp even across a skipped display tick.
                let left = max(0, coast - dt)
                time = min(1, time + rate * (coast - left) * (coast + left) / 0.116)
                coast = left
                last = pose(time, bird: bird)
                return last
            }
            if release > 0 {
                let duration: Float = 0.21 + 0.13 * (1-abs(last.root.real))
                release = max(0, release - dt/duration)
                var out = last
                out.mix *= DancePose.ramp(release, 0, 1)
                return out
            }
            return DancePose()
        }
        guard let next = score.figure else {
            performing = false
            return DancePose()
        }
        if !performing {
            step = next
            style = score.style
            direction = score.direction
            performing = true
            time = 0
        }
        let t = score.progress
        if dt > 0 { rate = min(0.66, max(0, (t-time)/dt)) }
        time = t
        last = pose(t, bird: bird)
        return last
    }

    private func pose(_ t: Float, bird: Bool) -> DancePose {
        var pose = step.pose(t, bird: bird, mirror: direction, style: style)
        pose.mix = DancePose.ramp(t, 0, 0.08) * DancePose.ramp(t, 1, 0.92)
        return pose
    }
}

extension DancePose {
    // Drop the needle, rock the record back by hand, cut the crossfader,
    // release the platter and follow the sound back up with the eyes.
    static func scratch(_ t: Float, bird: Bool, style: CompanionGenre) -> DancePose {
        var p = DancePose()
        let reveal = ramp(t, 0.008, 0.156) * ramp(t, 0.994, 0.855)
        let grip = ramp(t, 0.153, 0.222) - ramp(t, 0.738, 0.808)
        let fast: Float = switch style {
        case .electronic, .rap, .rock, .percussion: 1
        case .ambient, .jazz, .soul, .classical, .folk: -1
        default: 0
        }
        let beats = 2 * Float.pi * (t - 0.211)
        let first = sin(4 * beats - 0.36)
        let cut = ramp(t, 0.438, 0.508)
        let second = sin((7 + 1.5 * fast) * (beats - 1.53) + 0.03)
        let drag = ((1-cut) * first + cut * second * 0.87) * grip
        let flick = ramp(t, 0.27, 0.314) - ramp(t, 0.408, 0.453)
        let mute = ramp(t, 0.56, 0.598) - ramp(t, 0.643, 0.682)
        let finish = ramp(t, 0.725, 0.81) - ramp(t, 0.86, 0.96)
        let fader = 0.63 * reveal - 1.46 * flick - 1.26 * mute - 0.75 * finish
        // The label sticks to the paw only while the record is held.
        let free = 13.4 * min(t, 0.154) + 20.8 * max(t - 0.856, 0)
        p.deck = SIMD4(reveal, free + 0.96 * drag, drag, fader)
        let look = ramp(t, 0.09, 0.22) - ramp(t, 0.67, 0.76)
        let check = accent(t, 0.31, 0.46) + 0.87 * accent(t, 0.546, 0.67)
        let nod = accent(t, 0.12, 0.237) + accent(t, 0.345, 0.46)
            + accent(t, 0.49, 0.575) + accent(t, 0.669, 0.788)
        p.gaze = -0.041 * look + 0.076 * check
        p.yaw = -0.186 * look + 0.415 * check + 0.39 * finish
        p.pitch = 0.095 * look + 0.09 * nod - 0.164 * finish
        p.lean = 0.069 * (check - look) + 0.017 * drag
        p.roll = -0.083 * drag - 0.18 * finish
        p.bob = (bird ? 0.065 : 0.082) * reveal - 0.022 * nod + 0.030 * finish
        p.squash = 0.021 * nod
        p.blink = accent(t, 0.098, 0.15) + accent(t, 0.712, 0.768)
        if t > 0.74, t < 0.88 { p.doing = Doing(kind: .pose, progress: (t - 0.74) / 0.14, strength: 0.4, spot: .chest) }
        return p
    }

    // A suspended spin, or two head bangs and a splayed stage dive.
    // The feet tuck after take-off, open at the apex, and reach for
    // the floor before the full weight lands.
    static func leap(_ t: Float, bird: Bool, mirror: Float, rock: Bool) -> DancePose {
        var p = DancePose()
        let a: Float = rock ? 0.495 : 0.231
        let b: Float = rock ? 0.776 : 0.621
        let load = accent(t, a-0.155, a+0.006)
        let fly = arc(t, a, b)
        let tuck = accent(t, a, b-0.04)
        let land = accent(t, b-0.018, b+0.123)
        let rebound = rock ? 0 : arc(t, 0.73, 0.849)
        let heavy = rock ? accent(t, 0.02, 0.174) + accent(t, 0.195, 0.354) : 0
        let punch = rock ? accent(t, 0.124, 0.245) + accent(t, 0.313, 0.433) : 0
        let open = accent(t, b-0.056, b+0.215)
        let wind = accent(t, a-0.216, a+0.073)
        p.lift = (bird ? 0.222 : 0.25) * fly + 0.079 * rebound
        p.squash = 0.133 * load + 0.14 * land + 0.074 * heavy + 0.04 * accent(t, 0.837, 0.965)
        p.turn = rock ? 0 : mirror * 2 * .pi * ramp(t, a-0.017, b+0.012)
        p.pitch = 0.266 * load - 0.28 * fly + 0.219 * land + 0.312 * heavy - 0.223 * punch
        p.yaw = mirror * (-0.388 * wind + 0.215 * fly + 0.38 * open - 0.21 * heavy)
        p.lean = mirror * (0.057 * wind - 0.073 * open)
        p.gaze = mirror * (0.045 * accent(t, a-0.14, a+0.082) - 0.042 * open)
        p.roll = mirror * (0.14 * wind - 0.195 * tuck + 0.184 * open - 0.145 * punch)
        p.wing = 0.86 * fly + 0.57 * rebound + 0.48 * punch
        p.blink = 0.91 * land + accent(t, a-0.102, a-0.036)
        func kick(_ side: Float) -> Shoe {
            let leading = side == mirror
            let out: Float = (bird ? 0.084 : 0.038) * (rock ? 1 : -0.59)
            let reach: Float = leading ? 1 : 0.47
            let kick = reach * fly + (1 - reach) * rebound
            let height = (bird ? 0.108 : 0.072) * kick
            return Shoe(x: side * out * tuck, y: height, z: (bird ? 0.155 : 0.09) * kick,
                        yaw: side * 0.15 * fly, pitch: (bird ? -0.71 : -0.26) * kick, roll: side * 0.14 * fly)
        }
        p.left = kick(-1)
        p.right = kick(1)
        p.middle.y = 0.037 * fly
        if rock, t > 0.10, t < 0.40 {
            // Two bangs of the head before it jumps.
            let from: Float = t < 0.25 ? 0.10 : 0.275
            if t - from < 0.09 { p.doing = Doing(kind: .stomp, progress: max(0, t - from) / 0.09, strength: 0.5, side: mirror) }
        } else if !rock, t > a, t < b { p.doing = Doing(kind: .spin, progress: (t - a) / (b - a), strength: 0.8, side: mirror) }
        return p
    }

    /// Only when someone asks for it: crouch, once around in the air, and a
    /// landing that needs a moment.
    static func somersault(_ t: Float, bird: Bool) -> DancePose {
        var p = DancePose()
        let a: Float = 0.215, b: Float = 0.655
        let load = accent(t, a - 0.19, a + 0.02), fly = arc(t, a, b), tuck = accent(t, a + 0.015, b - 0.03)
        let land = accent(t, b - 0.02, b + 0.15), pride = ramp(t, b + 0.12, b + 0.2) - ramp(t, 0.9, 0.99)
        p.lift = (bird ? 0.33 : 0.31) * fly
        p.flip = -2 * .pi * ramp(t, a + 0.01, b - 0.012)
        p.squash = 0.15 * load + 0.16 * land
        p.pitch = 0.27 * load + 0.21 * land - 0.16 * pride
        p.roll = 0.1 * load - 0.05 * pride
        p.wing = 0.9 * fly + 0.5 * pride
        p.blink = 0.9 * land
        p.grin = pride
        func foot(_ side: Float) -> Shoe {
            Shoe(x: -side * 0.03 * tuck, y: (bird ? 0.1 : 0.075) * tuck, z: 0.05 * tuck, pitch: (bird ? -0.5 : -0.2) * tuck, roll: side * 0.1 * tuck)
        }
        p.left = foot(-1)
        p.right = foot(1)
        p.middle.y = 0.04 * tuck
        if t > a, t < b { p.doing = Doing(kind: .spin, progress: (t - a) / (b - a), strength: 0.8, spot: .chest) }
        return p
    }

    // The body floats up behind a slow winding turn. For soul the wave
    // starts in one toe and passes through the shoulders into the other.
    static func flow(_ t: Float, bird: Bool, mirror: Float, floating: Bool) -> DancePose {
        var p = DancePose()
        let shell = ramp(t, 0, 0.19) * ramp(t, 1, 0.81)
        let wave = 2 * Float.pi * t
        if floating {
            let float = arc(t, 0.104, 0.874)
            let spread = accent(t, 0.12, 0.87)
            let curl = sin(wave - 0.43) * float
            p.lift = (bird ? 0.176 : 0.192) * float + 0.032 * float * cos(2 * wave)
            p.x = -mirror * 0.107 * curl
            p.turn = mirror * 2 * .pi * ramp(t, 0.108, 0.878)
            p.pitch = -0.23 * float + 0.14 * curl
            p.roll = -mirror * 0.25 * curl
            p.squash = 0.068 * (accent(t, 0.012, 0.148) + accent(t, 0.844, 1))
            p.blink = ramp(t, 0.15, 0.294) - ramp(t, 0.63, 0.781)
            p.wing = 0.85 * spread
            p.left.pitch = 0.21 * float
            p.right.pitch = p.left.pitch
            p.left.y = 0.041 * (float - curl)
            p.right.y = 0.041 * (float + curl)
            if t > 0.13, t < 0.86 { p.doing = Doing(kind: .spin, progress: (t - 0.13) / 0.73, strength: 0.35, side: mirror) }
        } else {
            let section = 1.7 * wave - 0.084 * sin(3 * wave)
            let sway = sin(section) * shell * mirror
            let circle = cos(section) * shell
            let trail = sin(section-1.11) * shell * mirror
            let snap = accent(t, 0.716, 0.835)
            p.lean = 0.111 * sway
            p.bob = 0.037 * (shell + circle)
            p.squash = 0.068 * (shell - circle)
            p.yaw = 0.34 * trail + 0.137 * sway
            p.roll = -0.27 * trail
            p.pitch = -0.211 * circle + 0.146 * snap
            p.gaze = 0.04 * sway
            p.blink = accent(t, 0.36, 0.546) + 0.80 * snap
            p.wing = 0.64 * (shell + 0.40 * circle)
            if t > 0.73, t < 0.84 { p.doing = Doing(kind: .pose, progress: (t - 0.73) / 0.11, strength: 0.3, side: mirror, spot: .chest) }
            func peel(_ side: Float) -> Shoe {
                let up = max(0, -sway*side)
                return Shoe(y: 0.069 * up, z: 0.065 * up, pitch: 0.27 * up, roll: side * 0.105 * up)
            }
            p.left = peel(-1)
            p.right = peel(1)
        }
        return p
    }

    static func steps(_ t: Float, bird: Bool, mirror: Float, move: CompanionStep) -> DancePose {
        let jazz = move == .charleston, jig = move == .jig
        // Alternate the load. Jazz swings the offbeat late, the jig packs
        // two short clicks into a hop, and samba accents the 3-3-2 clave.
        let u = (t-0.025)/0.95
        let count: Float = jazz ? 2 : (jig ? 3 : 2.5)
        let angle = u * count * 2 * .pi
        let phase = angle + (jazz ? -0.41 * sin(angle) : 0.17 * sin(2 * angle))
        let mask = ramp(t, 0.005, 0.099) * ramp(t, 0.995, 0.92)
        let swing = mirror * mask * sin(phase-0.238)
        let weight = mirror * mask * sin(phase+0.262)
        let off = cos(phase) * mask
        var p = DancePose()
        var jump: Float = 0, drop: Float = 0, step: Float = 0
        if jig {
            jump = 0.079 * arc(t,0.108,0.237) + 0.115 * arc(t,0.406,0.56) + 0.157 * arc(t,0.718,0.90)
            drop = accent(t,0.021,0.11) + accent(t,0.225,0.31) + accent(t,0.35,0.423)
            drop += accent(t,0.54,0.638) + accent(t,0.64,0.73) + accent(t,0.884,0.989)
            step = 0.103 * mirror * (ramp(t,0.108,0.237) - 2*ramp(t,0.406,0.56) + ramp(t,0.718,0.9))
            p.turn = mirror * 2 * .pi * ramp(t,0.68,0.929)
            p.yaw = 0.16 * weight
            p.roll = -0.136 * weight
            p.pitch = 0.093 * drop - 0.87 * jump
            p.wing = 0.68 * mask
        } else if jazz {
            let kick = accent(t,0.648,0.915)
            p.yaw = 0.348 * swing + 0.11 * weight
            p.roll = -0.212 * weight + 0.109 * kick * mirror
            p.pitch = -0.12 * off + 0.116 * cos(phase*2) * mask - 0.112 * kick
            p.gaze = -0.03 * swing
            p.bob = 0.041 * swing*swing
            p.wing = 0.364 * mask + 0.51 * kick
            drop = mask * (1-swing*swing)
        } else {
            let hit = accent(t,0.06,0.183) + accent(t,0.412,0.546) + accent(t,0.755,0.878)
            let skip = arc(t,0.178,0.308) + arc(t,0.534,0.685)
            p.turn = -mirror * 0.68 * (ramp(t,0.178,0.308)-ramp(t,0.534,0.685))
            jump = 0.113 * skip
            step = mirror * (bird ? 0.082 : 0.126) * (ramp(t,0.178,0.308)-ramp(t,0.534,0.685))
            p.yaw = 0.281 * off * mirror
            p.roll = -0.208 * swing - 0.11 * hit * mirror
            p.pitch = 0.187 * hit - 0.143 * skip
            p.wing = 0.54 * mask + 0.15 * skip
            drop = hit
        }
        p.x = step
        p.lift = jump
        p.squash = (jazz ? 0.063 : 0.097) * drop
        p.lean = (jig ? 0.041 : 0.079) * weight
        p.blink = accent(t,0.442,0.498) + accent(t,0.861,0.908)
        func foot(_ side: Float) -> Shoe {
            let up = ramp(-swing*side, 0.07, 0.96)
            let forward = jazz ? sin(phase*0.5+0.64) : (jig ? cos(phase*2) : off)
            let kick = forward * up
            let out: Float = jig ? -0.91 : (jazz ? 0.82 : 1)
            return Shoe(x: side * (bird ? 0.092 : 0.039) * out * up,
                        y: (bird ? 0.149 : 0.086) * up,
                        z: (bird ? 0.177 : 0.105) * kick,
                        yaw: 0.177 * side * out * up, pitch: (bird ? -0.68 : -0.28) * kick,
                        roll: side * up * 0.154)
        }
        p.left = foot(-1)
        p.right = foot(1)
        p.middle.y = 0.047 * swing*swing
        if jazz, t > 0.70, t < 0.88 { p.doing = Doing(kind: .pose, progress: (t - 0.70) / 0.18, strength: 0.4, side: mirror, spot: .chest) }
        if !jazz, !jig, drop > 0.35 {
            let from: Float = t < 0.3 ? 0.082 : t < 0.65 ? 0.440 : 0.780
            p.doing = Doing(kind: .stomp, progress: min(1, max(0, (t - from) / 0.09)), strength: 0.35, side: mirror)
        }
        return p
    }
}

extension DancePose {
    /// Hop into profile, glide backwards four times, kick back to centre.
    static func moonwalk(_ t: Float, bird: Bool, mirror: Float) -> DancePose {
        func bump(_ a: Float, _ b: Float) -> Float { accent(t, a, b) }
        func flight(_ a: Float, _ b: Float) -> Float {
            let u = min(1, max(0, (t - a) / (b - a)))
            let arc = 4 * u * (1 - u)
            return arc * (1 - (1 - arc) * (1 - arc))
        }

        let entry = flight(0.05, 0.176), exit = flight(0.795, 0.951)
        let profile = ramp(t, 0.05, 0.176) - ramp(t, 0.795, 0.951)
        let glide = ramp(t, 0.123, 0.184) - ramp(t, 0.786, 0.849)
        let step = (t - 0.18) / 0.152
        let a = ramp(step, 0.12, 0.88)
        let b = ramp(step, 1.12, 1.88)
        let c = ramp(step, 2.12, 2.88)
        let d = ramp(step, 3.12, 3.88)

        // Each slide travels two strides on the flat foot and one on the
        // body. The opposite heel rolls up and holds its world-space toe
        // still. Exchange heels only in the short pause between slides.
        let stride: Float = bird ? 0.113 : 0.105
        let slide = stride * (0.5 - a + b - c + d)
        let weight = 1 - 2 * ramp(step, 0.88, 1.12) + 2 * ramp(step, 1.88, 2.12)
        let support = mirror * (weight - 2 * ramp(step, 2.88, 3.12))
        let angle: Float = bird ? 0.90 : 1.02
        let beat = 2 * Float.pi * step
        let load = bump(0, 0.096) + 0.75 * bump(0.15, 0.216)
                 + 1.13 * bump(0.741, 0.819) + bump(0.919, 1)

        var p = DancePose()
        // Chirp's trailing feather sits on the right, even when mirrored.
        let bias: Float = bird ? -0.049 : 0
        p.x = (mirror * stride * (2 - a - b - c - d) + bias) * profile
        p.turn = (mirror * angle + 0.166) * profile
        p.lift = (bird ? 0.116 : 0.098) * entry + (bird ? 0.174 : 0.153) * exit
        p.squash = 0.095 * load
        p.lean = 0.042 * support * glide
        p.bob = (0.017 - 0.014 * cos(beat - 0.49)) * glide
        p.pitch = 0.14 * load - 0.16 * exit + (0.094 + 0.066 * cos(beat - 0.82)) * glide
        p.yaw = mirror * (0.19 * bump(0.01, 0.15) - 0.206 * profile - 0.19 * bump(0.746, 0.911))
        p.yaw -= 0.091 * cos(0.5 * beat - 0.23) * mirror * glide
        p.roll = mirror * (0.12 * entry - 0.17 * exit) - 0.088 * support * glide
        p.gaze = mirror * (0.037 * bump(0, 0.168) - 0.032 * bump(0.523, 0.87))
        p.grin = ramp(t, 0.795, 0.847) - ramp(t, 0.898, 0.939)
        p.blink = bump(0.034, 0.092) + bump(0.924, 0.987)
        p.wing = 0.61 * entry + 0.89 * exit + (0.357 - 0.115 * cos(beat)) * glide

        func shoe(_ side: Float) -> Shoe {
            var foot = Shoe()
            let front = -side * mirror
            let heel = (0.5 + 0.5 * side * support) * glide
            let tilt = (bird ? 0.67 : 0.28) * heel
            let kick = front > 0 ? exit : entry * 0.54
            // The travel axis is horizontal on screen, even for the far
            // shoe. Undo the stage turn so the supporting shoe holds depth.
            foot.x = -side * slide * cos(angle) * profile
            foot.z = front * slide * sin(angle) * profile
            foot.z += (bird ? 0.17 : 0.085) * kick
            foot.pitch = tilt - (bird ? 0.55 : 0.32) * kick
            foot.y = (bird ? 0.103 : 0.069) * kick
            if bird {
                // Support radius of the 2.22-power pebble in the floor
                // normal direction, pivoting from its bottom centre.
                let y = 0.091 * cos(tilt), z = 0.179 * sin(tilt)
                let q: Float = 2.22 / 1.22
                foot.y += max(0, pow(pow(y, q) + pow(z, q), 1 / q) - y)
            } else {
                foot.y += 0.245 * (1 - cos(tilt))
            }
            return foot
        }
        p.left = shoe(-1)
        p.right = shoe(1)
        p.middle.y = 0.041 * glide
        if glide > 0.5 { p.doing = Doing(kind: .slide, progress: min(1, max(0, (t - 0.15) / 0.68)), strength: 0.6, side: -mirror) }
        return p
    }
}


extension DancePose {
    // Drop into a plié, transfer weight onto one toe, turn and open out.
    // The eyes spot the audience while the shoulders follow through.
    static func pirouette(_ t: Float, bird: Bool, mirror: Float) -> DancePose {
        func ease(_ a: Float, _ b: Float) -> Float { ramp(t, a, b) }
        let wind = ease(0.01, 0.19) - ease(0.19, 0.328)
        let rise = ease(0.213, 0.334) - ease(0.656, 0.80)
        let catchStep = ease(0.688, 0.80) - ease(0.80, 0.945)
        let open = ease(0.55, 0.729) - ease(0.79, 0.989)
        let spot = ease(0.219, 0.306) - ease(0.306, 0.467)
        let release = ease(0.436, 0.62) - ease(0.62, 0.76)
        var p = DancePose()
        p.turn = mirror * (2 * .pi) * ease(0.255, 0.71)
        p.gaze = mirror * (0.044 * spot - 0.038 * release + 0.021 * open)
        p.yaw = mirror * (-0.442 * wind + 0.278 * spot - 0.196 * release + 0.187 * open)
        p.roll = mirror * (0.145 * wind - 0.092 * rise - 0.148 * open + 0.086 * catchStep)
        p.pitch = 0.158 * wind - 0.14 * rise - 0.133 * open + 0.17 * catchStep
        p.bob = (bird ? 0.058 : 0.038) * rise
        p.squash = 0.105 * wind + 0.08 * catchStep
        p.wing = 0.43 * wind + 0.74 * rise + 0.25 * open
        p.blink = ease(0.134, 0.165) - ease(0.17, 0.206)
        p.lean = mirror * (-0.076 * wind + (bird ? 0.058 : 0.025) * rise + 0.054 * open)

        // Chirp steps inward onto a single planted slipper. Offset the root
        // by the rotating pivot's displacement so the toe stays in place.
        // Stereo can balance directly on its centre lobe.
        var support = Shoe(), free = Shoe()
        if bird {
            let step = ease(0.105, 0.218) - ease(0.824, 0.935)
            let place = ease(0.08, 0.16) - ease(0.16, 0.227)
            let returnStep = ease(0.805, 0.862) - ease(0.865, 0.957)
            let pivot = mirror * 0.077
            p.x = pivot * (cos(-0.166) - cos(p.turn - 0.166))
            p.z = pivot * (sin(p.turn - 0.166) - sin(-0.166))
            support.x = (pivot - 0.219 * mirror) * step
            support.z = -0.053 * step
            support.y = 0.061 * (place + returnStep)
            support.pitch = -0.27 * place + 0.31 * returnStep
        } else {
            support.x = -mirror * 0.035 * rise
            support.y = 0.075 * rise
            support.pitch = 0.236 * rise
            support.z = 0.064 * rise
            support.roll = mirror * 0.115 * rise
        }
        let arabesque = ease(0.233, 0.337) - ease(0.717, 0.795)
        let reach = ease(0.582, 0.701) - ease(0.70, 0.795)
        free.x = -mirror * (bird ? 0.061 : 0.032) * reach
        free.y = (bird ? 0.109 : 0.071) * arabesque + (bird ? 0.046 : 0.012) * reach
        free.z = (bird ? -0.127 : -0.073) * arabesque
        free.pitch = (bird ? 0.523 : 0.292) * arabesque
        free.roll = -mirror * 0.135 * arabesque
        free.yaw = -mirror * 0.148 * arabesque
        p.left = mirror > 0 ? free : support
        p.right = mirror > 0 ? support : free
        if t > 0.27, t < 0.70 { p.doing = Doing(kind: .spin, progress: (t - 0.27) / 0.43, strength: 0.7, side: mirror) }
        return p
    }

    // Two bars of three. Lead forward, step out, close. Reverse the box
    // and finish with a bow. Place each foot first, then solve the hips
    // halfway between them so the supporting shoe never slides.
    static func waltz(_ t: Float, bird: Bool, mirror: Float) -> DancePose {
        let beat = (t - 0.051) * 8.2
        func ease(_ a: Float, _ b: Float) -> Float { ramp(beat, a, b) }
        func step(_ i: Float) -> Float { ease(i + 0.08, i + 0.89) }
        func toe(_ i: Float) -> Float {
            let lift = sin(.pi * min(1, max(0, beat - i)))
            return lift * lift
        }
        let side = mirror * (bird ? Float(0.105) : 0.092)
        let depth: Float = bird ? 0.184 : 0.166
        let a = SIMD2(side * (step(2) - step(4)), depth * (step(0) - step(4)))
        let b = SIMD2(side * (step(1) - step(5)), depth * (step(1) - step(3)))
        let centre = (a + b) * 0.5
        let half = (b - a) * 0.5
        var p = DancePose()
        p.x = cos(-0.166) * centre.x + sin(-0.166) * centre.y
        p.z = cos(-0.166) * centre.y - sin(-0.166) * centre.x
        let low = ease(-0.409, 0.03) - ease(0.03, 0.84) + ease(2.46, 3.04) - ease(3.04, 3.84)
        let rise = ease(0.47, 1.85) - ease(2.13, 2.98) + ease(3.47, 4.85) - ease(5.13, 5.98)
        let sway = ease(-0.4, 1.48) - 2 * ease(1.71, 4.39) + ease(4.65, 6.28)
        let bow = ease(5.66, 6.53) - ease(6.68, 7.735)
        let lead = toe(0) + toe(2) + toe(4)
        let follow = toe(1) + toe(3) + toe(5)
        let carry = ease(-0.4, 0.3) - ease(5.45, 6.18)
        p.lean = mirror * (0.041 * (lead - follow) + 0.018 * sway)
        p.squash = 0.076 * low + 0.096 * bow
        p.roll = mirror * (-0.168 * sway - 0.044 * bow)
        p.yaw = mirror * ((bird ? 0.492 : 0.363) * sway - 0.106 * bow)
        p.pitch = (bird ? 0.424 : 0.281) * bow - 0.146 * rise + 0.075 * low
        p.gaze = mirror * 0.042 * sway
        p.blink = ease(6.01, 6.37) - ease(6.88, 7.21)
        p.bob = (bird ? 0.061 : 0.042) * rise
        p.wing = 0.245 * carry + 0.712 * rise + 0.368 * bow
        p.middle.y = 0.034 * carry + 0.032 * rise
        let lift: Float = bird ? 0.107 : 0.077
        var first = Shoe(), second = Shoe()
        first.x = -half.x
        first.z = -half.y
        first.y = lift * lead
        first.pitch = (bird ? -0.41 : -0.25) * toe(0) + 0.226 * (toe(2) + toe(4))
        first.roll = -mirror * 0.154 * lead
        second.x = half.x
        second.z = half.y
        second.y = lift * follow
        second.pitch = (bird ? 0.432 : 0.27) * toe(3) - 0.207 * (toe(1) + toe(5))
        second.roll = mirror * 0.154 * follow
        p.left = mirror > 0 ? first : second
        p.right = mirror > 0 ? second : first
        if beat > 6.4, beat < 6.9 { p.doing = Doing(kind: .pose, progress: (beat - 6.4) / 0.5, strength: 0.4, side: mirror, spot: .chest) }
        return p
    }
}


extension DancePose {
    // Roll onto the shoulder, balance on the crown, spin, then push off
    // the opposite shoulder. The floor follows the actual support profile.
    static func backspin(_ t: Float, bird: Bool, mirror: Float) -> DancePose {
        func ease(_ a: Float, _ b: Float) -> Float { ramp(t, a, b) }
        func hit(_ a: Float, _ b: Float, _ c: Float) -> Float {
            ease(a,b) - ease(b,c)
        }
        var p = DancePose()
        let m = mirror
        let up = ease(0.096,0.323), down = ease(0.692,0.906)
        let inverted = up - down
        let spin = ease(0.395,0.657)
        let wind = hit(0,0.073,0.173)
        let catchBeat = hit(0.877,0.925,1)
        let balance = ease(0.283,0.335) - ease(0.666,0.712)
        // The tall lobe of Stereo and Chirp's tuft both balance at about
        // thirteen degrees off-axis. This offset belongs to the mesh and
        // stays on the same side even on a mirrored entry.
        p.flip = m * .pi * (up + down) + 0.224*inverted
        let lead = hit(0.301,0.391,0.487) - hit(0.584,0.663,0.756)
        p.turn = 0.166*inverted + m * (2 * .pi * spin - 0.34*lead)
        p.lift = support(p.flip, bird: bird) - 0.52
        p.x = m * (0.079*wind - 0.081*hit(0.103,0.286,0.463) + 0.084*hit(0.633,0.858,0.976))
        p.squash = 0.118*wind + 0.102*catchBeat
        p.yaw = m * (-0.32*wind + 0.19*lead + 0.217*catchBeat)
        p.pitch = 0.163*wind + 0.18*catchBeat
        p.roll = m * (-0.17*wind + 0.11*catchBeat)
        p.gaze = m * (0.041*lead - 0.036*wind)
        p.blink = hit(0.069,0.094,0.12) + hit(0.887,0.918,0.961)
        p.wing = (bird ? 0.92 : 0)*balance
        // Split the feet, switch the leading toe through the spin, then
        // tuck both in before the return. Keep the centre lobe attached.
        let scissors = balance - 2*hit(0.414,0.535,0.647)
        func foot(_ sign: Float) -> Shoe {
            let kick = m*sign*scissors
            let tuck = (balance - kick) * 0.5
            var f = Shoe()
            f.x = sign * (bird ? 0.091 : 0.042) * balance
            f.y = (bird ? 0.104 : 0.064)*tuck
            f.z = (bird ? 0.169 : 0.094)*kick
            f.pitch = -(bird ? 0.67 : 0.28)*kick
            f.roll = sign*(bird ? 0.26 : 0.11)*balance
            return f
        }
        p.left = foot(-1)
        p.right = foot(1)
        p.middle.y = 0.027*balance
        if t > 0.37, t < 0.68 { p.doing = Doing(kind: .spin, progress: (t - 0.37) / 0.31, side: m) }
        return p
    }

    // One joint at a time. Eyes cue the next hit, the head locks first,
    // the chest catches up and the unloaded toe answers a beat later.
    static func robot(_ t: Float, bird: Bool, mirror: Float) -> DancePose {
        func step(_ at: Float, _ duration: Float) -> Float {
            let x = min(1,max(0,(t-at)/duration))
            return x*x*(3-2*x)
        }
        func lock(_ a: Float, _ b: Float, _ width: Float = 0.052) -> Float {
            step(a,width) - step(b,width)
        }
        var p = DancePose()
        let m = mirror
        let look = lock(0.067,0.274,0.031) - lock(0.275,0.424,0.031)
        let neck = lock(0.099,0.294) - lock(0.294,0.439)
        let ribs = lock(0.155,0.358) - lock(0.358,0.467)
        let toe = lock(0.211,0.302) - lock(0.397,0.478)
        let brake = lock(0.146,0.169,0.023) - lock(0.341,0.364,0.023)
        let leanBack = lock(0.497,0.687,0.088)
        let tick = lock(0.571,0.612,0.035) - lock(0.65,0.691,0.035)
        let rewind = lock(0.723,0.845,0.066)
        let stamp = lock(0.834,0.897,0.051)
        let rebound = lock(0.895,0.949,0.051)
        let pop = lock(0,0.058,0.052) + lock(0.448,0.492,0.04)
        p.gaze = m*(0.044*look - 0.036*rewind + 0.038*tick)
        p.blink = lock(0.004,0.062,0.032) + 0.72*lock(0.84,0.876,0.027)
        p.yaw = m*(0.458*neck + 0.044*brake + 0.232*tick - 0.376*rewind)
        p.pitch = 0.228*pop - 0.353*leanBack + 0.254*stamp - 0.092*rebound
        p.roll = m*(-0.172*ribs + 0.12*neck - 0.126*tick + 0.204*rewind - 0.069*rebound)
        p.lean = m*(0.093*ribs - 0.088*rewind + 0.026*brake)
        p.bob = 0.048*leanBack + 0.024*rebound + 0.024*abs(toe)
        p.squash = 0.108*pop + 0.126*stamp + 0.047*abs(brake)
        p.wing = bird ? 0.84*abs(ribs) + 0.72*leanBack + 0.46*stamp : 0
        if t > 0.585, t < 0.69 { p.doing = Doing(kind: .pose, progress: (t - 0.585) / 0.105, strength: 0.35, side: m, spot: .chest) }
        if t > 0.86, t < 0.92 { p.doing = Doing(kind: .stomp, progress: (t - 0.86) / 0.06, strength: 0.5, side: m) }
        func foot(_ sign: Float) -> Shoe {
            let tap = max(0,-sign*m*toe)
            let kick = sign*m > 0 ? rewind : 0
            let amount = tap + kick
            var f = Shoe()
            f.x = sign*(bird ? 0.073 : 0.03)*amount
            f.y = (bird ? 0.113 : 0.061)*tap + (bird ? 0.148 : 0.079)*kick
            f.z = (bird ? 0.092 : 0.043)*tap + (bird ? 0.173 : 0.105)*kick
            f.yaw = 0.17*sign*amount
            f.pitch = (bird ? 0.31 : 0.123)*tap - (bird ? 0.69 : 0.32)*kick
            f.roll = 0.141*sign*amount
            return f
        }
        p.left = foot(-1)
        p.right = foot(1)
        return p
    }
}
