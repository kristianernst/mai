import simd

/// The person's share of the light: trails on their hands, and rings where they land.
/// It knows the joints of the last half second and forgets them again.
struct DancerLight: Sendable {
    enum Event: Equatable, Sendable { case land(Float), clap(SIMD2<Float>, Float), cheer }

    private(set) var hands = (HandTrail(), HandTrail())
    private(set) var body: BodyPose?
    private var seen = 0.0, torso: Float = 0.2
    private var ground: Float?, height: Float = 0, peak: Float = 0
    private var apart: Float = 0, clapped = -1.0, isUp = false

    /// Once for every picture somebody has looked at. Tells what became clear in it.
    mutating func see(_ pose: BodyPose?, at time: Double) -> [Event] {
        guard time > seen else { return [] }
        let dt = Float(min(0.2, time - seen))
        seen = time
        body = pose
        guard let pose else {
            (ground, peak, isUp) = (nil, 0, false)
            hands.0.see(nil, at: time); hands.1.see(nil, at: time)
            return []
        }
        if let length = pose.torso { torso += (length - torso) * 0.2 }
        hands.0.see(pose.sees(.leftWrist) ? Self.palm(pose, .leftElbow, .leftWrist) : nil, at: time)
        hands.1.see(pose.sees(.rightWrist) ? Self.palm(pose, .rightElbow, .rightWrist) : nil, at: time)
        var events = [Event]()

        // Both feet off the floor, and back. The lower one decides.
        if pose.sees(.leftAnkle, .rightAnkle) {
            let foot = min(pose[.leftAnkle].y, pose[.rightAnkle].y)
            let floor = ground.map { foot < $0 ? $0 + (foot - $0) * min(1, dt * 14) : $0 + (foot - $0) * dt * 0.5 } ?? foot
            ground = floor
            height = (foot - floor) / torso
            peak = max(peak, height)
            if peak > 0.17, height < 0.06 {
                events.append(.land(min(1, 0.35 + peak * 1.3)))
                peak = 0
            } else if height < 0.05 { peak = 0 }
        }
        if pose.sees(.leftWrist, .rightWrist) {
            let left = pose.point(.leftWrist), right = pose.point(.rightWrist), gap = simd_distance(left, right) / torso
            let speed = (apart - gap) / max(0.01, dt)
            if gap < 0.42, speed > 2.2, time - clapped > 0.24 {
                events.append(.clap((left + right) / 2, min(1, speed / 7)))
                clapped = time
            }
            apart = gap
            let head = pose.sees(.head) ? pose[.head].y : pose[.neck].y + 0.3 * torso
            let both = min(left.y, right.y) > head
            if both, !isUp { events.append(.cheer) }
            isUp = both || isUp && min(left.y, right.y) > pose[.neck].y
        }
        return events
    }

    /// A bit past the wrist, where the hand is.
    private static func palm(_ pose: BodyPose, _ elbow: BodyPose.Joint, _ wrist: BodyPose.Joint) -> SIMD2<Float> {
        let w = pose.point(wrist)
        guard pose.sees(elbow) else { return w }
        return w + (w - pose.point(elbow)) * 0.28
    }

    /// Neck to hips first, then both legs. Whatever is behind them stays behind them.
    var limbs: [SIMD4<Float>] {
        guard let body, body.sees(.neck, .root) else { return [] }
        func limb(_ a: BodyPose.Joint, _ b: BodyPose.Joint) -> SIMD4<Float> {
            guard body.sees(a, b) else { return SIMD4(-9, -9, -9, -9) }
            return SIMD4(body[a].x, body[a].y, body[b].x, body[b].y)
        }
        return [limb(.neck, .root), limb(.leftHip, .leftKnee), limb(.leftKnee, .leftAnkle), limb(.rightHip, .rightKnee), limb(.rightKnee, .rightAnkle), limb(.leftHip, .rightHip)]
    }
    var thickness: Float { torso * 0.16 }
}

