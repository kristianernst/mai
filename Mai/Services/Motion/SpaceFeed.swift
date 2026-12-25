import CoreVideo
import Foundation
import Metal
import QuartzCore
import simd
import Synchronization

/// Hands cut-out dancers to the stage in an even rhythm. Vision needs a little longer for some pictures than for others,
/// and shown as they come they would stutter. Each one appears the same short time after its light reached the camera.
final class SpaceFeed: Sendable {
    /// The one on stage, without holding on to it. The stage copies the picture, and the camera wants it back.
    private struct Shown {
        private weak var picture: CVPixelBuffer?, matte: CVPixelBuffer?
        private let hasMatte: Bool, bodies: [BodyPose], time: Double, place: SpaceDancer.Place, others: [SpaceDancer.Place]

        init(_ dancer: SpaceDancer) {
            others = dancer.others
            (picture, matte, hasMatte, bodies, time, place) = (dancer.picture, dancer.matte, dancer.matte != nil, dancer.bodies, dancer.time, dancer.place)
        }
        var dancer: SpaceDancer? {
            guard let picture, !hasMatte || matte != nil else { return nil }
            return SpaceDancer(picture: picture, matte: matte, bodies: bodies, time: time, place: place, others: others)
        }
    }
    private struct State {
        var waiting = [SpaceDancer](), shown: Shown?, late = [(time: Double, delay: Double)](), delay = 0.0
        var newest: Double?, asked = 0.0, resumed = 0.0
        var group = SpaceGroup()
        var each: (@Sendable (SpaceDancer) -> Void)?
    }
    private let state = Mutex(State())

    #if DEBUG
    /// Every cut-out exactly once and in order, for tests.
    var each: (@Sendable (SpaceDancer) -> Void)? {
        get { state.withLock { $0.each } }
        set { state.withLock { $0.each = newValue } }
    }
    #endif
    /// Keep the hands belonging to each dancer together through a change of focus.
    func follow(_ members: [DanceMember], focus: Int?, at time: Double) {
        state.withLock { $0.group.follow(members, focus: focus, at: time) }
    }

    /// Seconds from the light on the camera to the picture on the stage.
    var delay: Double { state.withLock { $0.delay } }

    /// What belongs on the screen now. The same one until the next is due, or until everybody has let go of it.
    func dancer(at time: Double) -> SpaceDancer? {
        state.withLock { s in
            var due: SpaceDancer?
            // After Control Centre everything is old for a moment. That isn't silence yet.
            if time - s.asked > 0.3 { s.resumed = time }
            s.asked = time
            // Half a frame of slack, or a picture that's due in a millisecond would wait for a whole one.
            while let next = s.waiting.first, next.time + s.delay <= time + 0.004 || s.waiting.count > 2 { (due, _) = (next, s.waiting.removeFirst()) }
            guard var due else { return s.shown?.dancer }
            s.group.apply(to: &due)
            s.shown = Shown(due)
            return due
        }
    }

    /// Pictures were coming and don't any more, because another app has the camera or the phone is too hot for it.
    /// Ask after `dancer(at:)`. True after half a second, and false again with the next picture.
    func isSilent(at time: Double) -> Bool {
        state.withLock { s in s.newest.map { time - max($0, s.resumed) > 0.5 + s.delay } ?? false }
    }

    func put(_ dancer: SpaceDancer, at now: Double) {
        let each = state.withLock { s in
            s.newest = dancer.time
            s.waiting.append(dancer)
            // Behind Control Centre nobody asks for them, and the camera stops when it doesn't get its pictures back.
            if s.waiting.count > 3 { s.waiting.removeFirst() }
            s.late.append((now, now - dancer.time))
            s.late.removeAll { now - $0.time > 2 }
            // Late enough for nineteen out of twenty. It grows at once and shrinks slowly, so nobody sees it change.
            let sorted = s.late.map(\.delay).sorted(), goal = min(0.15, sorted[sorted.count * 19 / 20])
            s.delay = s.delay == 0 || goal > s.delay ? goal : s.delay + (goal - s.delay) * 0.03
            return s.each
        }
        each?(dancer)
    }

    /// Lets go of every picture.
    func clear() { state.withLock { ($0.waiting, $0.shown, $0.late, $0.delay, $0.newest, $0.group) = ([], nil, [], 0, nil, SpaceGroup()) } }
}

