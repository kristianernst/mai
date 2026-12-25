import SwiftUI
import simd

/// The collection, in one room with the player. Discs lie in their own wells along
/// a board. The one that is playing leaves its well empty, and choosing another
/// makes the two trade places.
struct CollectionShelf: View {
    @Binding var look: PlayerLook
    let artwork: UIImage?
    let tint: Color

    private var locked: Set<PlayerItem.ID> = []
    private var fresh: Set<PlayerItem.ID> = []
    private var onSeen: ((PlayerItem.ID) -> Void)?
    private var listen: (() -> PlayerSound)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.self) private var environment
    @State private var motion = ShelfMotion()
    @State private var covers = PlayerCovers()
    @State private var isShown = false
    @State private var loads = 0

    init(look: Binding<PlayerLook>, artwork: UIImage?, tint: Color) {
        _look = look
        self.artwork = artwork
        self.tint = tint
    }

    /// Items that aren't owned yet. They stand on the shelf as uncoloured casts and
    /// can be looked at but not played. Take an ID out and its colour is played in.
    func locked(_ ids: Set<PlayerItem.ID>) -> Self { var copy = self; copy.locked = ids; return copy }

    /// Items that are new to their owner. A small lamp burns by each until it has been looked at.
    func fresh(_ ids: Set<PlayerItem.ID>, onSeen: @escaping (PlayerItem.ID) -> Void) -> Self {
        var copy = self
        copy.fresh = ids
        copy.onSeen = onSeen
        return copy
    }

    /// Play along with real music. Without it, a disc that was just put on plays a few bars by itself.
    func listening(to sound: @escaping () -> PlayerSound) -> Self { var copy = self; copy.listen = sound; return copy }

    private var discs: [PlayerItem] { PlayerCatalog.discs }
    private var item: PlayerItem { discs[min(max(motion.focus, 0), discs.count - 1)] }

    var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width > geo.size.height * 1.12
            // The board runs on under the edges of the screen, so it never looks cut to size.
            let bleed = EdgeInsets(top: 0, leading: geo.safeAreaInsets.leading + 14, bottom: 0, trailing: geo.safeAreaInsets.trailing + 14)
            let room = ShelfRoom(size: geo.size, bleed: bleed, isWide: isWide, isLarge: typeSize.isAccessibilitySize)
            ZStack(alignment: .topLeading) {
                TimelineView(.animation(paused: motion.isResting || scenePhase != .active)) { tick in
                    let _ = motion.advance(to: tick.date, look: look, locked: locked, fresh: fresh, isCalm: reduceMotion, sound: listen?())
                    PlayerSurface(scene: scene(room)) { isShown = true }
                }
                .frame(width: geo.size.width + bleed.leading + bleed.trailing, height: geo.size.height)
                .opacity(isShown ? 1 : 0)
                .animation(.easeOut(duration: 0.3), value: isShown)
                .contentShape(Rectangle())
                .gesture(browse(room))
                .simultaneousGesture(SpatialTapGesture().onEnded { tap($0.location, room) })
                .offset(x: -bleed.leading)
                .accessibilityHidden(true)

                caption
                    .frame(width: room.caption.width, height: room.caption.height, alignment: isWide ? .leading : .top)
                    .offset(x: room.caption.minX, y: room.caption.minY)
            }
        }
        .task {
            await PlayerLibrary.shared.prepare([look.playerItem, .shelf] + discs)
            loads += 1
            motion.wake()
        }
        .onAppear { motion.settle(on: look, locked: locked) }
        .onChange(of: look) { motion.follow(look) }
        .onChange(of: locked) { motion.wake() }
        .onChange(of: scheme) { motion.wake() }
        .onChange(of: motion.focus) { if fresh.contains(item.id) { onSeen?(item.id) } }
        .sensoryFeedback(.selection, trigger: motion.focus)
        .sensoryFeedback(.impact(weight: .medium, intensity: 0.8), trigger: motion.landings)
        .sensoryFeedback(.success, trigger: motion.unlocks)
    }

    // MARK: Words

    private var caption: some View {
        let isLocked = locked.contains(item.id), isOn = look.disc == item.id
        return VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text(item.name)
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text(item.story)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .id(item.id)
            .transition(words)
            Button { choose() } label: {
                HStack(spacing: 7) {
                    if isOn || isLocked { Image(systemName: isLocked ? "lock.fill" : "checkmark").font(.footnote.weight(.bold)) }
                    Text(isLocked ? "Not yours yet" : isOn ? "On the player" : "Put it on")
                }
                .font(.system(.body, design: .rounded, weight: .semibold))
                .foregroundStyle(isOn || isLocked ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color(uiColor: .systemBackground)))
                .padding(.horizontal, 24)
                .frame(minWidth: 148, minHeight: 46)
                .background(MaiInk.color(scheme).opacity(isOn || isLocked ? 0.07 : 1), in: Capsule())
                .contentTransition(.opacity)
            }
            .buttonStyle(ShelfPress())
            .disabled(isOn || isLocked)
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.36, bounce: 0.1), value: item.id)
        .animation(.easeInOut(duration: 0.2), value: look.disc)
        .animation(.easeInOut(duration: 0.3), value: isLocked)
        .padding(.horizontal, 20)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Discs")
        .accessibilityAdjustableAction { direction in motion.step(direction == .increment ? 1 : -1) }
        .accessibilityChildren {
            ForEach(discs) { disc in
                Button { motion.go(to: disc); if !locked.contains(disc.id) { look.disc = disc.id } } label: { Text(disc.name) }
                    .accessibilityValue("\(disc.looks). \(locked.contains(disc.id) ? "Locked" : look.disc == disc.id ? "On the player" : "On the shelf")")
                    .accessibilityHint(locked.contains(disc.id) || look.disc == disc.id ? "" : "Puts it on the player")
                    .accessibilityAddTraits(look.disc == disc.id ? .isSelected : [])
            }
        }
    }

    private var words: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(
            insertion: .opacity.combined(with: .offset(x: 14 * motion.direction)).animation(.spring(duration: 0.36, bounce: 0.1).delay(0.05)),
            removal: .opacity.combined(with: .offset(x: -14 * motion.direction)).animation(.easeOut(duration: 0.12)))
    }

    // MARK: Touch

    private func choose() {
        guard !locked.contains(item.id), look.disc != item.id else { return }
        // It rises while the arm is still getting out of the way, so the touch is answered at once.
        motion.reachFor(item)
        look.disc = item.id
    }

    private func browse(_ room: ShelfRoom) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { motion.drag(by: -Double($0.translation.width) / Double(room.camera.scale * PlayerScene.Board.pitch)) }
            .onEnded { motion.drop(predicted: -Double($0.predictedEndTranslation.width) / Double(room.camera.scale * PlayerScene.Board.pitch)) }
    }

    private func tap(_ point: CGPoint, _ room: ShelfRoom) {
        let at = room.camera.floor(at: SIMD2(Float(point.x), Float(point.y)), height: 0.2)
        if abs(at.y - ShelfRoom.boardY) < PlayerScene.Board.depth {
            let i = Int((Double((at.x - ShelfRoom.focusX) / PlayerScene.Board.pitch) + motion.scroll.value).rounded())
            guard discs.indices.contains(i) else { return }
            if i == motion.focus { choose() } else { motion.go(to: discs[i]) }
        } else {
            let deck = room.camera.floor(at: SIMD2(Float(point.x), Float(point.y)), height: Float(PlayerDeck.deck))
            if hypot(Double(deck.x) - PlayerDeck.start, Double(deck.y) - PlayerDeck.row) < 0.26 { motion.toggleAudition() }
        }
    }

    // MARK: Scene

    private func scene(_ room: ShelfRoom) -> PlayerScene {
        covers.isShared = true
        covers.update(motion.player, artwork: artwork)
        let color = tint.resolve(in: environment)
        var scene = PlayerScene()
        scene.camera = room.camera
        scene.edge = 14
        scene.tint = SIMD3(color.linearRed, color.linearGreen, color.linearBlue)
        scene.night = covers.night(scheme == .dark, time: motion.player.time, isStill: motion.isResting)
        scene.revision = loads + covers.arrived
        scene.compose(motion.player, look: look, covers: covers, hasLid: false)
        motion.arrange(&scene, cover: covers.latest)
        return scene
    }
}

