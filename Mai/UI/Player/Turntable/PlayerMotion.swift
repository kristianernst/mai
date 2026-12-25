import Foundation
import Observation

/// The mechanism. Every part has something it wants and a condition that lets it
/// move: a disc waits for the arm to clear it, the needle waits for the arm to be
/// still. Nothing runs on a timer, so a change of mind halfway bends the movement
/// instead of restarting it, and skipping five songs never leaves a part stranded.
///
/// Angles are accumulated from small steps, never read off the clock.
@MainActor @Observable
final class PlayerMotion {
    // MARK: What the player should be doing

    /// The disc and player to show. A new disc goes through the same ritual as a new song.
    @ObservationIgnored var look = PlayerLook() {
        didSet { if look != oldValue { wake() } }
    }
    /// Reduce Motion. Nothing spins, flies or follows the beat. Changes fade.
    @ObservationIgnored var isCalm = false
    /// Where a finger holds the arm, as a place in the song.
    @ObservationIgnored private(set) var held: Double?
    /// 33 or 45, set with the switch on the deck.
    @ObservationIgnored var isFast = false { didSet { if isFast != oldValue { wake() } } }
    /// What the volume knob shows, 0 to 1.
    @ObservationIgnored var volume = 0.5 { didSet { if abs(volume - oldValue) > 0.001 { wake() } } }
    @ObservationIgnored var isKeyDown = false { didSet { if isKeyDown != oldValue { wake() } } }
    /// Someone opened or closed the lid by hand. Nil lets the player decide.
    @ObservationIgnored private(set) var lidChoice: Bool?

    /// True once everything has come to a stop. The only value views observe, so
    /// they can stop asking for frames and start again when something changes.
    private(set) var isResting = false
    /// True while a record just plays and no part is on its way anywhere.
    private(set) var isSteady = false

    // MARK: Where everything is

    struct Disc: Identifiable, Equatable, Sendable {
        enum Phase: Equatable, Sendable { case arriving, seated, leaving }
        let id: Int
        var item: String
        var song: String?
        var phase = Phase.seated
        var angle = 0.0             // Radians, clockwise from above
        var speed = 0.0             // Radians per second
        var height = Spring(0)      // Above the mat
        var slide = Spring(0)       // 0 on the spindle, 1 gone past the round end
        var opacity = Spring(1)
        var wobble = Spring(0)      // Rings after a landing or a kick
        var reached = Spring(1)     // Radius the needle has got to on this disc
        var age = 0.0               // Since it was seated
    }

    struct Touch: Equatable, Sendable {
        var disc: Int
        var radius, angle, height: Double   // On the disc, in its own turn
        var snapped = -1.0                  // Seconds after the lift, once it gives
    }

    /// What the needle rides over. The stage fills this in from the disc's own file.
    @ObservationIgnored var relief = PlayerRelief(base: 0.0195, table: [])

    @ObservationIgnored private(set) var discs: [Disc] = []
    @ObservationIgnored private(set) var platterAngle = 0.0
    @ObservationIgnored private(set) var platterSpeed = 0.0
    @ObservationIgnored private(set) var swing = Spring(0)      // Degrees from home
    @ObservationIgnored private(set) var gap = Spring(1)        // 0 in the groove, 1 raised
    @ObservationIgnored private(set) var parked = Spring(1)     // 1 lying in its clip
    @ObservationIgnored private(set) var lid = Spring(0)        // 0 closed, 1 open
    @ObservationIgnored private(set) var pilot = Spring(0)
    @ObservationIgnored private(set) var key = Spring(0)
    @ObservationIgnored private(set) var fast = Spring(0)
    @ObservationIgnored private(set) var knob = Spring(0.5)
    @ObservationIgnored private(set) var jolt = Spring(0)       // The deck feels a disc land
    @ObservationIgnored private(set) var loud = Spring(0)
    @ObservationIgnored private(set) var kick = 0.0             // Jumps on a beat, then falls
    @ObservationIgnored private(set) var kicks = 0
    @ObservationIgnored private(set) var landings = 0
    @ObservationIgnored private(set) var sinceLanding = 100.0
    @ObservationIgnored private(set) var sinceLift = 100.0
    @ObservationIgnored private(set) var isTouching = false
    /// Where the needle last left a disc, for whatever it was stuck to.
    @ObservationIgnored private(set) var touch: Touch?
    /// 0 for most of a song, 1 when it is over. Discs settle, clear or finish with it.
    @ObservationIgnored private(set) var coda = 0.0
    @ObservationIgnored private(set) var time = 0.0

