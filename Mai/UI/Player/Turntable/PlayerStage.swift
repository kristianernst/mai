import AVFAudio
import SwiftUI
import simd

/// A working record player. Advance `motion` once per frame, then show this.
///
/// It draws only when something moved, sits clear over whatever is behind it,
/// and spills a little outside its frame, so a record in flight is never cut.
struct PlayerStage: View {
    let look: PlayerLook
    let motion: PlayerMotion
    let artwork: UIImage?
    let tint: Color
    let isDark: Bool
    /// The motion object is the same one every frame, so on its own it looks
    /// unchanged to SwiftUI, which would then skip drawing.
    private let moment: Double

    private var onSeek: ((Double) -> Void)?
    private var onScrub: ((Double?) -> Void)?
    private var onPower: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.self) private var environment
    @State private var covers = PlayerCovers()
    @State private var isShown = false
    @State private var loads = 0
    @State private var grab: Double?

    init(look: PlayerLook, motion: PlayerMotion, artwork: UIImage?, tint: Color, isDark: Bool) {
        self.look = look
        self.motion = motion
        self.artwork = artwork
        self.tint = tint
        self.isDark = isDark
        moment = motion.time
    }

    /// Lets a finger move the arm. Called once, with the new place in the song, when it is let go.
    func onSeek(_ action: @escaping (Double) -> Void) -> Self { var copy = self; copy.onSeek = action; return copy }

    /// Follows the arm while a finger holds it, for a time readout. Nil when it lets go.
    func onScrub(_ action: @escaping (Double?) -> Void) -> Self { var copy = self; copy.onScrub = action; return copy }

    /// The orange key was pressed.
    func onPower(_ action: @escaping () -> Void) -> Self { var copy = self; copy.onPower = action; return copy }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            // The cover has the place behind the player. The lid stays off.
            let hasLid = false
            let bleed = (min(size.width, size.height) * 0.17).rounded()
            let camera = PlayerScene.camera(frame: size, bleed: bleed, hasLid: hasLid, hasSleeve: true)
            let scene = scene(camera, bleed: bleed, hasLid: hasLid)
            PlayerSurface(scene: scene) { isShown = true }
                .frame(width: size.width + bleed * 2, height: size.height + bleed * 2)
                .offset(x: -bleed, y: -bleed)
                .opacity(isShown ? 1 : 0)
                .animation(.easeOut(duration: 0.22), value: isShown)
                .allowsHitTesting(false)
            touches(camera, bleed: bleed)
        }
        .task(id: look) {
            await PlayerLibrary.shared.prepare([look.playerItem, look.discItem])
            loads += 1
        }
        .onReceive(AVAudioSession.sharedInstance().publisher(for: \.outputVolume).receive(on: DispatchQueue.main)) {
            motion.volume = Double($0)
        }
        .onChange(of: isDark) { motion.wake() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(look.playerItem.name) record player. On it: \(look.discItem.looks.lowercased(with: .current))")
        .modifier(Seekable(progress: motion.track.progress(swing: motion.swing.value), action: onSeek))
    }

    // MARK: Scene

    private func scene(_ camera: PlayerCamera, bleed: CGFloat, hasLid: Bool) -> PlayerScene {
        #if PLAYER_LAB
        let start = CACurrentMediaTime()
        defer { PlayerProbe.shared.compose(CACurrentMediaTime() - start) }
        #endif
        motion.isCalm = reduceMotion
        motion.hasLid = hasLid
        motion.adopt(look)
        covers.update(motion, artwork: artwork)
        let color = tint.resolve(in: environment)
        var scene = PlayerScene()
        scene.camera = camera
        scene.edge = Float(bleed) * 0.7
        scene.tint = SIMD3(color.linearRed, color.linearGreen, color.linearBlue)
        scene.night = covers.night(isDark, time: motion.time, isStill: motion.isResting)
        scene.revision = loads + covers.arrived
        scene.compose(motion, look: look, covers: covers, hasLid: hasLid)
        if let top = motion.seated, let label = covers.labels[top.id] {
            scene.sleeve = PlayerScene.Sleeve(cover: label.cover, oldCover: label.old, coverMix: Float(PlayerMotion.Spring.ease(label.mix)))
        }
        return scene
    }

    // MARK: Touch

    /// Only the arm and the controls take touches. Everything else is left to whoever placed the stage.
    @ViewBuilder
    private func touches(_ camera: PlayerCamera, bleed: CGFloat) -> some View {
        let at = { (x: Double, y: Double, z: Double) -> CGPoint in
            let p = camera.project(SIMD3(Float(x), Float(y), Float(z)))
            return CGPoint(x: CGFloat(p.x) - bleed, y: CGFloat(p.y) - bleed)
        }
        let key = at(PlayerDeck.start, PlayerDeck.row, PlayerDeck.deck)
        let speed = at(PlayerDeck.speed, PlayerDeck.row, PlayerDeck.deck)
        let isRoomy = speed.distance(to: key) > 44
        if onPower != nil {
            Color.clear
                .contentShape(Circle())
                .frame(width: 48, height: 48)
                .position(key)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { _ in if !motion.isKeyDown { motion.isKeyDown = true } }
                    .onEnded { value in
                        motion.isKeyDown = false
                        if hypot(value.translation.width, value.translation.height) < 30 { onPower?() }
                    })
        }
        if isRoomy {
            Color.clear
                .contentShape(Rectangle())
                .frame(width: 40, height: 52)
                .position(speed)
                .onTapGesture { motion.isFast.toggle() }
        }
        if onSeek != nil {
            let pose = motion.pose
            let tip = at(pose.stylus.x, pose.stylus.y, pose.stylus.z)
            let post = at(PlayerDeck.pivot.x, PlayerDeck.pivot.y, PlayerDeck.pivot.z)
            ArmShape(from: tip, to: CGPoint(x: tip.x + (post.x - tip.x) * 0.72, y: tip.y + (post.y - tip.y) * 0.72))
                .fill(.clear)
                .contentShape(ArmShape(from: tip, to: CGPoint(x: tip.x + (post.x - tip.x) * 0.72, y: tip.y + (post.y - tip.y) * 0.72)))
                .gesture(DragGesture(minimumDistance: 3)
                    .onChanged { value in
                        func swing(_ point: CGPoint) -> Double {
                            let p = camera.floor(at: SIMD2(Float(point.x + bleed), Float(point.y + bleed)), height: Float(pose.stylus.z))
                            return atan2(PlayerDeck.pivot.x - Double(p.x), PlayerDeck.pivot.y - Double(p.y)) * 180 / .pi
                        }
                        // Keep the arm under the same part of the finger that picked it up.
                        let offset = grab ?? (motion.swing.value - swing(value.startLocation))
                        grab = offset
                        let place = min(1, max(0, motion.track.progress(swing: swing(value.location) + offset)))
                        motion.hold(at: place)
                        onScrub?(place)
                    }
                    .onEnded { _ in
                        grab = nil
                        onScrub?(nil)
                        if let place = motion.release() { onSeek?(place) }
                    })
        }
    }

    private struct ArmShape: Shape {
        let from, to: CGPoint
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: from); $0.addLine(to: to) }
                .strokedPath(StrokeStyle(lineWidth: 46, lineCap: .round))
        }
    }

    private struct Seekable: ViewModifier {
        let progress: Double
        let action: ((Double) -> Void)?

        func body(content: Content) -> some View {
            if let action {
                content
                    .accessibilityValue(Text(min(1, max(0, progress)), format: .percent.precision(.fractionLength(0))))
                    .accessibilityAdjustableAction { direction in
                        action(min(1, max(0, progress + (direction == .increment ? 0.05 : -0.05))))
                    }
            } else {
                content.accessibilityAddTraits(.isImage)
            }
        }
    }
}

private extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat { hypot(x - other.x, y - other.y) }
}

extension PlayerLibrary {
    func relief(_ id: String) -> PlayerRelief {
        let model = renderer?.model(id)
        return PlayerRelief(base: Double(model?.info.surface ?? 0.0195), table: model?.tables["relief"] ?? [])
    }
}

// MARK: - Covers

/// A cover belongs to a record, not to the view. The one being put away keeps its
/// own until it is gone, however quickly the next arrives.
@MainActor
final class PlayerCovers {
    struct Label { var image: UIImage?; var cover: PlayerScene.CoverID?; var old: PlayerScene.CoverID?; var mix = 1.0 }

    private(set) var labels: [Int: Label] = [:]
    /// The newest cover, for discs that aren't on the player.
    var latest: PlayerScene.CoverID? { labels.max { $0.key < $1.key }?.value.cover }
    /// On the shelf every disc already wears the cover, so one taken to the player keeps it.
    var isShared = false
    /// Counts covers as they finish printing, so a still stage redraws once.
    private(set) var arrived = 0
    private var last = 0.0
    private var dark: Double?

    func update(_ motion: PlayerMotion, artwork: UIImage?) {
        let seconds = min(0.1, max(0, motion.time - last))
        last = motion.time
        guard let top = motion.seated else { return }
        labels = labels.filter { id, _ in motion.discs.contains { $0.id == id } }
        var label = labels[top.id] ?? Label()
        if isShared, labels[top.id] == nil, let worn = labels.values.first(where: { $0.image === artwork }) { label = worn }
        // Just after a song changes the host may still hand over the last cover.
        let isStale = labels[top.id]?.image == nil && artwork != nil && top.age < 0.05
            && labels.contains { $0.key != top.id && $0.value.image === artwork }
        if let artwork, artwork !== label.image, !isStale, let cover = PlayerLibrary.shared.cover(artwork) {
            label.old = label.cover
            label.image = artwork
            label.cover = cover
            label.mix = 0
        }
        if label.mix < 1, let cover = label.cover, PlayerLibrary.shared.renderer?.hasCover(cover) == true {
            if label.mix == 0 { arrived += 1 }
            label.mix = motion.isResting || motion.time < 0.3 ? 1 : min(1, label.mix + max(seconds, 1 / 240) / 0.28)
            motion.wake()
        } else if label.mix < 1 {
            motion.wake()
        }
        labels[top.id] = label
    }