/// What is playing, for a shelf that should follow it.
struct PlayerSound: Sendable {
    var isPlaying: Bool
    var progress: Double
    var level: Double
    var song: String?
}

private enum MaiInk {
    static func color(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(white: 0.96) : Color(red: 0.065, green: 0.093, blue: 0.16)
    }
}

private struct ShelfPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.spring(duration: 0.28, bounce: 0.3), value: configuration.isPressed)
    }
}

extension PlayerItem {
    /// The board itself. Not something to own.
    static let shelf = PlayerItem(id: "shelf", kind: .player, name: "", story: "", looks: "")
}

// MARK: - Room

/// Where things go for a given size. The player and the board always keep the same
/// places in the room. Only the camera and the words move.
struct ShelfRoom {
    static let boardY: Float = -2.30, focusX: Float = 0.24
    let camera: PlayerCamera
    let caption: CGRect

    init(size: CGSize, bleed: EdgeInsets, isWide: Bool, isLarge: Bool) {
        let words: CGFloat = isLarge ? 270 : 166
        var camera = PlayerCamera()
        camera.size = SIMD2(Float(size.width + bleed.leading + bleed.trailing), Float(size.height))
        camera.elevation = 50 * .pi / 180
        camera.target = [0.3, 0, 0.3]
        // Side by side when there is width to spare, one above the other when there isn't.
        let free = isWide ? CGRect(x: bleed.leading + size.width * 0.02, y: 4, width: size.width * 0.58, height: size.height - 14)
                          : CGRect(x: bleed.leading + 10, y: 6, width: size.width - 20, height: max(200, size.height - words - 8))
        let y = Self.boardY, d = PlayerScene.Board.depth
        camera.fit([[-1.08, 0, 0.49], [1.70, -1.0, 0.2], [1.50, 1.0, 0.76], [0, 1.045, 0.62], [0.3, y - d, 0]], in: free)
        self.camera = camera
        if isWide {
            let x = CGFloat(camera.project([1.66, 0, 0.39]).x) - bleed.leading + 20
            caption = CGRect(x: x, y: 0, width: max(150, size.width - x - 8), height: CGFloat(camera.project([0, y + d, 0.15]).y))
        } else {
            caption = CGRect(x: 0, y: CGFloat(camera.project([0.3, y - d, 0]).y) + 16, width: size.width, height: words - 10)
        }
    }
}