    // MARK: Private

    @ObservationIgnored private var last: Date?
    @ObservationIgnored private var isPlaced = false
    @ObservationIgnored private var wasPlaying = false
    @ObservationIgnored private var nextID = 0
    @ObservationIgnored private var slowLevel = 0.0
    @ObservationIgnored private var sinceKick = 1.0
    @ObservationIgnored private var idle = 0.0
    @ObservationIgnored private var isAsleep = false
    @ObservationIgnored private var rate = 0.0
    @ObservationIgnored private var lastProgress = 0.0
    @ObservationIgnored private var isDone = false
    @ObservationIgnored private var isEven = false
    @ObservationIgnored private var isPublishing = false
    @ObservationIgnored private var promise: (progress: Double, left: Double)?

    private static let raised = 0.115
    /// The arm has to be this close to home before a disc can pass it.
    private static let clear = 9.0
    private var rpm: Double { isFast ? 45 : 100.0 / 3 }

    var seated: Disc? { discs.last { $0.phase != .leaving } }
    var track: PlayerDeck.Track { PlayerDeck.track(seated?.item ?? look.disc) }
    private var isChanging: Bool { discs.count != 1 || discs[0].phase != .seated }
    /// Height of the stylus above the surface it is over.
    var clearance: Double { max(0, gap.value) * Self.raised }

    // MARK: Moving

    func advance(to date: Date, isPlaying: Bool, progress: Double, level: Double, song: String?) {
        // Ignore time spent hidden or in the background.
        let seconds = min(1.0 / 15, max(0, date.timeIntervalSince(last ?? date)))
        last = date
        let progress = min(1, max(0, progress.isFinite ? progress : 0))
        guard isPlaced else { return place(isPlaying: isPlaying, progress: progress, song: song) }
        guard seconds > 0 else { return }
        time += seconds
        if isPlaying != wasPlaying { wake() }

        hear(isPlaying ? min(1, max(0, level)) : 0, seconds)
        follow(progress, isPlaying, seconds)
        change(song, seconds)
        turn(isPlaying, seconds)
        reach(progress, isPlaying, seconds)
        attend(isPlaying, seconds)
        wasPlaying = isPlaying
        rest(isPlaying)
    }

    /// Take a pose without moving, on first appearance.
    func place(isPlaying: Bool, progress: Double, song: String?) {
        let speed = isPlaying && !isCalm ? rpm * .pi / 30 : 0
        // A song that is only just starting gets its needle drop. One that is
        // already under way is simply playing.
        let begins = isPlaying && progress < 0.012 && !isCalm
        discs = [Disc(id: nextID, item: look.disc, song: song, speed: begins ? 0 : speed, reached: Spring(begins ? 1 : PlayerDeck.track(look.disc).groove(progress)), age: 10)]
        nextID += 1
        platterSpeed = begins ? 0 : speed
        let down = isPlaying && !begins
        swing.snap(to: begins ? 0 : track.swing(progress))
        gap.snap(to: down ? 0 : 1)
        parked.snap(to: begins ? 1 : 0)
        lid.snap(to: begins ? 0 : 1)
        pilot.snap(to: down ? 1 : 0)
        key.snap(to: down ? 1 : 0)
        fast.snap(to: isFast ? 1 : 0)
        knob.snap(to: volume)
        isTouching = down
        lastProgress = progress
        wasPlaying = isPlaying
        isPlaced = true
        isDone = false
    }

    /// Something is about to change. Ask for frames again.
    func wake() {
        idle = 0
        isAsleep = false
        isDone = false
        isEven = false
        publish()
    }

    /// Views read `isResting` while they are being updated, so change it just after.
    private func publish() {
        guard isResting != isDone || isSteady != isEven, !isPublishing else { return }
        isPublishing = true
        Task { @MainActor in
            isPublishing = false
            if isSteady != isEven { isSteady = isEven }
            guard isResting != isDone else { return }
            isResting = isDone
            last = nil
        }
    }

    /// Show this look. The first one is simply there. Any later one is put on by hand.
    func adopt(_ next: PlayerLook) {
        guard next != look else { return }
        if time < 0.05 { discs = discs.map { var d = $0; d.item = next.disc; return d } }
        look = next
    }

    /// After a while with nothing to play, the arm goes home and the lid comes down.
    func sleep() {
        guard !wasPlaying, !isAsleep else { return }
        wake()
        isAsleep = true
        lidChoice = nil
    }

