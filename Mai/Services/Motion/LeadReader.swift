import simd

/// Something a person keeps doing that Mai can join in with.
struct DanceLead: Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        /// An arm going around over the head, gliding along the floor, right-angled arms.
        case circle, slide, robot
        /// A flat hand on a record, a wave through both arms, hips on their own.
        case scratch, armWave, hips
        case kicks, bow, openTurn
        /// Hair flying, a finger to the ceiling, one hand at the ear and one out, elbows like wings.
        case headbang, point, sprinkler, chicken
    }
    var kind: Kind
    /// Times a second, where it repeats at all.
    var pace: Float = 0
    var side: Float = 1
    /// High kicks rather than low ones.
    var isBig = false
}

/// Reads what somebody is leading from joints that have been smoothed already. Every length is in torsos.
struct LeadReader: Sendable {
    private(set) var lead: DanceLead?
    private var candidate: DanceLead.Kind?, since = 0.0, last = -10.0
    /// What the left and the right arm have been doing.
    private var left = ArmMemory(), right = ArmMemory()
    private var hips = Swing(least: 0.26), nods = Swing(least: 0.17), elbows = Swing(least: 0.16)
    private var travel = Travel(), kicks = Kicks(), points = [(time: Double, side: Float)](), raised: Float = 0, sway: Float = 0, open = -10.0, turned = -10.0

    /// A hand that goes round and round isn't waving.
    var isCircling: Bool { left.circle.hasBegun || right.circle.hasBegun }

    /// How long somebody has to do it before Mai is sure. What repeats has proven itself by then.
    private static func patience(_ kind: DanceLead.Kind) -> Double {
        switch kind {
        case .robot: 0.38
        case .bow: 0.20
        case .sprinkler: 0.28
        case .chicken: 0.3
        case .openTurn: 0.12
        default: 0
        }
    }

    mutating func advance(_ body: BodyPose, torso: Float, twist: Float, isAway: Bool, crouch: Float, speed: Float, core: Float, time: Double, dt: Float) {
        let found = read(body, torso: torso, twist: twist, isAway: isAway, crouch: crouch, speed: speed, core: core, time: time, dt: dt)
        if let found {
            if candidate != found.kind { (candidate, since) = (found.kind, time) }
            if lead?.kind == found.kind || (lead == nil || time - last > 0.3) && time - since >= Self.patience(found.kind) {
                last = time
                lead = found
            }
        } else if time - last > 0.12 {
            candidate = nil
        }
        // A missing picture or a short breath isn't the end of it.
        if lead != nil, time - last > 0.35 { lead = nil }
    }

