import Foundation
import simd

/// Makes calm numbers of a song for a picture to follow. It hears three bands of level and
/// counts along with the beat, and finds the drop without knowing what comes next.
/// It has no clock of its own, so a test can play it a whole song in a moment.
struct SpaceScore: Sendable {
    /// Bass, middle, treble and loudness, 0 to 1. Quick to rise, slow to fall.
    private(set) var sound = SIMD4<Float>.zero
    /// Of this part of the song: low in a verse, high in a chorus. Quiet songs never get far up.
    private(set) var energy: Float = 0.3
    /// 1 at the drop, then a straight line down to 0 over eight beats. Worlds read the time since the drop from it.
    var drop: Float { isCalm ? 0 : Float(max(0, 1 - since / Self.fall)) }
    static let fall = 8.0
    /// How far the breath comes at once. The rest takes another second.
    static let gasp: Float = 0.85
    /// How many there have been.
    private(set) var drops = 0
    /// Beats since the last drop, also when its line is long over. 999 if there was none.
    var sinceDrop: Float { isCalm ? 999 : Float(min(999, since)) }
    /// 0.85 as soon as the song holds its breath, and slowly on to 1 for as long as it does.
    private(set) var hush: Float = 0
    /// How hard both dance.
    private(set) var dance: Float = 0
    /// Seconds, beats, and how far they've flown. None of them ever runs backwards.
    private(set) var seconds = 0.0, beats = 0.0, travel = 0.0
    /// Beats per second.
    private(set) var tempo = 1.8
    /// Reduce Motion. Light still breathes with the song, but nothing beats, bursts or flies.
    var isCalm = false
    /// Extra speed on the way to another world.
    var rush: Float = 0

    private var last: Double?, clock = 0.0, began = 0.0
    /// How fast the beat turns, like a record: 1 while it plays, 0 at rest. And how hard it's pulled back into step, in beats a second.
    private(set) var spin = 1.0
    private var pull = 0.0
    /// How lively the song is known to be, if anybody knows.
    private var nature: Float?

    /// The levels without their rattling, and when they last came.
    private var level = SIMD3<Float>.zero, heard = -10.0, live: Float = 0
    /// How much of what's on screen is made up from the beat, because nobody can hear the song.
    private var made: Float = 0
    /// What every band does between two beats, and how loud the song gets when it's all there.
    private var low = SIMD3<Float>.zero, high = SIMD3<Float>(repeating: 0.4)
    private var full: Float = 0.45, fullBass: Float = 0.5
    private var lively: Float = 0.5
    private var loud: Float = 0, part: Float = 0.3

    /// The last four seconds in fifths of one, newest last: the highest bass and loudness.
    private var past = [SIMD2<Float>](), cell = 0
    private var before: Float = 0, gap = 0.0, usualGap = 0.0, held = -10.0, breath = 0.0
    /// When it dropped, how many beats ago, and whether it was only a lonely thump.
    private var dropped = -60.0, since = 999.0, isDoubted = false, bassBefore: Float = 0, bassSince: Float = 0

    /// Another song. What's on screen goes on from where it is.
    mutating func begin(nature: Float?, at time: Double) {
        self.nature = nature
        began = time
        (low, high) = (.zero, SIMD3(repeating: 0.4))
        (full, fullBass, lively) = (0.45, 0.5, nature ?? 0.5)
        (past, cell, before, gap, usualGap, held) = ([], 0, 0, 0, 0, -10)
    }