/// The path of one hand. It's worked out for the moment the picture on screen was taken,
/// a little ahead of the last joints, so the light sits on the hand and not behind it.
struct HandTrail: Equatable, Sendable {
    private struct Spot: Equatable { var at: SIMD2<Float>, time: Double }
    private var spots = [Spot]()
    static let lasts = 0.46, count = 28
    /// How far into the future to trust a hand.
    static let furthest = 0.05

    mutating func see(_ hand: SIMD2<Float>?, at time: Double) {
        spots.removeAll { time - $0.time > Self.lasts + 0.2 }
        guard let hand else { return }
        // A joint that turns up somewhere else entirely was a mistake.
        if let last = spots.last, simd_distance(last.at, hand) > 0.28 { spots = [] }
        spots.append(Spot(at: hand, time: time))
    }

    func position(at time: Double) -> SIMD2<Float>? {
        guard let first = spots.first, let last = spots.last else { return nil }
        if time >= last.time {
            guard time - last.time < 0.16 else { return nil }
            guard spots.count > 1 else { return last.at }
            let before = spots[spots.count - 2], t = Float(min(Self.furthest, time - last.time))
            let v = (last.at - before.at) / Float(max(0.01, last.time - before.time))
            guard spots.count > 2 else { return last.at + v * t }
            // Slow down with the hand. Going round a corner, it doesn't fly on.
            let earlier = spots[spots.count - 3], u = (before.at - earlier.at) / Float(max(0.01, before.time - earlier.time))
            let a = simd_clamp((v - u) / Float(max(0.01, last.time - before.time)), SIMD2(repeating: -30), SIMD2(repeating: 30))
            return last.at + v * t + a * (0.5 * t * t + t * Float(last.time - before.time) * 0.5)
        }
        guard time >= first.time, let i = spots.lastIndex(where: { $0.time <= time }) else { return nil }
        let a = spots[max(0, i - 1)], b = spots[i], c = spots[i + 1], d = spots[min(spots.count - 1, i + 2)]
        let span = Float(max(0.005, c.time - b.time)), f = Float(time - b.time) / span
        let m = (c.at - a.at) / Float(max(0.005, c.time - a.time)) * span, n = (d.at - b.at) / Float(max(0.005, d.time - b.time)) * span
        let ff = f * f, fff = ff * f
        return b.at * (2 * fff - 3 * ff + 1) + m * (fff - 2 * ff + f) + c.at * (3 * ff - 2 * fff) + n * (fff - ff)
    }

    /// Points from the hand backwards with width and light, nil while it rests.
    func path(at time: Double, size: Float) -> [SIMD4<Float>]? {
        guard let head = position(at: time) else { return nil }
        var points = [SIMD4<Float>](), length: Float = 0, last = head, flow: Float = 0
        let step = Self.lasts / Double(Self.count - 1)
        for i in 0..<Self.count {
            let u = Float(i) / Float(Self.count - 1), at = position(at: time - Double(i) * step) ?? last
            let next = position(at: time - Double(i + 1) * step) ?? at, speed = simd_distance(at, next) / Float(step)
            length += simd_distance(at, last)
            last = at
            // Thin where the hand was slow. A wide ribbon in a tight spot would crumple.
            flow += (DancePose.ramp(speed, 0.08, 0.55) - flow) * (i == 0 ? 1 : 0.45)
            // Narrow at the fingers, wide right behind them, gone at the end.
            let width = size * flow * DancePose.ramp(u, -0.10, 0.14) * pow(1 - u, 0.55)
            points.append(SIMD4(at.x, at.y, width, 1))
        }
        // A hand that hardly moves has no trail. Neither does one that shakes in the same spot.
        let travelled = max(length * 0.55, simd_distance(head, last)) / Float(Self.lasts)
        let light = DancePose.ramp(travelled, 0.12, 0.60)
        guard light > 0.01 else { return nil }
        for i in points.indices { points[i].w = light; points[i].z *= 0.55 + 0.45 * light }
        return points
    }
}