    private mutating func read(_ body: BodyPose, torso: Float, twist: Float, isAway: Bool, crouch: Float, speed: Float, core: Float, time: Double, dt: Float) -> DanceLead? {
        func at(_ joint: BodyPose.Joint) -> SIMD2<Float>? { body.sees(joint) ? body.point(joint) / torso : nil }
        guard let neck = at(.neck), let root = at(.root) else { return nil }
        let leftArm = BodyArm(body, side: -1, torso: torso), rightArm = BodyArm(body, side: 1, torso: torso)
        let arms = [leftArm, rightArm].compactMap { $0 }
        let ankles = [at(.leftAnkle), at(.rightAnkle)], head = at(.head)
        let isFacing = twist < 0.45
        // With one arm to go by, the rest of them has to be calmer than in a dance.
        sway += (core - sway) * (1 - exp(-dt * 2.5))
        let isSteady = arms.count == 2 || sway < 0.7

        // Everything that needs a memory gets fed first, whichever of them wins.
        // Somebody with their back to the camera has their arms swapped.
        let way: Float = isAway ? -1 : 1
        left.advance(leftArm, way: way, time: time)
        right.advance(rightArm, way: way, time: time)
        // Hips that move under still shoulders. Swaying takes both along.
        hips.advance(isFacing ? root.x - neck.x : nil, time: time)
        nods.advance(head.map { $0.y - neck.y }, time: time)
        elbows.advance(arms.isEmpty ? nil : arms.reduce(0) { $0 + $1.elbow.y - $1.shoulder.y } / Float(arms.count), time: time)
        travel.advance(root, left: ankles[0], right: ankles[1], time: time)
        kicks.advance(ankles[0], ankles[1], root: root, time: time)

        if !arms.isEmpty, isFacing || isAway, arms.allSatisfy({ $0.isOut(within: 0.45, way: way) }) { open = time }
        if twist > 0.5 || isAway { turned = time }

        // One hand at the ear, the other one watering the garden.
        if let head, let hose = arms.first(where: { $0.isOut(within: 0.45, way: way) }), let ear = arms.first(where: { $0.side != hose.side }),
           simd_distance(ear.wrist, head) < 0.45, ear.elbow.y > ear.shoulder.y - 0.35 { return DanceLead(kind: .sprinkler, side: hose.side) }

        // Both arms spinning together (propeller / chest roll / windmill), or one arm circling while the other rests.
        if isFacing, left.circle.isPropelling && right.circle.isPropelling {
            let pace = (left.circle.pace + right.circle.pace) / 2
            return DanceLead(kind: .circle, pace: pace, side: right.circle.radius >= left.circle.radius ? 1 : -1)
        }
        func isResting(_ arm: BodyArm?, _ circle: Circle, next to: Circle) -> Bool { circle.radius < to.radius * 0.45 && (arm.map { $0.wrist.y < $0.shoulder.y + 0.1 } ?? true) }
        if let (circle, side) = left.circle.isTurning && isResting(rightArm, right.circle, next: left.circle) ? (left.circle, Float(-1))
            : right.circle.isTurning && isResting(leftArm, left.circle, next: right.circle) ? (right.circle, 1) : nil, isSteady {
            return DanceLead(kind: .circle, pace: circle.pace, side: side)
        }

        // The head goes down in front of them. Shoulders stay as wide as they were, whatever the distance.
        if let head, let l = at(.leftShoulder), let r = at(.rightShoulder), r.x - l.x > 0.3, head.y - root.y < 1.15 * (r.x - l.x), isFacing { return DanceLead(kind: .bow) }

        // Hands in the armpits, elbows out, up and down together.
        if !arms.isEmpty, arms.allSatisfy({ abs($0.wrist.x - $0.shoulder.x) < 0.38 && abs($0.wrist.y - $0.shoulder.y + 0.15) < 0.36 && ($0.elbow.x - $0.shoulder.x) * $0.side > 0.10 }), elbows.isSwinging(2), isFacing, left.hand.recent() + right.hand.recent() < 2 {
            return DanceLead(kind: .chicken, pace: elbows.pace)
        }

        // Upper arm level, forearm straight up or down, and hardly moving. Dancers with their hands
        // in the air look like that for a moment, a robot for longer.
        let squares = arms.filter { a in
            let upper = a.elbow - a.shoulder, lower = a.wrist - a.elbow, long = simd_length(lower)
            return simd_length(upper) > 0.28 && long > 0.28 && abs(upper.y) < 0.24 && upper.x * a.side > 0.2 && abs(lower.x) < 0.38 * long
        }
        if squares.count == 2 || squares.count == 1 && arms.count == 1, isFacing, speed < 1.0 { return DanceLead(kind: .robot, side: squares[0].wrist.y > squares[0].elbow.y ? squares[0].side : -squares[0].side) }

        // Open arms and an unhurried turn, all the way around.
        if time - open < 0.7, time - turned < 0.8 { return DanceLead(kind: .openTurn) }

        // A wave runs through arms that are held out. One is enough.
        let rolling = arms.filter { $0.isOut(within: 0.6, way: way) }, waving = left.wave.isSwinging(2) ? left.wave : right.wave
        if let first = rolling.first, rolling.count == arms.count, waving.isSwinging(2) { return DanceLead(kind: .armWave, pace: waving.pace, side: first.side) }

        if let kick = kicks.lead { return kick }

        // One arm all the way up and out, the other one down. Then the other way round.
        let up = arms.first { $0.wrist.y - $0.shoulder.y > (arms.count == 1 ? 0.8 : 0.62) && ($0.wrist.x - $0.shoulder.x) * $0.side > 0.08 && $0.elbow.y - $0.shoulder.y > 0.2 }
        if let up, raised != up.side, isSteady, arms.allSatisfy({ $0.side == up.side || $0.wrist.y < $0.shoulder.y - 0.35 }) {
            raised = up.side
            points.append((time, up.side))
        } else if up == nil, arms.allSatisfy({ $0.wrist.y < $0.shoulder.y }) { raised = 0 }
        points.removeAll { time - $0.time > 2.6 }
        if points.count >= 2, let point = points.last, time - point.time < 1.15 { return DanceLead(kind: .point, pace: 1 / Float(max(0.3, point.time - points[points.count - 2].time)) / 2, side: point.side) }

        // One hand on the record, close to the body, the rest of them listening.
        for a in arms {
            let (own, other) = a.side < 0 ? (left, right) : (right, left), hand = own.hand
            if hand.isSwinging(3), hand.pace > 1.1, hand.size < 0.75, isSteady, other.hand.recent(1.3) < 2, own.roll.recent(1.3) < 2,
               a.wrist.y > root.y + 0.14, a.wrist.y < a.shoulder.y - 0.08, abs(a.wrist.x - neck.x) < 0.68, isFacing {
                return DanceLead(kind: .scratch, pace: hand.pace, side: a.side)
            }
        }

        if let slide = travel.slide { return DanceLead(kind: .slide, side: slide) }
        if nods.isSwinging(3), nods.pace > 0.8, crouch < 0.5 { return DanceLead(kind: .headbang, pace: nods.pace) }
        if hips.isSwinging(3), hips.pace > 0.4 { return DanceLead(kind: .hips, pace: hips.pace) }
        return nil
    }
}