    /// Once per picture. Without levels it moves with the beat alone.
    mutating func hear(_ levels: SIMD3<Float>?, beats: Double, tempo: Double, dance: Float, at time: Double, isPlaying: Bool = true) {
        let step = min(0.1, max(0, time - (last ?? time))), dt = Float(step)
        defer { last = time }
        let gone = count(beats, step, tempo, isPlaying: isPlaying)
        // A drop goes on through a pause, or its light would stand still in the picture.
        since += isCalm || !isPlaying && since < Self.fall ? step * tempo : gone
        self.tempo = tempo
        if let levels { heard = time; follow(levels, dt) } else if time - heard > 0.3 || !isPlaying { level *= exp(-dt * 6) }
        let isHeard = isPlaying && time - heard <= 0.3
        live += ((isHeard ? 1 : 0) - live) * near(dt, isHeard ? 0.05 : 0.4)
        // Levels often come a moment after the song. Nothing pretends to know it before that.
        let isAlone = !isHeard && isPlaying && time - max(began, heard) > 1.2
        made += ((isAlone ? 1 : 0) - made) * near(dt, isAlone ? 0.8 : 0.1)

        if isHeard, time - began > 0.05 {
            measure(dt)
            holdBreath(time, dt)
            findDrop(time)
        } else {
            hush *= exp(-dt * 5)
        }
        doubt(time, dt)

        let goal = isPlaying ? simd_mix(listen() * live, imagine(), SIMD4(repeating: made)) : .zero
        if isCalm {
            // Breathes with the song instead of beating with it.
            sound += (goal - sound) * near(dt, 0.9)
        } else {
            for i in 0..<4 { sound[i] += (goal[i] - sound[i]) * near(dt, goal[i] > sound[i] ? 0.016 : i == 3 ? 0.35 : isPlaying ? 0.11 : 0.5) }
        }

        // Parts come and go slowly when nobody hears them.
        let guess = 0.62 + 0.14 * sin(Float((beats / 64).truncatingRemainder(dividingBy: 1)) * 2 * .pi)
        let mood = isPlaying ? power * (part + (guess - part) * made) : 0.12
        let isBursting = time - dropped < 0.8 && !isDoubted
        energy += (min(1, isBursting ? max(mood, 0.55 + 0.4 * power) : mood) - energy) * near(dt, isBursting ? 0.12 : mood > energy ? 0.9 : 2.2)
        self.dance += (min(1, max(0, dance)) - self.dance) * near(dt, 0.35)

        seconds += step * (isCalm ? 0.12 : 1)
        let burst = isCalm ? 0 : 3.4 * drop * drop
        travel += step * Double((0.25 + 0.9 * energy + burst + rush) * (1 - 0.92 * min(1, hush / Self.gasp))) * (isCalm ? 0.05 : 1)
    }

    /// How much of the way somebody goes in this time when they'd be two thirds there after `tau`.
    private func near(_ dt: Float, _ tau: Float) -> Float { 1 - exp(-dt / tau) }

    // MARK: - Counting

    /// The beat is the one Juju dances to, to the picture. On a pause it runs down like a record player that's
    /// switched off, and after it, it speeds up and finds back into step without a jump. Gives back how far it came.
    private mutating func count(_ now: Double, _ step: Double, _ tempo: Double, isPlaying: Bool) -> Double {
        defer { clock = now }
        guard last != nil else { beats = now; return 0 }
        guard !isCalm else { return 0 }
        // Aims a little below 0, so it really stops, after 0.6 s.
        spin = isPlaying ? min(1, spin + step / 0.3) : max(0, spin - (spin + 0.055) * (1 - exp(-step / 0.2)))
        let went = max(0, now - clock)
        var off = now - (beats + went)
        off -= off.rounded()
        if !isPlaying || abs(off) < 1e-6 { pull = 0 } else { pull += (min(tempo, max(-0.5 * tempo, off * 3)) - pull) * (1 - exp(-step / 0.1)) }
        let gone = isPlaying ? max(0, went + pull * step) * spin : step * tempo * spin
        beats += gone
        return gone
    }

    // MARK: - Listening

    private mutating func follow(_ levels: SIMD3<Float>, _ dt: Float) {
        for i in 0..<3 { level[i] += (min(1, max(0, levels[i])) - level[i]) * near(dt, levels[i] > level[i] ? 0.008 : 0.05) }
    }

    /// The song's own scale, so an old quiet recording moves as much as a loud new one.
    private mutating func measure(_ dt: Float) {
        for i in 0..<3 {
            low[i] += (level[i] - low[i]) * near(dt, level[i] < low[i] ? 0.12 : 2.5)
            high[i] += (level[i] - high[i]) * near(dt, level[i] > high[i] ? 0.08 : 4)
        }
        let now = Self.loudness(level)
        loud += (now - loud) * near(dt, now > loud ? 0.18 : 0.4)
        full += (loud - full) * near(dt, loud > full ? 1.2 : 45)
        fullBass += (high.x - fullBass) * near(dt, high.x > fullBass ? 1.2 : 45)
        // Drums make a song lively, however quietly it was recorded. A pad is loud without being lively.
        let swing = ((high - low) / simd_max(high, SIMD3(repeating: 0.38)) * SIMD3(0.45, 0.25, 0.3)).sum()
        lively += (min(1, max(0, (swing - 0.12) / 0.33)) * 0.75 + min(1, full / 0.6) * 0.25 - lively) * near(dt, 6)

        let share = 0.5 * loud / max(0.15, full) + 0.3 * high.x / max(0.2, fullBass) + 0.2 * min(1, high.z / 0.6)
        let goal = max(0.12, pow(min(1, max(0, (share - 0.4) / 0.56)), 1.5))
        part += (goal - part) * near(dt, goal > part ? 0.7 : 1.6)
    }

    static func loudness(_ level: SIMD3<Float>) -> Float { (level * SIMD3(0.45, 0.35, 0.2)).sum() }