    func toggleLid() {
        wake()
        lidChoice = lid.value < 0.5
    }

    /// The finger has the arm. It lifts, follows, and comes down where it is let go.
    func hold(at progress: Double) {
        wake()
        held = min(1, max(0, progress))
        promise = nil
    }

    func release() -> Double? {
        guard let held else { return nil }
        // Playback takes a moment to catch up. Don't swing back meanwhile.
        promise = (held, 1.2)
        self.held = nil
        return held
    }

    // MARK: Parts

    /// Pick the beat out of a loudness: a quick rise above what it has been lately.
    private func hear(_ level: Double, _ seconds: Double) {
        let level = isCalm ? 0 : level
        let rising = level > loud.value
        loud.move(to: level, response: rising ? 0.055 : 0.26, by: seconds)
        slowLevel += (level - slowLevel) * (1 - exp(-seconds / 0.45))
        sinceKick += seconds
        kick *= exp(-seconds / 0.15)
        let jump = level - slowLevel
        if jump > 0.1, rising, sinceKick > 0.17 {
            let strength = min(1, 0.35 + jump * 1.9)
            kick = max(kick, strength)
            kicks += 1
            sinceKick = 0
            if isTouching, let i = discs.firstIndex(where: { $0.phase == .seated }) { discs[i].wobble.push(strength * 9) }
        }
    }

    /// How long is left, from how fast the song is going by.
    private func follow(_ progress: Double, _ isPlaying: Bool, _ seconds: Double) {
        let step = progress - lastProgress
        lastProgress = progress
        if isPlaying, step >= 0, step < 0.02 { rate += (step / seconds - rate) * (1 - exp(-seconds / 1.5)) }
        if step < 0 || step >= 0.02 { coda = min(coda, 0.2) }
        let left = rate > 1e-5 ? (1 - progress) / rate : .infinity
        let target = progress > 0.5 && left < 7 ? 1 - max(0, left - 0.8) / 6.2 : 0
        coda += (target - coda) * (1 - exp(-seconds / (target > coda ? 0.5 : 0.2)))
        if let waiting = promise {
            let close = abs(progress - waiting.progress) < 0.02
            promise = close || waiting.left <= 0 ? nil : (waiting.progress, waiting.left - seconds)
        }
    }

    /// One record off, the next one on.
    private func change(_ song: String?, _ seconds: Double) {
        if let top = discs.lastIndex(where: { $0.phase != .leaving }) {
            let isNewSong = song != nil && discs[top].song != nil && discs[top].song != song
            if discs[top].song == nil { discs[top].song = song }
            if discs[top].item != look.disc || isNewSong {
                wake()
                if discs[top].item == look.disc, discs[top].phase == .arriving || isCalm {
                    // Still in the air, and any copy will do. Give it the new label.
                    discs[top].song = song ?? discs[top].song
                } else {
                    discs[top].phase = .leaving
                }
            }
        }
        // Judge the arm by where it is heading, not only by where it is.
        let canPass = max(swing.value, swing.value + swing.velocity * 0.12) < Self.clear && !isTouching && (lid.value > 0.75 || !hasLid)
        for i in discs.indices {
            discs[i].age += seconds
            switch discs[i].phase {
            case .leaving:
                if isCalm {
                    discs[i].opacity.move(to: 0, response: 0.35, by: seconds)
                } else if canPass || discs[i].height.value > 0.01 {
                    discs[i].height.move(to: 0.34, response: 0.36, by: seconds)
                    if discs[i].height.value > 0.08 { discs[i].slide.move(to: 1.06, response: 0.74, by: seconds) }
                }
            case .arriving:
                discs[i].opacity.move(to: 1, response: isCalm ? 0.35 : 0.13, by: seconds)
                guard !isCalm else {
                    discs[i].height.snap(to: 0)
                    discs[i].phase = .seated
                    discs[i].age = 0
                    continue
                }
                discs[i].height.move(to: -0.02, response: 0.60, damping: 0.88, by: seconds)
                if discs[i].height.value <= 0 {
                    let hit = min(1, max(0, -discs[i].height.velocity) / 3)
                    discs[i].height.snap(to: 0)
                    discs[i].phase = .seated
                    discs[i].age = 0
                    discs[i].wobble.push(hit * 14)
                    jolt.push(-hit * 0.5)
                }
            case .seated:
                discs[i].opacity.move(to: 1, response: 0.3, by: seconds)
            }
            discs[i].wobble.move(to: 0, response: 0.21, damping: 0.16, by: seconds)
        }
        discs.removeAll { $0.phase == .leaving && ($0.slide.value > 0.97 || $0.opacity.value < 0.004) }
        // The next one comes in from above as the last one slips away beneath it.
        let isClear = discs.allSatisfy { $0.phase == .leaving && ($0.slide.value > 0.20 || (isCalm && $0.opacity.value < 0.6)) }
        if isClear {
            nextID += 1
            if isOnlyOne { discs.removeAll { $0.item == look.disc } }
            var next = Disc(id: nextID, item: look.disc, song: song, phase: .arriving)
            next.height = Spring(isCalm ? 0 : 1.45)
            next.opacity = Spring(0)
            next.speed = platterSpeed * 0.25
            discs.append(next)
        }
        jolt.move(to: 0, response: 0.12, damping: 0.28, by: seconds)
    }