/// What one hand has lately been doing around its shoulder.
private struct ArmMemory: Sendable {
    private(set) var circle = Circle()
    /// From side to side, up and down, and up and down while the arm is held out.
    private(set) var hand = Swing(least: 0.09), roll = Swing(least: 0.13), wave = Swing(least: 0.20)

    mutating func advance(_ arm: BodyArm?, way: Float, time: Double) {
        let wrist = arm.map { $0.wrist - $0.shoulder }
        circle.advance(wrist, time: time)
        hand.advance(wrist?.x, time: time)
        roll.advance(wrist?.y, time: time)
        guard let arm, let wrist else { return }
        // What a raised hand does has nothing to do with a record.
        if arm.wrist.y > arm.shoulder.y { hand = Swing(least: 0.09) }
        if arm.isOut(within: 0.6, way: way) { wave.advance(wrist.y, time: time) } else { wave = Swing(least: 0.20) }
    }
}

/// Something that goes back and forth. It counts the turning points and forgets old ones.
private struct Swing: Sendable {
    /// Anything smaller is a tremble.
    var least: Float
    private var edge: Float?, heading: Float = 0, turns = [(time: Double, at: Float)](), now = 0.0

    init(least: Float) { self.least = least }

    /// Turning points in the last moments only.
    func recent(_ seconds: Double = 0.8) -> Int { turns.count { now - $0.time < seconds } }
    /// Full cycles a second.
    var pace: Float { turns.count < 2 ? 0 : Float(Double(turns.count - 1) / max(0.05, turns.last!.time - turns[0].time)) / 2 }
    var size: Float { zip(turns, turns.dropFirst()).map { abs($0.at - $1.at) }.max() ?? 0 }

    /// Still at it, after so many turning points.
    func isSwinging(_ least: Int) -> Bool {
        guard turns.count >= least, let last = turns.last else { return false }
        return now - last.time < min(0.9, 0.75 / Double(max(0.4, pace)) + 0.12)
    }