/// Brings together what belongs together: a picture, the joints in it and its outline. The joints are on their way
/// already when this starts and nothing here holds them up.
final class CutLine: Sendable {
    private struct Waiting: @unchecked Sendable {
        var picture: CVPixelBuffer, time: Double, light: Float
        var bodies: [BodyPose]?, isLooking = false, mask: CVPixelBuffer?
        var isReady: Bool { bodies != nil && !isLooking }
    }
    private struct State {
        var line = [Waiting](), feed: SpaceFeed?, tracker = SpaceTracker(), pace = MotionPace(.outline), isLooking = false
        /// Joints of the last two pictures, for one that nobody looked at.
        var known = [(time: Double, bodies: [BodyPose])](), presence: Float = 0, last = 0.0
    }
    private let state = Mutex(State())
    private let mask = PersonMask(), cutter: Cutter
    private let queue = DispatchQueue(label: "com.mai.dance.cut", qos: .userInitiated)
    /// The joints go first. Side by side both would wait for the Neural Engine.
    static let headStart = 0.003

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let library = device.makeDefaultLibrary(), let cutter = try? Cutter(device: device, library: library) else { return nil }
        self.cutter = cutter
    }
    init(cutter: Cutter) { self.cutter = cutter }

    var feed: SpaceFeed? {
        get { state.withLock { $0.feed } }
        set {
            let old = state.withLock { s in
                defer { s.feed = newValue }
                guard s.feed !== newValue else { return SpaceFeed?.none }
                (s.line, s.known, s.tracker, s.presence) = ([], [], SpaceTracker(), 0)
                return s.feed
            }
            old?.clear()
            if newValue == nil { queue.async { [cutter] in cutter.forget() } }
        }
    }

    /// Every picture of the camera, in order. `hasJoints` says whether somebody is looking for joints in it.
    /// `drawn` is a mask somebody made already, for the simulator, which has no camera and no Neural Engine.
    func see(_ picture: CVPixelBuffer, at time: Double, light: Float, hasJoints: Bool, drawn: CVPixelBuffer? = nil) {
        let looks = state.withLock { s -> Bool? in
            // A phone that can't keep up skips pictures, and doesn't fall behind.
            guard s.feed != nil, s.line.count < 3 else { return nil }
            let looks = !s.isLooking && s.pace.wants(time)
            if looks { s.isLooking = true }
            s.line.append(Waiting(picture: picture, time: time, light: light, bodies: hasJoints ? nil : Self.guess(s.known, at: time), isLooking: looks))
            return looks
        }
        guard let looks else { return }
        guard looks else { return finish() }
        nonisolated(unsafe) let (picture, drawn) = (picture, drawn)
        PersonMask.queue.asyncAfter(deadline: .now() + (hasJoints ? Self.headStart : 0)) { [self] in
            let began = CACurrentMediaTime(), found = drawn ?? (try? mask.find(in: picture)), done = CACurrentMediaTime(), info = ProcessInfo.processInfo
            nonisolated(unsafe) let result = found
            state.withLock { s in
                s.isLooking = false
                s.pace.adjust(after: done - began, heat: info.thermalState, saver: info.isLowPowerModeEnabled, at: done)
                if let i = s.line.firstIndex(where: { $0.time == time }) { (s.line[i].mask, s.line[i].isLooking) = (result, false) }
            }
            finish()
        }
    }

    /// The joints of a picture, as soon as they're known.
    func know(_ bodies: [BodyPose], at time: Double) {
        guard state.withLock({ s in
            guard let i = s.line.firstIndex(where: { $0.time == time }) else { return false }
            s.line[i].bodies = bodies
            s.known = s.known.suffix(1) + [(time, bodies)]
            return true
        }) else { return }
        finish()
    }

    /// Cuts everything at the front of the line that's complete.
    private func finish() {
        queue.async { [self] in
            while let next = state.withLock({ s in s.line.first?.isReady == true ? s.line.removeFirst() : nil }) { cut(next) }
        }
    }

    private func cut(_ next: Waiting) {
        let bodies = next.bodies ?? [], aspect = Float(CVPixelBufferGetWidth(next.picture)) / Float(CVPixelBufferGetHeight(next.picture))
        let places = bodies.flatMap { body in BodyPose.Joint.allCases.filter(body.sees).map { SIMD2(1 - body.point($0).x / aspect, 1 - body.point($0).y) } }
        let islands = next.mask.map { Islands($0, places: places) }
        let (feed, place, presence) = state.withLock { s in
            let place = s.tracker.see(MotionSample(time: next.time, bodies: bodies, aspect: aspect, light: next.light)), dt = Float(min(0.1, max(0, next.time - s.last)))
            s.last = next.time
            // Too close for joints is still somebody.
            if !bodies.isEmpty || islands.map({ $0.share > 0.012 }) ?? (s.presence > 0.5) { s.presence = min(1, s.presence + dt / 0.2) } else { s.presence = max(0, s.presence - dt / 0.35) }
            return (s.feed, place, s.presence)
        }
        guard let feed else { return }
        let time = next.time
        nonisolated(unsafe) let picture = next.picture
        cutter.cut(.init(picture: next.picture, mask: next.mask, islands: islands, bodies: bodies, presence: presence, light: next.light)) { matte, _ in
            feed.put(SpaceDancer(picture: picture, matte: matte, bodies: bodies, time: time, place: place), at: CACurrentMediaTime())
        }
    }

    /// Where the joints will be a moment later, if they go on as they did.
    static func guess(_ known: [(time: Double, bodies: [BodyPose])], at time: Double) -> [BodyPose] {
        guard let now = known.last else { return [] }
        guard let before = known.first, before.time < now.time, time - now.time < 0.12 else { return now.bodies }
        let k = Float(min(1, (time - now.time) / (now.time - before.time)))
        return now.bodies.map { body in
            guard let old = before.bodies.min(by: { simd_distance($0.point(.root), body.point(.root)) < simd_distance($1.point(.root), body.point(.root)) }) else { return body }
            var next = body
            for joint in BodyPose.Joint.allCases where body.sees(joint) && old.sees(joint) {
                let step = (body.point(joint) - old.point(joint)) * k
                (next[joint].x, next[joint].y) = (body[joint].x + step.x, body[joint].y + step.y)
            }
            return next
        }
    }
}