    /// The motor has a limit, and a heavy platter takes its time to stop.
    private func turn(_ isPlaying: Bool, _ seconds: Double) {
        let isOn = isPlaying && !isCalm
        let target = isOn ? rpm * .pi / 30 : 0
        let away = target - platterSpeed
        let pull = isOn ? min(7.5, abs(away) * 9) : min(4.2, abs(away) * 3.4 + 0.25)
        let step = min(abs(away), pull * seconds)
        platterSpeed += away < 0 ? -step : step
        platterAngle = (platterAngle + platterSpeed * seconds).truncatingRemainder(dividingBy: 2 * .pi)
        for i in discs.indices {
            // A disc rides the platter once it is down. Until the mat grips, it slips.
            let grip = discs[i].phase == .seated ? 14.0 : 0
            if discs[i].phase == .seated, discs[i].age > 0.6 {
                discs[i].speed = platterSpeed
            } else {
                let drag = discs[i].phase == .leaving && discs[i].height.value > 0.01 ? 2.2 : 0.4
                discs[i].speed += (platterSpeed - discs[i].speed) * (1 - exp(-grip * seconds))
                discs[i].speed *= exp(-(grip > 0 ? 0 : drag) * seconds)
            }
            discs[i].angle = (discs[i].angle + discs[i].speed * seconds).truncatingRemainder(dividingBy: 2 * .pi)
        }
    }

    /// Lift, travel, land. In that order, whatever is asked and whenever.
    private func reach(_ progress: Double, _ isPlaying: Bool, _ seconds: Double) {
        // Even a finger has to wait while a record is in the air.
        let goesHome = isChanging || (held == nil && isAsleep)
        // With the next record nearly down, wait just clear of its edge.
        let isNearly = discs.contains { $0.phase == .arriving && $0.height.value < 0.34 } && !discs.contains { $0.phase == .leaving && $0.slide.value < 0.5 }
        let goal = goesHome ? (isNearly && isPlaying ? 7.5 : 0) : track.swing(held ?? promise?.progress ?? progress)
        let off = abs(goal - swing.value)
        let isStill = abs(swing.velocity) < 5
        let wantsDown = isPlaying && !isChanging && held == nil && !isAsleep && platterSpeed > 0.5 * rpm * .pi / 30
            && off < (isTouching ? 1.1 : 0.22) && (isTouching || isStill)

        if isCalm {
            swing.move(to: goal, response: 0.5, by: seconds)
            gap.move(to: isPlaying && !isChanging && held == nil ? 0 : 0.6, response: 0.4, by: seconds)
            parked.move(to: goesHome && isAsleep ? 1 : 0, response: 0.4, by: seconds)
            isTouching = gap.value < 0.02
            return
        }

        // Up quickly, down slowly, as a damped lift does.
        gap.move(to: wantsDown ? -0.04 : 1, response: wantsDown ? 0.36 : 0.21, damping: wantsDown ? 1 : 0.82, by: seconds)
        if wantsDown, gap.value <= 0 {
            if !isTouching {
                isTouching = true
                landings += 1
                sinceLanding = 0
                let hit = min(1, -gap.velocity / 4)
                if let i = discs.indices.last { discs[i].wobble.push(3 + hit * 4) }
            }
            gap.snap(to: 0)
        } else if isTouching, !wantsDown {
            isTouching = false
            sinceLift = 0
            if let disc = discs.last(where: { $0.phase != .arriving }) {
                let r = PlayerDeck.radius(swing: swing.value), at = PlayerDeck.stylus(swing: swing.value, pitch: 0)
                let angle = atan2(at.y, at.x) + disc.angle
                touch = Touch(disc: disc.id, radius: r, angle: angle, height: relief.height(radius: r, angle: angle))
            }
        }
        // Whatever stretched between them lets go once the arm is well away.
        if touch?.snapped == -1, sinceLift > 1.3 || abs(PlayerDeck.radius(swing: swing.value) - (touch?.radius ?? 0)) > 0.46 { touch?.snapped = sinceLift }
        sinceLanding += seconds
        sinceLift += seconds

        let isUp = gap.value > 0.5 && parked.value < 0.35
        if isTouching {
            // The groove pulls the arm along.
            swing.move(to: goal, response: 0.5, by: seconds)
            if let i = discs.indices.last { discs[i].reached.move(to: PlayerDeck.radius(swing: swing.value), response: 0.3, by: seconds) }
        } else if isUp || off < 0.05 {
            let isHeld = held != nil && !goesHome
            swing.move(to: goal, response: isHeld ? 0.13 : goesHome ? 0.38 : 0.42, damping: isHeld ? 1 : 0.94, by: seconds)
        } else {
            swing.move(to: swing.value, response: 0.12, by: seconds)
        }
        // Lie down only when a disc isn't about to land, or the arm would dip on every song.
        let liesDown = goesHome && isAsleep && abs(swing.value) < 0.5
        parked.move(to: liesDown ? 1 : 0, response: liesDown ? 0.55 : 0.24, by: seconds)
    }