    /// How much there is to see in this song at its best.
    private var power: Float {
        let own = 0.25 + 0.75 * lively
        return nature.map { 0.65 * (0.15 + 0.85 * $0) + 0.35 * own } ?? own
    }

    /// Each band between its own low and its own high, as large as the song is.
    private func listen() -> SIMD4<Float> {
        let size = (0.3 + 0.7 * power) * min(1, 0.25 + 0.75 * loud / max(0.18, full)), span = high - low
        var out = SIMD4<Float>.zero
        for i in 0..<3 {
            let beat = min(1, max(0, (level[i] - low[i]) / max(0.06, span[i]))), swings = min(1, max(0, (span[i] / max(0.1, high[i]) - 0.12) / 0.35))
            let there = min(1, high[i] / 0.35)
            out[i] = size * there * (0.6 + (0.3 + 0.7 * beat - 0.6) * swings)
        }
        out.w = size * min(1, Self.loudness(level) / max(0.1, loud)) * 0.4 + size * 0.6
        return simd_clamp(out, .zero, .one)
    }

    /// The same without a sound: the kick on the beat, hats on the halves, and a middle that comes and goes.
    private func imagine() -> SIMD4<Float> {
        let beat = Float(beats - beats.rounded(.down)), half = Float((beats * 2) - (beats * 2).rounded(.down)), size = 0.35 + 0.55 * power
        return size * SIMD4(0.35 + 0.65 * exp(-beat * 6), 0.5 + 0.14 * sin(Float((beats / 8).truncatingRemainder(dividingBy: 1)) * 2 * .pi), 0.32 + 0.4 * exp(-half * 7), 1)
    }

    // MARK: - Holding its breath, and the drop

    /// Suddenly quiet, for longer than this song usually is between two notes.
    private mutating func holdBreath(_ time: Double, _ dt: Float) {
        let now = Self.loudness(level), isQuiet = before > 0.16 && now < before * 0.34
        if isQuiet { gap += Double(dt) } else {
            if gap > 0.08 { usualGap = max(usualGap, min(gap, 0.6)) }
            if now > before * 0.62 { gap = 0 }
            before += (now - before) * near(dt, 1.6)
        }
        usualGap *= exp(-Double(dt) / 14)
        // Nobody holds their breath for longer than this. After that it's just a quiet part.
        let isHeld = gap > max(0.12, usualGap * 1.6) && gap < 3
        if gap >= 3 { before += (now - before) * near(dt, 1) }
        if !isHeld {
            // It lets go over about 300 ms, so nothing steps at the drop.
            hush -= hush * near(dt, isQuiet ? 0.7 : 0.1)
        } else if hush < Self.gasp {
            hush = min(Self.gasp, hush + (1 - hush) * near(dt, 0.09))
        } else {
            hush = min(1, hush + (1 - Self.gasp) * dt)
        }
        if isHeld, hush > 0.55 { (held, breath) = (time, gap) }
    }

    /// The bass comes back, or comes in, far above anything of the last bars.
    private mutating func findDrop(_ time: Double) {
        let index = Int((time - began) * 5), now = SIMD2(level.x, Self.loudness(level))
        while cell < index || past.isEmpty { past.append(now); cell = max(cell + 1, index) }
        if past.count > 21 { past.removeFirst(past.count - 21) }
        let earlier = past.dropLast()
        past[past.count - 1] = simd_max(past[past.count - 1], now)
        guard time - began > 4, earlier.count >= 12, since >= Self.fall, isDoubted || time - dropped > max(9, 16 / max(0.8, tempo)) else { return }
        let top = earlier.reduce(SIMD2<Float>.zero, simd_max)
        let comesIn = now.x > top.x * 1.4 && now.x > top.x + 0.2 && now.y > top.y * 1.15 && now.x > fullBass * 0.85
        // After a real stop it only has to come back. After a short one it has to be more than before.
        let comesBack = time - held < 0.2 && now.x > max(0.35, top.x * (breath > 0.7 ? 0.8 : 1.25)) && now.y > top.y * (breath > 0.7 ? 0.8 : 1.1)
        guard comesIn || comesBack else { return }
        (dropped, since, isDoubted, drops) = (time, 0, false, drops + 1)
        bassBefore = earlier.reduce(0) { $0 + $1.x } / Float(earlier.count)
        bassSince = now.x
    }

    /// Without any bass after it, it was one lonely thump, and the real drop may still come soon.
    private mutating func doubt(_ time: Double, _ dt: Float) {
        bassSince += (level.x - bassSince) * near(dt, 0.45)
        if (0.7..<0.8).contains(time - dropped), bassSince < bassBefore * 1.15 { isDoubted = true }
    }
}