// MARK: - Motion

/// The board under a finger, and every disc's own place on it.
@MainActor @Observable
final class ShelfMotion {
    typealias Spring = PlayerMotion.Spring

    /// Which disc is nearest the middle.
    private(set) var focus = 0
    private(set) var landings = 0
    private(set) var unlocks = 0
    private(set) var isResting = false

    @ObservationIgnored let player = PlayerMotion()
    @ObservationIgnored private(set) var scroll = Spring(0)
    @ObservationIgnored private(set) var direction = 1.0

    private struct Place {
        var lift = Spring(0), lamp = Spring(0), wobble = Spring(0)
        var angle = 0.0, speed = 0.0
        var reveal = 1.0
        var isLocked = false
        var pose = matrix_identity_float4x4
    }

    @ObservationIgnored private var places: [Place] = PlayerCatalog.discs.map { _ in Place() }
    @ObservationIgnored private var starts: [Int: simd_float4x4] = [:]
    @ObservationIgnored private var goal = 0.0
    @ObservationIgnored private var held: (from: Double, by: Double)?
    @ObservationIgnored private var reaching: Int?
    @ObservationIgnored private var audition = 0.0
    @ObservationIgnored private var bars = 0.0
    @ObservationIgnored private var last: Date?
    @ObservationIgnored private var quiet = 0.0
    @ObservationIgnored private var time = 0.0
    @ObservationIgnored private var isDone = false
    @ObservationIgnored private var isPublishing = false
    @ObservationIgnored private var isSettled = false