    /// The lid, the lamp and the controls.
    private func attend(_ isPlaying: Bool, _ seconds: Double) {
        // Whatever was chosen, a record can't pass through a closed lid.
        let isOpen = isChanging || (lidChoice ?? !isAsleep)
        lid.move(to: isOpen ? 1 : 0, response: isCalm ? 0.3 : isOpen ? 0.72 : 0.95, damping: isOpen ? 0.86 : 1, by: seconds)
        pilot.move(to: isAsleep ? 0 : 1, response: isAsleep ? 0.5 : 0.22, by: seconds)
        key.move(to: isKeyDown ? 1.7 : isPlaying ? 1 : 0, response: isKeyDown ? 0.10 : 0.24, damping: 0.62, by: seconds)
        fast.move(to: isFast ? 1 : 0, response: 0.16, damping: 0.8, by: seconds)
        knob.move(to: volume, response: 0.16, damping: 0.9, by: seconds)
    }

    private func rest(_ isPlaying: Bool) {
        idle += 1.0 / 60
        isEven = isTouching && isPlaying && idle > 1 && lid.isStill && key.isStill && fast.isStill && knob.isStill && sinceLanding > 1 && held == nil
        let parts = [swing, gap, parked, lid, pilot, key, fast, knob, jolt, loud]
        let isStill = parts.allSatisfy(\.isStill) && discs.count == 1 && discs[0].phase == .seated
            && discs[0].wobble.isStill && discs[0].opacity.isStill && held == nil && promise == nil
            && platterSpeed == 0 && kick < 0.002 && sinceLift > 2.5
        // With Reduce Motion a playing record needs no frames either. The host moves the arm now and then.
        isDone = isStill && (!isPlaying || isCalm)
        publish()
    }

    /// On the shelf there is one of each disc, so one on its way back turns round instead of being doubled.
    @ObservationIgnored var isOnlyOne = false
    /// Set by the stage when a shallow frame leaves no room for the lid.
    @ObservationIgnored var hasLid = true
}

// MARK: - Spring

extension PlayerMotion {
    struct Spring: Equatable, Sendable {
        private(set) var value: Double
        private(set) var velocity = 0.0
        private var target: Double

        init(_ value: Double) { self.value = value; target = value }

        var isStill: Bool { abs(value - target) < 0.0015 && abs(velocity) < 0.004 }

        /// `response` is the time to get there. A `damping` of 1 never overshoots.
        mutating func move(to target: Double, response: Double, damping: Double = 1, by seconds: Double) {
            self.target = target
            let stiffness = pow(2 * .pi / response, 2), friction = 4 * .pi * damping / response
            // Small steps stay stable after a dropped frame.
            let count = max(1, Int((seconds * 480).rounded(.up)))
            let step = seconds / Double(count)
            for _ in 0..<count {
                velocity += (stiffness * (target - value) - friction * velocity) * step
                value += velocity * step
            }
            if isStill { value = target; velocity = 0 }
        }