    mutating func advance(_ value: Float?, time: Double) {
        now = time
        turns.removeAll { time - $0.time > 1.9 }
        guard let value else { return }
        guard let edge else { self.edge = value; return }
        if heading == 0 {
            // It starts from the middle.
            if abs(value - edge) > least / 2 { heading = value > edge ? 1 : -1; self.edge = value }
        } else if (value - edge) * heading > 0 {
            self.edge = value
        } else if abs(value - edge) > least {
            turns.append((time, edge))
            heading = -heading
            self.edge = value
        }
    }
}

/// A hand going around, always the same way. It looks back over the last second or so.
private struct Circle: Sendable {
    private(set) var pace: Float = 0, radius: Float = 0, turned: Float = 0
    private(set) var isTurning = false, isPropelling = false, hasBegun = false
    private var path = [(time: Double, at: SIMD2<Float>)]()

    mutating func advance(_ hand: SIMD2<Float>?, time: Double) {
        if let hand { path.append((time, hand)) }
        path.removeAll { time - $0.time > 1.3 }
        (isTurning, isPropelling, hasBegun, radius, turned, pace) = (false, false, false, 0, 0, 0)
        guard path.count >= 6 else { return }
        // A quick circle shows in a short stretch, a slow one needs all of it.
        for window in [0.62, 0.9, 1.3] {
            let points = path.filter { time - $0.time <= window }
            guard points.count >= 6, points[points.count - 1].time - points[0].time > window * 0.8 else { continue }
            let middle = points.reduce(SIMD2<Float>.zero) { $0 + $1.at } / Float(points.count)
            let spread = points.reduce(SIMD2<Float>.zero) { $0 + ($1.at - middle) * ($1.at - middle) } / Float(points.count)
            let size = SIMD2((2 * spread.x).squareRoot(), (2 * spread.y).squareRoot())
            if window < 1 || radius == 0 { radius = max(radius, size.max()) }
            // From the front, a ring above the head looks flat. Anything flatter is a wave.
            guard size.min() > 0.25 * size.max(), size.max() > 0.16 else { continue }
            var turned: Float = 0, all: Float = 0, minR: Float = .greatestFiniteMagnitude
            for (a, b) in zip(points, points.dropFirst()) {
                let p = (a.at - middle) / size, q = (b.at - middle) / size
                minR = min(minR, simd_length(p))
                let step = atan2(p.x * q.y - p.y * q.x, simd_dot(p, q)) / (2 * .pi)
                turned += step
                all += abs(step)
            }
            guard abs(turned) > 0.4, abs(turned) > all * 0.8 else { continue }
            let speed = abs(turned) / Float(points[points.count - 1].time - points[0].time)
            hasBegun = true
            // Two-arm propeller / chest roll / windmill: sustained smooth circle over >= 0.9s so ordinary dancing bounces never false-trigger.
            if window >= 0.9, size.min() > 0.30 * size.max(), size.min() > 0.095,
               abs(turned) > 0.80, abs(turned) > all * 0.90, minR > 0.45, speed > 0.55, middle.y > -0.32 {
                isPropelling = true
                if abs(turned) > self.turned {
                    self.turned = abs(turned)
                    pace = speed
                }
            }
            // One-arm lasso above the head, big circle, or clean chest/shoulder-height propeller.
            let isHighOrBig = (middle.y > 0.5 || size.min() > 0.6) && abs(turned) > 0.72 && size.max() > 0.24
            let isChestPropeller = middle.y > -0.25 && size.min() > 0.35 * size.max() && size.max() > 0.20 && abs(turned) > 0.78 && abs(turned) > all * 0.88 && minR > 0.45 && speed > 0.55
            if speed > 0.5, isHighOrBig || isChestPropeller {
                pace = speed
                self.turned = max(self.turned, abs(turned))
                isTurning = true
                if window >= 0.9 { return }
            }
        }
    }
}

/// Going sideways without taking a step.
private struct Travel: Sendable {
    private struct Sample: Sendable {
        var time: Double
        var x: Float
        var y: Float
        var foot: Float
        var low: Float?
    }
    private var path = [Sample]()
    private var lastAnkle: (left: SIMD2<Float>?, right: SIMD2<Float>?) = (nil, nil)
    private var lastBoth = -10.0, lastAny = -10.0