    private let discs = PlayerCatalog.discs

    init() {
        player.isOnlyOne = true
        player.hasLid = false
    }

    /// Open on the disc that is playing.
    func settle(on look: PlayerLook, locked: Set<PlayerItem.ID>) {
        guard !isSettled else { return }
        isSettled = true
        player.adopt(look)
        focus = discs.firstIndex { $0.id == look.disc } ?? 0
        goal = Double(focus)
        scroll.snap(to: goal)
        for i in discs.indices {
            places[i].isLocked = locked.contains(discs[i].id)
            places[i].reveal = places[i].isLocked ? 0 : 1
            places[i].angle = Double(i) * 1.3
        }
    }

    func wake() { quiet = 0; isDone = false; publish() }

    func go(to disc: PlayerItem) {
        guard let i = discs.firstIndex(of: disc) else { return }
        goal = Double(i)
        wake()
    }

    /// Someone else changed the disc. Go and look at it.
    func follow(_ look: PlayerLook) {
        if reaching == nil, let disc = discs.first(where: { $0.id == look.disc }) { go(to: disc) } else { wake() }
    }

    func step(_ by: Int) { go(to: discs[min(max(Int(goal.rounded()) + by, 0), discs.count - 1)]) }

    func drag(by items: Double) {
        if held == nil { held = (scroll.value, 0) }
        held?.by = items
        wake()
    }

    func drop(predicted: Double) {
        guard let held else { return }
        let end = Double(discs.count - 1)
        // A flick goes as far as it was thrown, but always at least to the next one.
        var to = (held.from + predicted).rounded()
        let start = held.from.rounded()
        if to == start, abs(held.by) > 0.18 { to = start + (held.by > 0 ? 1 : -1) }
        goal = min(end, max(0, to))
        self.held = nil
        wake()
    }

    func reachFor(_ disc: PlayerItem) {
        reaching = discs.firstIndex(of: disc)
        audition = 0
        wake()
    }

    func toggleAudition() {
        audition = audition > 0 ? 0 : 9
        wake()
    }

    private func publish() {
        guard isResting != isDone, !isPublishing else { return }
        isPublishing = true
        Task { @MainActor in
            isPublishing = false
            guard isResting != isDone else { return }
            isResting = isDone
            last = nil
        }
    }