    /// The room dims and brightens instead of switching.
    func night(_ isDark: Bool, time: Double, isStill: Bool) -> Float {
        let target = isDark ? 1.0 : 0
        let now = dark ?? target
        let next = isStill ? target : now + max(-0.045, min(0.045, target - now))
        dark = next
        return Float(PlayerMotion.Spring.ease(next))
    }
}

// MARK: - From motion to scene

extension PlayerMotion {
    struct ArmPose { var pitch: Double; var stylus: SIMD3<Double> }

    /// Where the stylus is. In the groove it rides the disc's real surface.
    var pose: ArmPose {
        let r = PlayerDeck.radius(swing: swing.value)
        let level = PlayerDeck.stylus(swing: swing.value, pitch: 0)
        let disc = seated
        var top = relief.base
        if r < 1, let disc { top = relief.height(radius: r, angle: atan2(level.y, level.x) + disc.angle) }
        // Clear the highest thing on the way in, whatever the disc.
        let over = max(top, relief.base)
        let height = gap.value <= 0 ? top : mix(top, over, min(1, gap.value * 3)) + clearance
        let pitch = PlayerDeck.pitch(height: height) + jolt.value * 0.1
        let rest = PlayerDeck.restPitch
        let p = pitch + (rest - pitch) * min(1, max(0, parked.value))
        return ArmPose(pitch: p, stylus: PlayerDeck.stylus(swing: swing.value, pitch: p))
    }

    private func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
}

extension PlayerScene {
    @MainActor
    mutating func compose(_ motion: PlayerMotion, look: PlayerLook, covers: PlayerCovers, hasLid: Bool) {
        motion.relief = PlayerLibrary.shared.relief(motion.seated?.item ?? look.disc)
        let arm = motion.pose
        var player = Player()
        player.item = look.playerItem.id
        player.platter = Float(motion.platterAngle)
        player.swing = Float(motion.swing.value * .pi / 180)
        player.pitch = Float(arm.pitch)
        player.lid = Self.lidAngle * Float(motion.lid.value)
        player.lidOpacity = hasLid ? 1 : 0
        player.key = Float(motion.key.value)
        player.fast = Float(motion.fast.value)
        player.volume = Float((motion.knob.value - 0.5) * 270 * .pi / 180)
        player.stylus = SIMD4(SIMD3<Float>(arm.stylus), motion.isTouching ? 1 : 0)
        self.player = player
        pilot = Float(motion.pilot.value)
        time = Float(motion.time.truncatingRemainder(dividingBy: 3600))
        loud = Float(motion.loud.value)
        kick = Float(motion.kick)

        discs = motion.discs.map { disc in
            var d = Disc()
            d.id = disc.id
            d.item = PlayerCatalog.item(disc.item, .disc)?.id ?? PlayerCatalog.defaultDisc.id
            let s = Float(disc.slide.value), h = Float(max(0, disc.height.value))
            // Out over the round end, where a hand would take it.
            let at = SIMD3<Float>(-2.9 * s, -0.55 * s, Float(PlayerDeck.mat) + h + Float(motion.jolt.value) * 0.02)
            // The leading edge comes up first, then the disc tips its face to the room.
            let lift = min(1, h * 5) * (disc.phase == .leaving ? 1 : 0), lean = min(1, s * 2.2)
            d.place = .shift(at) * .turn(0.13 * lift - 0.05 * lean, [0, 1, 0]) * .turn(0.16 * lean, [1, 0, 0])
            d.angle = Float(disc.angle)
            d.speed = Float(disc.speed)
            d.time = time
            d.opacity = Float(min(1, max(0, disc.opacity.value)))
            d.wobble = Float(disc.wobble.value)
            d.age = Float(min(disc.age, 100))
            d.coda = Float(motion.coda)
            d.song = Self.seed(disc.song)
            let a = -disc.angle, x = arm.stylus.x, y = arm.stylus.y
            d.needle = SIMD4(Float(cos(a) * x + sin(a) * y), Float(-sin(a) * x + cos(a) * y), Float(hypot(x, y)), motion.isTouching && disc.phase == .seated ? 1 : 0)
            d.progress = Float(min(1, max(0, motion.track.progress(swing: motion.swing.value))))
            d.sound = SIMD4(loud, kick, Float(min(motion.sinceLanding, 100)), Float(min(motion.sinceLift, 100)))
            d.pull = disc.phase == .leaving ? Float(Spring.ease((disc.slide.value - 0.02) / 0.4)) * 0.30 : 0
            d.groove = Float(disc.reached.value)
            Self.ride(&d, turning: Float(disc.speed / 3.49))
            Self.strike(&d, beats: motion.kicks)
            if let label = covers.labels[disc.id] {
                d.cover = label.cover
                d.oldCover = label.old
                d.coverMix = Float(Spring.ease(label.mix))
            }
            return d
        }
        for disc in discs { perform(disc, touch: motion.touch, sinceLift: Float(min(motion.sinceLift, 100))) }
    }

    private typealias Spring = PlayerMotion.Spring
}