    mutating func advance(_ root: SIMD2<Float>, left: SIMD2<Float>?, right: SIMD2<Float>?, time: Double) {
        let footX: Float
        var low: Float? = nil
        if let left, let right {
            footX = (left.x + right.x) / 2
            low = min(left.y, right.y)
            lastAnkle = (left, right)
            lastBoth = time
            lastAny = time
        } else if let only = left ?? right, time - lastBoth <= 0.40 {
            // Brief single-ankle occlusion (common when turned sideways in a moonwalk).
            let dx = root.x - (path.last?.x ?? root.x)
            if left != nil, let prevR = lastAnkle.right {
                let estR = prevR.x + dx
                footX = (only.x + estR) / 2
                lastAnkle = (only, SIMD2(estR, prevR.y))
            } else if right != nil, let prevL = lastAnkle.left {
                let estL = prevL.x + dx
                footX = (estL + only.x) / 2
                lastAnkle = (SIMD2(estL, prevL.y), only)
            } else {
                footX = only.x
            }
            if let prevLow = path.last(where: { $0.low != nil })?.low, only.y <= prevLow + 0.06 {
                low = only.y
            }
            lastAny = time
        } else {
            if time - lastAny > 0.25 {
                path = []
                lastAnkle = (nil, nil)
            }
            path.removeAll { time - $0.time > 0.75 }
            return
        }
        path.append(Sample(time: time, x: root.x, y: root.y, foot: footX, low: low))
        path.removeAll { time - $0.time > 0.75 }
    }

    var slide: Float? {
        guard path.count >= 6, let first = path.first, let last = path.last, last.time - first.time >= 0.50 else { return nil }
        let lows = path.compactMap(\.low)
        guard lows.count >= 3, let minLow = lows.min(), let maxLow = lows.max() else { return nil }
        let way = last.x - first.x, middle = path[path.count / 2].x
        let ys = path.map(\.y)
        let bob = (ys.max() ?? 0) - (ys.min() ?? 0)
        // Planted foot stays on the floor (the other heel may pop in a moonwalk), hips glide smoothly without bouncing.
        let floorShift = maxLow - minLow
        guard abs(way) > 0.36, abs(way) < 2.4,
              (last.foot - first.foot) / way > 0.50,
              floorShift < 0.13,
              bob < 0.12,
              (middle - first.x) / way > 0.18, (middle - first.x) / way < 0.82 else { return nil }
        return way > 0 ? 1 : -1
    }
}

/// Feet well off the floor, one after the other.
private struct Kicks: Sendable {
    private(set) var lead: DanceLead?
    private var up: Float = 0, kicks = [(time: Double, side: Float, isHigh: Bool)]()

    mutating func advance(_ left: SIMD2<Float>?, _ right: SIMD2<Float>?, root: SIMD2<Float>, time: Double) {
        kicks.removeAll { time - $0.time > 2.2 }
        if kicks.isEmpty { up = 0 }
        guard let left, let right else { lead = nil; return }
        let gap = left.y - right.y, height = abs(gap), out = gap > 0 ? abs(left.x - root.x) : abs(right.x - root.x)
        // Out to the side or high. Knees that only come up belong to running.
        if up == 0, height > 0.34, out > 0.32 || height > 0.7 {
            up = gap > 0 ? -1 : 1
            kicks.append((time, up, false))
        } else if up != 0, height < 0.18 { up = 0 }
        if up != 0, height > 0.95 { kicks[kicks.count - 1].isHigh = true }
        if kicks.count >= 2, let last = kicks.last, time - last.time < 1.1 {
            lead = DanceLead(kind: .kicks, pace: 1 / Float(max(0.25, last.time - kicks[kicks.count - 2].time)), side: last.side, isBig: last.isHigh || kicks[kicks.count - 2].isHigh)
        } else { lead = nil }
    }
}