    func advance(to date: Date, look: PlayerLook, locked: Set<PlayerItem.ID>, fresh: Set<PlayerItem.ID>, isCalm: Bool, sound: PlayerSound?) {
        settle(on: look, locked: locked)
        let seconds = min(1.0 / 15, max(0, date.timeIntervalSince(last ?? date)))
        last = date
        time += seconds
        quiet += seconds
        player.isCalm = isCalm
        player.adopt(look)

        // The board
        if let held {
            let end = Double(discs.count - 1), want = held.from + held.by
            let over = want < 0 ? want : want > end ? want - end : 0
            // Pulling past the last disc gets harder the further you go.
            let give = over == 0 ? want : (over < 0 ? 0 : end) + over / (1 + abs(over) * 1.6)
            scroll.drag(to: give, by: seconds)
        } else {
            scroll.move(to: goal, response: isCalm ? 0.3 : 0.44, damping: isCalm ? 1 : 0.88, by: seconds)
        }
        let near = min(max(Int(scroll.value.rounded()), 0), discs.count - 1)
        if near != focus {
            let way = near > focus ? 1.0 : -1.0
            Task { @MainActor in direction = way; focus = near }
        }

        // The discs in their wells
        let away = Set(player.discs.map(\.item))
        if let i = reaching, away.contains(discs[i].id) { reaching = nil }
        for i in discs.indices {
            let isLocked = locked.contains(discs[i].id)
            if places[i].isLocked, !isLocked { Task { @MainActor in unlocks += 1 } }
            places[i].isLocked = isLocked
            let isPlayingIn = !isLocked && places[i].reveal < 1
            places[i].reveal = isLocked ? max(0, places[i].reveal - seconds / 0.4) : min(1, places[i].reveal + seconds / (isCalm ? 0.4 : 1.7))
            let isFocus = i == near && held == nil && abs(scroll.value - Double(i)) < 0.3
            let isAwake = isFocus && quiet < 14 && !isCalm
            let rise = reaching == i ? 0.46 : isPlayingIn && !isCalm ? 0.26 : isFocus && !isCalm ? 0.13 : 0
            places[i].lift.move(to: rise, response: reaching == i ? 0.30 : 0.50, damping: 0.78, by: seconds)
            places[i].wobble.move(to: 0, response: 0.21, damping: 0.16, by: seconds)
            places[i].lamp.move(to: fresh.contains(discs[i].id) && !isFocus ? 1 : 0, response: 0.4, by: seconds)
            // The one being looked at turns slowly, so its material shows. A cast stays still.
            let spin = (isAwake || isPlayingIn) && !isLocked ? (isPlayingIn ? 2.6 : 0.75) : 0
            places[i].speed += (spin - places[i].speed) * (1 - exp(-seconds / 0.45))
            if spin == 0, abs(places[i].speed) < 0.004 { places[i].speed = 0 }
            places[i].angle = (places[i].angle + places[i].speed * seconds).truncatingRemainder(dividingBy: 2 * .pi)
            // Back from the player: carry on turning the way it was.
            if let disc = player.discs.last(where: { $0.item == discs[i].id }) {
                places[i].angle = disc.angle
                places[i].speed = disc.speed
                places[i].lift.snap(to: 0)
            }
        }

        // The player
        let isSeated = player.discs.count == 1 && player.discs[0].phase == .seated
        if isSeated, player.discs[0].age < seconds * 1.5, player.discs[0].age < 0.1, time > 0.5 {
            audition = 9
            bars = 0
            Task { @MainActor in landings += 1 }
        }
        if let sound {
            player.advance(to: date, isPlaying: sound.isPlaying, progress: sound.progress, level: sound.level, song: sound.song)
        } else {
            audition = max(0, audition - (isSeated ? seconds : 0))
            if audition > 0 { bars += seconds }
            player.advance(to: date, isPlaying: audition > 0, progress: 0.06 + min(bars, 9) * 0.044, level: audition > 0 ? Self.beat(bars) : 0, song: "shelf")
        }

        let isStill = scroll.isStill && held == nil && reaching == nil && player.isResting && (quiet > 14 || isCalm)
            && places.allSatisfy { $0.speed == 0 && $0.lift.isStill && $0.lamp.isStill && ($0.reveal == 1 || $0.isLocked) }
        isDone = isStill && sound?.isPlaying != true
        publish()
    }

    /// A few bars to try a disc with: a kick on the beat and something light between.
    private static func beat(_ t: Double) -> Double {
        let phase = (t * 108 / 60).truncatingRemainder(dividingBy: 1)
        return 0.22 + 0.62 * exp(-phase * 7.5) + 0.14 * exp(-abs(phase - 0.5) * 14)
    }

    // MARK: Into the scene