        mutating func snap(to target: Double) { value = target; self.target = target; velocity = 0 }
        mutating func push(_ speed: Double) { velocity += speed }
        /// Follow a finger, and remember how fast it was going.
        mutating func drag(to target: Double, by seconds: Double) {
            if seconds > 0 { velocity += ((target - value) / seconds - velocity) * min(1, seconds / 0.045) }
            value = target
            self.target = target
        }

        static func ease(_ x: Double) -> Double {
            let t = min(1, max(0, x))
            return t * t * (3 - 2 * t)
        }
    }
}

// MARK: - Relief

/// Height of a disc's surface around the turn, for the arm to follow. A flat disc has no table.
struct PlayerRelief: Sendable {
    static let rings = 32, steps = 256
    let base: Double
    let table: [Float]

    /// `angle` is measured on the disc, counterclockwise from its own x axis.
    func height(radius: Double, angle: Double) -> Double {
        guard table.count == Self.rings * Self.steps else { return base }
        let r = min(max((radius - 0.40) / 0.60, 0), 1) * Double(Self.rings - 1)
        var a = (angle / (2 * .pi)).truncatingRemainder(dividingBy: 1)
        if a < 0 { a += 1 }
        a *= Double(Self.steps)
        let r0 = min(Int(r), Self.rings - 2), a0 = Int(a) % Self.steps, a1 = (a0 + 1) % Self.steps
        let fr = Float(r - Double(r0)), fa = Float(a - a.rounded(.down))
        func at(_ i: Int, _ j: Int) -> Float { table[i * Self.steps + j] }
        let near = at(r0, a0) * (1 - fa) + at(r0, a1) * fa, far = at(r0 + 1, a0) * (1 - fa) + at(r0 + 1, a1) * fa
        return Double(near * (1 - fr) + far * fr)
    }
}

// MARK: - Geometry

/// The few measurements the arm needs. assets/player/deck.py is where they are
/// decided, and the player's file carries a copy that the renderer checks.
enum PlayerDeck {
    static let pivot = SIMD3<Double>(1.21, 0.70, 0.652)
    static let reach = 1.250, drop = 0.105
    static let deck = 0.390, mat = 0.494
    static let row = -0.815, speed = 0.97, volume = 1.21, start = 1.45, lamp = 0.73
    static let hinge = SIMD3<Double>(0, 1.050, 0.402)

    /// The band a disc is played over. Most run nearly to the label. The garden stops short of its stones.
    struct Track: Equatable, Sendable {
        var outer = 0.945, inner = 0.465
        func groove(_ progress: Double) -> Double { outer + (inner - outer) * progress }
        func swing(_ progress: Double) -> Double { PlayerDeck.swing(radius: groove(progress)) }
        func progress(swing: Double) -> Double { (outer - PlayerDeck.radius(swing: swing)) / (outer - inner) }
    }

    static func track(_ disc: PlayerItem.ID) -> Track {
        switch disc {
        case "raked": Track(outer: 0.925, inner: 0.632)
        case "deep-end": Track(outer: 0.925, inner: 0.470)
        default: Track()
        }
    }

    /// Degrees from home that put the stylus on a groove.
    static func swing(radius: Double) -> Double {
        let d = hypot(pivot.x, pivot.y)
        let c = (d * d + reach * reach - radius * radius) / (2 * d * reach)
        return (atan2(pivot.x, pivot.y) - acos(min(1, max(-1, c)))) * 180 / .pi
    }

    /// The groove under the stylus for a swing, and the other way round for a finger.
    static func radius(swing: Double) -> Double {
        let d = hypot(pivot.x, pivot.y)
        let a = atan2(pivot.x, pivot.y) - swing * .pi / 180
        return sqrt(max(0, d * d + reach * reach - 2 * d * reach * cos(a)))
    }

    /// Radians the arm dips to put the stylus `height` above the mat.
    static func pitch(height: Double) -> Double {
        let want = (pivot.z - mat - height) / hypot(reach, drop)
        return asin(min(1, max(-1, want))) - asin(drop / hypot(reach, drop))
    }

    /// Lying in its clip.
    static let restPitch = 0.0902

    static func stylus(swing: Double, pitch: Double) -> SIMD3<Double> {
        let a = swing * .pi / 180
        let out = reach * cos(pitch) - drop * sin(pitch)
        return SIMD3(pivot.x - sin(a) * out, pivot.y - cos(a) * out, pivot.z - reach * sin(pitch) - drop * cos(pitch))
    }
}