    func arrange(_ scene: inout PlayerScene, cover: PlayerScene.CoverID?) {
        typealias B = PlayerScene.Board
        var board = B(at: [ShelfRoom.focusX - Float(scroll.value) * B.pitch, ShelfRoom.boardY, 0], tiles: [])
        // Wells first, so a disc on its way knows where it is going.
        func well(_ i: Int, lift: Float) -> simd_float4x4 {
            .shift(board.at + SIMD3(Float(i) * B.pitch, 0, B.felt + lift)) * .size(B.scale)
        }

        for j in scene.discs.indices {
            guard let i = discs.firstIndex(where: { $0.id == scene.discs[j].item }), let disc = player.discs.first(where: { $0.id == scene.discs[j].id }) else { continue }
            let seat = simd_float4x4.shift([0, 0, Float(PlayerDeck.mat)])
            switch disc.phase {
            case .arriving:
                if starts[disc.id] == nil { starts[disc.id] = places[i].pose }
                let t = Float(1 - min(1, max(0, disc.height.value / 1.45)))
                scene.discs[j].place = Self.travel(from: starts[disc.id] ?? seat, to: seat, t, over: 0.62)
                scene.discs[j].opacity = player.isCalm ? scene.discs[j].opacity : 1
            case .leaving:
                let t = Float(min(1, disc.slide.value / 0.97)), up = Float(max(0, disc.height.value))
                scene.discs[j].place = Self.travel(from: seat * .shift([0, 0, up]), to: well(i, lift: 0), Float(Spring.ease(Double(t))), over: 0.30)
                scene.discs[j].opacity = player.isCalm ? scene.discs[j].opacity : 1
            case .seated: break
            }
            PlayerScene.ride(&scene.discs[j], turning: Float(disc.speed / 3.49))
            places[i].pose = scene.discs[j].place
        }
        starts = starts.filter { id, _ in player.discs.contains { $0.id == id } }

        let away = Set(player.discs.map(\.item))
        for i in discs.indices {
            var tile = B.Tile(lamp: Float(places[i].lamp.value))
            if !away.contains(discs[i].id) {
                let pose = well(i, lift: Float(max(0, places[i].lift.value)))
                places[i].pose = pose
                tile.above = SIMD4(pose.columns.3.xyz, B.scale)
                // Skip what is well out of sight.
                if abs(pose.columns.3.x - scene.camera.target.x) < scene.camera.size.x / scene.camera.scale / 2 + 1.1 {
                    var disc = PlayerScene.Disc()
                    disc.id = -1 - i
                    disc.item = discs[i].id
                    disc.place = pose
                    disc.angle = Float(places[i].angle)
                    disc.speed = Float(places[i].speed)
                    disc.wobble = Float(places[i].wobble.value)
                    disc.time = scene.time
                    disc.reveal = Float(places[i].reveal)
                    disc.groove = 0.80
                    disc.cover = cover
                    disc.song = PlayerScene.seed(discs[i].id)
                    disc.sound = SIMD4(0, 0, 100, 100)
                    PlayerScene.ride(&disc, turning: 0)
                    PlayerScene.strike(&disc, beats: Int(time * 0.7))
                    if places[i].speed > 0.2, discs[i].id == "southerly" { disc.flash.x = pow(max(0, sin(Float(time) * 2.3)), 24) * 0.8 }
                    scene.discs.append(disc)
                    if disc.reveal >= 1 { scene.perform(disc, touch: nil, sinceLift: 100) }
                }
            }
            board.tiles.append(tile)
        }
        scene.board = board
    }

    /// Up, across and down. Across is done before the last of the way down, so a
    /// disc always meets the spindle from above.
    private static func travel(from a: simd_float4x4, to b: simd_float4x4, _ t: Float, over: Float) -> simd_float4x4 {
        let across = Float(Spring.ease(Double(min(1, t / 0.82))))
        let p = a.columns.3.xyz, q = b.columns.3.xyz
        let flat = p + (q - p) * across
        let z = p.z + (q.z - p.z) * Float(Spring.ease(Double(t))) + over * sin(.pi * pow(t, 0.85))
        let size = length(a.columns.0.xyz) + (length(b.columns.0.xyz) - length(a.columns.0.xyz)) * across
        // It leans into the way it is going and is level again by the time it lands.
        let lean = 0.24 * sin(.pi * across) * (q.y > p.y ? 1 : -1)
        return .shift([flat.x, flat.y, z]) * .turn(lean, [1, 0, 0]) * .size(size)
    }
}
