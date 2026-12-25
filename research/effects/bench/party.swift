// The dance with all its light, on a Mac: the app's own reader, rig, effects and renderer. Built by build.sh.
// party <shaders> <packs> <mode> …
//   duet <out.png|-> WxH <s|c> <genre 1-11> <bpm> <script|show> <room folder|-> <from> <to> [stills]   next to the dancer; - writes raw BGRA at 60 a second
//   alone <out.png> <pixels> <genres> <sl|sd|cl|cd> <score> <heat> <times>    scripted moments, "land@0.4:0.8:1,spin@1-1.7"
//   solo <out.png|-> <pixels> <genres> <cast> <seconds after the first KIND>    the main stage with its own choreography
//   safe <genres> <s|c>     flashes, red flashes, light on faces and jumps, with everything on at once
//   hands                   how far the light is from the hand it belongs to
//   cost <genres>           GPU time against a frame without any light
// Environment: SCORE and HEAT replace what the dancer does, BRIGHT darkens the room, GENTLE is Reduce Motion, POSES are the joints Vision found, LOG prints moments.
import AppKit
import Foundation
import ImageIO
import Metal
import simd
import SwiftUI
import UniformTypeIdentifiers

enum AgentState: Equatable, Sendable { case idle, playing, paused, listening, thinking, speaking }

let a = CommandLine.arguments, env = ProcessInfo.processInfo.environment
let device = MTLCreateSystemDefaultDevice()!, packs = URL(fileURLWithPath: a[2])
let renderer = try CompanionRenderer(device: device, library: device.makeLibrary(URL: URL(fileURLWithPath: a[1])),
                                     stereoURL: packs.appending(path: "stereo.pack"), chirpURL: packs.appending(path: "chirp.pack"))
let effects = renderer.effects!
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)

func texture(_ w: Int, _ h: Int, samples: Int = 1, _ format: MTLPixelFormat = CompanionRenderer.format) -> any MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
    d.usage = samples > 1 ? .renderTarget : [.renderTarget, .shaderRead]
    d.storageMode = samples > 1 ? .memoryless : .shared
    if samples > 1 { d.textureType = .type2DMultisample; d.sampleCount = samples }
    return device.makeTexture(descriptor: d)!
}
func image(_ t: any MTLTexture) -> CGImage {
    var all = Data(count: t.width * t.height * 4)
    all.withUnsafeMutableBytes { t.getBytes($0.baseAddress!, bytesPerRow: t.width * 4, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0) }
    return CGImage(width: t.width, height: t.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: t.width * 4, space: space, bitmapInfo: info,
                   provider: CGDataProvider(data: all as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
}
func save(_ image: CGImage, _ path: String) {
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, image, nil)
    CGImageDestinationFinalize(d)
}

final class Easel {
    let side: Int, color, depth, target: any MTLTexture
    init(_ side: Int) {
        self.side = side
        (color, depth, target) = (texture(side, side, samples: 4), texture(side, side, samples: 4, .depth32Float), texture(side, side))
    }
    func pass(_ clear: SIMD4<Double> = .zero) -> MTLRenderPassDescriptor {
        let p = MTLRenderPassDescriptor()
        (p.colorAttachments[0].texture, p.colorAttachments[0].resolveTexture) = (color, target)
        (p.colorAttachments[0].loadAction, p.colorAttachments[0].storeAction) = (.clear, .multisampleResolve)
        p.colorAttachments[0].clearColor = MTLClearColorMake(clear.x, clear.y, clear.z, clear.w)
        (p.depthAttachment.texture, p.depthAttachment.loadAction, p.depthAttachment.storeAction, p.depthAttachment.clearDepth) = (depth, .clear, .dontCare, 1)
        return p
    }
}

/// "land@0.4:0.8:1" is a landing at 0.4 s with strength 0.8 on side 1, "spin@1-1.7" lasts.
struct Score {
    struct Note { var kind: DanceMoment.Kind, from: Double, to: Double, strength: Float, side: Float }
    var notes: [Note]
    init(_ text: String) {
        let kinds = Dictionary(uniqueKeysWithValues: DanceMoment.Kind.allCases.map { ("\($0)", $0) })
        notes = text.split(separator: ",").map { part in
            let halves = part.split(separator: "@"), rest = halves[1].split(separator: ":"), span = rest[0].split(separator: "-").map { Double($0)! }
            return Note(kind: kinds[String(halves[0])]!, from: span[0], to: span.count > 1 ? span[1] : span[0] + 0.12,
                        strength: rest.count > 1 ? Float(rest[1])! : 1, side: rest.count > 2 ? Float(rest[2])! : 1)
        }
    }
    func moment(at time: Double) -> DanceMoment? {
        guard let i = notes.lastIndex(where: { time >= $0.from && time < $0.to }) else { return nil }
        let n = notes[i], u = Float((time - n.from) / (n.to - n.from))
        var place = SIMD3<Float>(0, -0.52, 0)
        switch n.kind {
        case .slide: place = SIMD3((u - 0.5) * 0.9 * n.side, -0.52, 0.1)
        case .clap: place = SIMD3(0, 0, 0.42)
        case .wave: place = SIMD3(0.35 * n.side, 0.42, 0.4)
        case .stomp: place = SIMD3(0.35 * n.side, -0.52, 0.05)
        default: break
        }
        return DanceMoment(id: i + 1, kind: n.kind, age: Float(time - n.from), progress: u, strength: n.strength, side: n.side, place: place)
    }
}

@MainActor
final class Dancer2 {
    let look: CompanionLook, dark: Bool, motion = CompanionMotion()
    var rig = CompanionRig(), scene = CompanionScene(), light: DanceEffects, genre: CompanionGenre
    private var date = Date(timeIntervalSinceReferenceDate: 0)
    static let tint = Color(hue: 0.58, saturation: 0.50, brightness: 0.94)
    init(_ cast: String, _ genre: CompanionGenre, _ stage: DanceEffects.Stage) {
        look = CompanionLook(character: cast.first == "s" ? .stereo : .chirp)
        (dark, self.genre, light) = (cast.last == "d", genre, DanceEffects(stage))
    }
    var bird: Bool { look.character == .chirp }
    func step(_ dt: Double, partner: DancePartner? = nil, bands: SIMD3<Float>? = nil, moment: DanceMoment?? = nil, heat: Float? = nil, place: EffectsPlace? = nil, person: Float = 0, playing: Bool = true) {
        date += dt
        let pose = CompanionMotion.Pose(state: playing ? .playing : .idle, energy: 0.6, tint: Self.tint)
        motion.advance(to: date, pose: pose, sound: 0)
        var f = CompanionFrame(motion, tint: motion.tint, isDark: dark, pose: pose)
        (f.genre, f.partner, f.themeSelected, f.bands) = (genre, partner, false, bands)
        scene = rig.step(f, look: look)
        light.advance(moment ?? rig.moment, heat: heat ?? rig.heat, genre: genre, scene: scene, place: place ?? .alone(bird: bird),
                      shape: effects.trunk, person: person, isGentle: partner?.isGentle ?? false, dt: dt)
    }
}
func genres(_ list: String) -> [CompanionGenre] { list == "all" ? CompanionGenre.allCases.filter { $0 != .unmarked } : list.split(separator: ",").map { CompanionGenre(rawValue: Int($0)!)! } }

switch a[3] {
case "alone":  // alone out.png pixels genres cast score heat times: the main stage with scripted moments
    let side = Int(a[5])!, items = genres(a[6]), score = Score(a[8]), heat = Float(a[9])!, times = a[10].split(separator: ",").map { Double($0)! }
    let easel = Easel(side), sheet = CGContext(data: nil, width: side * times.count, height: side * items.count, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info.rawValue)!
    for (row, genre) in items.enumerated() {
        let d = Dancer2(a[7], genre, env["TOGETHER"] != nil ? .together : .alone)
        for _ in 0..<60 { d.step(1 / 120, moment: .some(nil), heat: heat) }
        var clock = 0.0
        for (column, time) in times.enumerated() {
            while clock < time - 0.001 { clock += 1 / 120; d.step(1 / 120, moment: .some(score.moment(at: clock)), heat: heat) }
            var picture = EffectsPicture(d.light, genre: genre, juju: .alone(bird: d.bird), scene: d.scene)
            (picture.night, picture.beats) = (d.dark ? 1 : 0, clock * 2)
            let commands = renderer.queue.makeCommandBuffer()!
            renderer.encode(d.scene, pixels: Float(side), glow: d.light.glow, effects: picture, into: easel.pass(d.dark ? [0.045, 0.057, 0.085, 1] : [0.914, 0.912, 0.919, 1]), commands: commands)
            commands.commit(); commands.waitUntilCompleted()
            precondition(commands.error == nil, "\(commands.error!)")
            sheet.draw(image(easel.target), in: CGRect(x: column * side, y: (items.count - 1 - row) * side, width: side, height: side))
        }
    }
    save(sheet.makeImage()!, a[4])
case "duet":  // duet <out.png|-> WxH cast genre bpm script|show room|- from to [times]: Juju next to the rendered dancer
    let size = a[5].split(separator: "x").map { Int($0)! }, width = size[0], height = size[1]
    let genre = CompanionGenre(rawValue: Int(a[7])!)!, bpm = Double(a[8])!
    var person = ScriptedDancer.show
    if a[9] != "show" { person.parts = a[9].split(separator: ",").map { let p = $0.split(separator: ":"); return .init(act: .init(rawValue: String(p[0]))!, seconds: Double(p[1])!) } }
    if bpm > 0 { person.beat = bpm / 60 }
    let room = a[10] == "-" ? nil : URL(fileURLWithPath: a[10]), from = Double(a[11])!, to = Double(a[12])!
    let stills = a.count > 13 ? a[13].split(separator: ",").map { Double($0)! } : []
    let score = env["SCORE"].map(Score.init), hot = env["HEAT"].map { Float($0)! }
    /// How bright the room is, 1 as it was filmed.
    let bright = env["BRIGHT"].map { CGFloat(Double($0)!) } ?? 1
    let d = Dancer2(a[6] + (bright < 0.5 ? "d" : "l"), genre, .together)
    let view = Float(width) / Float(height)
    var floor = DanceFloor(isGentle: env["GENTLE"] != nil), them = DancerLight(), noise = SteadyNoise(7), seen = -1
    floor.frame = DanceFrame(picture: 0.75, view: view)
    floor.isOn = true
    let whole = floor.frame, back = texture(width, height), front = texture(width, height)
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: info.rawValue)!
    let found: [Int: [BodyPose]]? = env["POSES"].map { path in
        let rows = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path))) as! [[String: Any]]
        return Dictionary(uniqueKeysWithValues: rows.map { row in
            (row["i"] as! Int, (row["bodies"] as! [[[Double]]]).map { joints in
                var pose = BodyPose()
                for (joint, p) in zip(BodyPose.Joint.allCases, joints) { pose[joint] = SIMD3(Float(p[0]), Float(p[1]), Float(p[2])) }
                return pose
            })
        })
    }
    /// Camera and Vision take this long, and the picture on screen is this old.
    let delay = 0.065, mirror = 0.05
    var easels = [Int: Easel](), shot = 0, heardOf = 0, told = 0
    let sheet = stills.isEmpty ? nil : CGContext(data: nil, width: width * stills.count, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info.rawValue)!
    for i in 0..<Int(to * 60) {
        let now = Double(i) / 60, sample = Int(((now - delay) * 30).rounded(.down))
        while seen < sample {
            seen += 1
            let t = Double(seen) / 30
            floor.see(MotionSample(time: t, bodies: found.map { $0[seen] ?? [] } ?? person.pose(at: t, noise: &noise).map { [$0] } ?? [], aspect: 0.75))
            d.light.see(them.see(floor.body, at: floor.dancer.time), of: floor.dancer, juju: score.map { $0.moment(at: now) } ?? d.rig.moment, genre: genre)
        }
        var bands: SIMD3<Float>?
        if bpm > 0 { let b = now * person.beat, x = Float(exp(-(b - b.rounded(.down)) * 6)); bands = SIMD3(0.25 + 0.6 * x, 0.4 + 0.2 * x, 0.35) }
        floor.advance(to: now, levels: bands)
        if let cue = floor.partner.cue, cue.id != heardOf { heardOf = cue.id; if cue.reply == .spin { d.light.spin(cue.side, of: floor.dancer, genre: genre) } }
        let juju = EffectsPlace.beside(floor.standing, bird: d.bird), away = floor.partner.isGone
        d.step(1 / 60, partner: floor.partner, moment: score.map { DanceMoment??.some($0.moment(at: now)) } ?? nil, heat: hot, place: juju, person: away ? 0 : hot ?? floor.partner.energy)
        if env["LOG"] != nil {
            if let m = d.rig.moment, m.id != told { told = m.id; print(String(format: "%6.2f  %@  %.2f", now, "\(m.kind)", m.strength)) }
            if i % 120 == 0 { print(String(format: "%6.2f  heat %.2f %.2f", now, d.light.heat.x, d.light.heat.y)) }
        }
        guard now >= from, stills.isEmpty || (shot < stills.count && now >= stills[shot] - 0.001) else { continue }
        var picture = EffectsPicture(d.light, genre: genre, juju: juju, scene: d.scene)
        picture.beats = floor.partner.beats
        picture.night = bright < 0.5 ? 1 : 0.25
        picture.person = EffectsPicture.Person(floor.dancer, them, time: now - mirror, isGentle: floor.partner.isGentle)
        let scale = CGFloat(height) / CGFloat(whole.height)
        let commands = renderer.queue.makeCommandBuffer()!
        for (target, layer) in [(back, EffectsRenderer.Layer.back), (front, .front)] {
            let p = MTLRenderPassDescriptor()
            p.colorAttachments[0].texture = target
            (p.colorAttachments[0].loadAction, p.colorAttachments[0].storeAction) = (.clear, .store)
            p.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            let e = commands.makeRenderCommandEncoder(descriptor: p)!
            effects.draw(picture, layer, in: whole, lines: Float(height), into: e)
            e.endEncoding()
        }
        let side = CGFloat(floor.standing.size / DanceSpot.share) * scale, pixels = max(96, Int(side / 16) * 16)
        if easels[pixels] == nil { if easels.count > 4 { easels = [:] }; easels[pixels] = Easel(pixels) }
        renderer.encode(d.scene, pixels: Float(pixels), glow: d.light.glow, into: easels[pixels]!.pass(), commands: commands)
        commands.commit(); commands.waitUntilCompleted()
        precondition(commands.error == nil, "\(commands.error!)")
        context.setFillColor(CGColor(red: 0.9 * bright, green: 0.88 * bright, blue: 0.86 * bright, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let origin = CGPoint(x: CGFloat(-whole.left) * scale, y: CGFloat(-whole.bottom) * scale)
        let index = max(0, Int(((now - mirror) * 30).rounded()))
        if let room, let source = CGImageSourceCreateWithURL(room.appending(path: String(format: "%05d.jpg", index)) as CFURL, nil), let picture = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            context.saveGState()
            context.translateBy(x: origin.x + 0.75 * scale, y: origin.y)
            context.scaleBy(x: -1, y: 1)
            context.draw(picture, in: CGRect(x: 0, y: 0, width: 0.75 * scale, height: scale))
            context.restoreGState()
            if bright < 1 { context.setFillColor(CGColor(gray: 0, alpha: 1 - bright)); context.fill(CGRect(x: 0, y: 0, width: width, height: height)) }
        }
        let all = CGRect(x: 0, y: 0, width: width, height: height)
        context.draw(image(back), in: all)
        context.draw(image(easels[pixels]!.target), in: CGRect(x: origin.x + CGFloat(floor.standing.x) * scale - side / 2, y: origin.y + CGFloat(floor.standing.floor) * scale - side * CGFloat(DanceSpot.feet), width: side, height: side))
        context.draw(image(front), in: all)
        if let sheet {
            sheet.draw(context.makeImage()!, in: CGRect(x: shot * width, y: 0, width: width, height: height))
            shot += 1
        } else { FileHandle.standardOutput.write(Data(bytes: context.data!, count: width * height * 4)) }
    }
    if let sheet { save(sheet.makeImage()!, a[4]) }
case "solo":  // solo out.png pixels genres cast from-to fps [columns]: the main stage with the real choreography, starting at the first <KIND>
    let side = Int(a[5])!, items = genres(a[6]), want = env["KIND"] ?? "helicopter", offsets = a[8].split(separator: ",").map { Double($0)! }
    let easel = Easel(side), sheet = CGContext(data: nil, width: a[4] == "-" ? 1 : side * offsets.count, height: side * items.count, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info.rawValue)!
    for (row, genre) in items.enumerated() {
        let d = Dancer2(a[7], genre, env["TOGETHER"] != nil ? .together : .alone)
        var clock = 0.0, began: Double?, column = 0
        while column < offsets.count, clock < 3600 {
            clock += 1 / 120
            // A song that lifts every fifteen seconds.
            let loud = clock.truncatingRemainder(dividingBy: 15) > 9
            d.step(1 / 120, bands: SIMD3(repeating: loud ? 0.92 : 0.16))
            if began == nil, let m = d.rig.moment, "\(m.kind)" == want { began = clock; FileHandle.standardError.write(Data(String(format: "\(genre) \(want) at %.1f s, strength %.2f\n", clock, m.strength).utf8)) }
            guard let began, clock - began >= offsets[column] - 0.001 else { continue }
            var picture = EffectsPicture(d.light, genre: genre, juju: .alone(bird: d.bird), scene: d.scene)
            (picture.night, picture.beats) = (d.dark ? 1 : 0, clock * 2)
            let commands = renderer.queue.makeCommandBuffer()!
            renderer.encode(d.scene, pixels: Float(side), glow: d.light.glow, effects: picture, into: easel.pass(d.dark ? [0.045, 0.057, 0.085, 1] : [0.914, 0.912, 0.919, 1]), commands: commands)
            commands.commit(); commands.waitUntilCompleted()
            if a[4] == "-" { FileHandle.standardOutput.write(image(easel.target).dataProvider!.data! as Data) }
            else { sheet.draw(image(easel.target), in: CGRect(x: column * side, y: (items.count - 1 - row) * side, width: side, height: side)) }
            column += 1
        }
    }
    if a[4] != "-" { save(sheet.makeImage()!, a[4]) }
case "hands":  // hands <truth.json>: how far the light is from the hand in the picture it's drawn on
    let truth = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: env["POSES"]!))) as! [[String: Any]]
    let joints = BodyPose.Joint.allCases
    let raw = Dictionary(uniqueKeysWithValues: truth.map { row in (row["i"] as! Int, (row["bodies"] as! [[[Double]]]).map { list in
        var pose = BodyPose(); for (j, p) in zip(joints, list) { pose[j] = SIMD3(Float(p[0]), Float(p[1]), Float(p[2])) }; return pose }) })
    for ahead in [-0.05, 0.0, 0.0167, 0.0333, 0.05, 0.0667] {
        var floor = DanceFloor(), them = DancerLight(), off = [Float](), lazy = [Float]()
        floor.isOn = true
        for i in 0..<truth.count - 3 {
            let t = Double(i) / 30
            floor.see(MotionSample(time: t, bodies: raw[i] ?? [], aspect: 0.75))
            _ = them.see(floor.body, at: floor.dancer.time)
            // The hand as it is in the picture taken a little later, from the made-up dancer itself.
            var exact = ScriptedDancer.show, none = SteadyNoise(1)
            (exact.jitter, exact.dropouts) = (0, 0)
            guard let real = exact.pose(at: t + ahead, noise: &none), let before = exact.pose(at: t + ahead - 0.033, noise: &none), floor.body != nil else { continue }
            for (trail, joint) in [(them.hands.0, BodyPose.Joint.leftWrist), (them.hands.1, .rightWrist)] {
                let speed = simd_distance(real.point(joint), before.point(joint)) / 0.033
                guard speed > 0.35, let at = trail.position(at: t + ahead), let body = floor.body, body.sees(joint) else { continue }
                let elbow = joint == .leftWrist ? BodyPose.Joint.leftElbow : .rightElbow
                let hand = real.point(joint) + (real.point(joint) - real.point(elbow)) * 0.28
                off.append(simd_distance(at, hand)); lazy.append(simd_distance(body.point(joint) + (body.point(joint) - body.point(elbow)) * 0.28, hand))
            }
        }
        off.sort(); lazy.sort()
        // In a picture where the person is about 0.55 high, a hand is 0.06.
        func show(_ x: [Float]) -> String { String(format: "%.3f %.3f %.3f", x[x.count / 2], x[x.count * 9 / 10], x[x.count * 99 / 100]) }
        print(String(format: "%3.0f ms ahead: ", ahead * 1000) + "median, nine of ten and 99 of 100 within \(show(off)) of the picture's height. Last joints as they are: \(show(lazy)). \(off.count) hands")
    }
case "safe":  // safe genres cast: flashes, red flashes, faces and jumps, with everything on at once
    let width = 180, height = 320, whole = DanceFrame(picture: 0.75, view: 180.0 / 320), fps = 60
    let back = texture(width, height), front = texture(width, height)
    // A stomp every quarter of a second is more than anybody can dance.
    let busy = env["ONLY"] != nil ? Score(env["ONLY"]!) : Score("stomp@0.2:1:-1,stomp@0.45:1:1,stomp@0.7:1:-1,stomp@0.95:1:1,land@1.2:1,clap@1.45:1,clap@1.7:1,drop@2-2.3:1,cheer@2.6-3:1,land@3.1:1,spin@3.3-3.9:1:1,stomp@4:1,helicopter@4.2-7.2:1:1,land@7.2:1,slide@7.4-7.9:1:-1,freeze@8-9:1,drop@9.1-9.4:1,clap@9.6:1,clap@9.85:1,stomp@10.1:1,land@10.35:1,cheer@10.6-11:1")
    for genre in genres(a[4]) {
        for night in env["DARK"] != nil ? [Float(1)] : [Float(0.25), 1] {
            let d = Dancer2(a[5] + "l", genre, .together)
            var floor = DanceFloor(), them = DancerLight(), noise = SteadyNoise(7), seen = -1, person = ScriptedDancer.show
            person.parts = [.init(act: .party, seconds: 2), .init(act: .jump, seconds: 1.4), .init(act: .claps, seconds: 3), .init(act: .armsUp, seconds: 2), .init(act: .hops, seconds: 3.4), .init(act: .party, seconds: 4)]
            floor.frame = whole; floor.isOn = true
            var light = [[Float]](), red = [[Float]](), isRed = [[Bool]](), last = [Float](), jump: Float = 0, jumped = 0.0, faces = SIMD2<Float>.zero, worst = SIMD2<Float>.zero, frames: Float = 0
            let room: Float = night < 0.5 ? 0.62 : 0.10
            for i in 0..<12 * fps {
                let now = Double(i) / Double(fps), sample = Int(((now - 0.065) * 30).rounded(.down))
                while seen < sample {
                    seen += 1
                    floor.see(MotionSample(time: Double(seen) / 30, bodies: person.pose(at: Double(seen) / 30, noise: &noise).map { [$0] } ?? [], aspect: 0.75))
                    d.light.see(them.see(floor.body, at: floor.dancer.time), of: floor.dancer, juju: busy.moment(at: now), genre: genre)
                }
                floor.advance(to: now, levels: nil)
                let juju = EffectsPlace.beside(floor.standing, bird: d.bird)
                d.step(1 / Double(fps), partner: floor.partner, moment: .some(busy.moment(at: now)), heat: 1, place: juju, person: 1)
                var picture = EffectsPicture(d.light, genre: genre, juju: juju, scene: d.scene)
                (picture.beats, picture.night) = (floor.partner.beats, night)
                picture.person = .init(floor.dancer, them, time: now - 0.05)
                let commands = renderer.queue.makeCommandBuffer()!
                for (target, layer) in [(back, EffectsRenderer.Layer.back), (front, .front)] {
                    let p = MTLRenderPassDescriptor()
                    p.colorAttachments[0].texture = target
                    (p.colorAttachments[0].loadAction, p.colorAttachments[0].storeAction) = (.clear, .store)
                    p.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
                    let e = commands.makeRenderCommandEncoder(descriptor: p)!
                    effects.draw(picture, layer, in: whole, lines: Float(height), into: e)
                    e.endEncoding()
                }
                commands.commit(); commands.waitUntilCompleted()
                var one = [UInt8](repeating: 0, count: width * height * 4), two = one
                back.getBytes(&one, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
                front.getBytes(&two, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
                var y = [Float](repeating: 0, count: width * height), r = y, saturated = [Bool](repeating: false, count: y.count), alpha = y
                func linear(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
                for k in y.indices {
                    let a1 = Float(one[k * 4 + 3]) / 255, a2 = Float(two[k * 4 + 3]) / 255
                    func channel(_ c: Int) -> Float { linear(min(1, (room * (1 - a1) + Float(one[k * 4 + c]) / 255) * (1 - a2) + Float(two[k * 4 + c]) / 255)) }
                    let (B, G, R) = (channel(0), channel(1), channel(2))
                    (y[k], r[k], saturated[k], alpha[k]) = (0.2126 * R + 0.7152 * G + 0.0722 * B, max(0, R - G - B) * 320, R / max(0.001, R + G + B) >= 0.8, 1 - (1 - a1) * (1 - a2))
                }
                if !last.isEmpty {
                    let change = zip(alpha, last).reduce(Float(0)) { $0 + abs($1.0 - $1.1) } / Float(alpha.count)
                    if change > jump { (jump, jumped) = (change, now) }
                }
                last = alpha
                light.append(y); red.append(r); isRed.append(saturated)
                // How much light lies on either face.
                for (n, centre) in [(0, SIMD4(floor.dancer.head.x, floor.dancer.head.y, floor.dancer.headSize * 0.42, floor.dancer.headSize * 0.55)), (1, SIMD4(picture.face.x, picture.face.y, picture.face.z * 0.62, picture.face.w * 0.62))] {
                    var sum: Float = 0, count: Float = 0
                    for py in 0..<height { for px in 0..<width {
                        let q = SIMD2((Float(px) + 0.5) / Float(height) * whole.height + whole.left, (1 - (Float(py) + 0.5) / Float(height)) * whole.height + whole.bottom)
                        let e = (q - SIMD2(centre.x, centre.y)) / SIMD2(centre.z, centre.w)
                        if simd_length_squared(e) < 1 { count += 1; sum += n == 0 ? alpha[py * width + px] : Float(two[(py * width + px) * 4 + 3]) / 255 }
                    } }
                    if count > 0 { faces[n] += sum / count; worst[n] = max(worst[n], sum / count) }
                }
                frames += 1
            }
            // A flash is a pair of opposing changes of a tenth of full brightness, with the darker one below 0.8.
            func share(_ series: [[Float]], step: Float, only: ((Int, Int) -> Bool)?) -> Float {
                var perWindow = [Int](repeating: 0, count: series.count)
                for k in 0..<width * height {
                    var extreme = series[0][k], rising = 0, turns = [Int]()
                    for f in 1..<series.count {
                        let v = series[f][k]
                        if rising >= 0, v > extreme || rising == 0 && v > extreme { extreme = v }
                        if rising > 0 {
                            if extreme - v >= step { if only?(f, k) ?? (min(v, extreme) < 0.8) { turns.append(f) }; (extreme, rising) = (v, -1) }
                        } else if rising < 0 {
                            if v < extreme { extreme = v }
                            if v - extreme >= step { if only?(f, k) ?? (min(v, extreme) < 0.8) { turns.append(f) }; (extreme, rising) = (v, 1) }
                        } else if abs(v - series[0][k]) >= step { rising = v > series[0][k] ? 1 : -1; extreme = v; turns.append(f) }
                    }
                    // More than three flashes are more than six changes within a second.
                    guard turns.count > 6 else { continue }
                    var hit = Set<Int>()
                    for t in 6..<turns.count where turns[t] - turns[t - 6] < fps { hit.insert(turns[t]) }
                    for f in hit { for g in f..<min(series.count, f + 12) { perWindow[g] += 1 } }
                }
                return Float(perWindow.max()!) / Float(width * height)
            }
            let flash = share(light, step: 0.1, only: nil), redder = share(red, step: 20, only: { f, k in isRed[f][k] || isRed[f - 1][k] })
            print(String(format: "%-11@ %@ flashing %4.1f%% of the picture, red %4.1f%%, on their face %.2f (at most %.2f), on Juju's %.2f (%.2f), largest step %.3f at %.2f s", "\(genre)" as NSString, night < 0.5 ? "bright" : "dark  ", flash * 100, redder * 100, faces.x / frames, worst.x, faces.y / frames, worst.y, jump, jumped))
        }
    }
case "cost":  // cost genres: a frame of Dance with me on a phone, with and without the light, in turns
    let lines = 1704, wide = 786, whole = DanceFrame(picture: 0.75, view: Float(wide) / Float(lines))
    let easel = Easel(576), full = (texture(wide, lines), texture(wide, lines)), coarse = (texture(wide * 6 / 10, lines * 6 / 10), texture(wide * 6 / 10, lines * 6 / 10))
    func run(_ body: (any MTLCommandBuffer) -> Void) -> Double {
        let c = renderer.queue.makeCommandBuffer()!
        for _ in 0..<6 { body(c) }
        c.commit(); c.waitUntilCompleted()
        return (c.gpuEndTime - c.gpuStartTime) * 1000 / 6
    }
    for genre in genres(a[4]) {
        let d = Dancer2("sl", genre, .together), score = Score("land@0.6:1,cheer@0.9-1.4:1,helicopter@1.5-3:1:1")
        var floor = DanceFloor(), them = DancerLight(), noise = SteadyNoise(7), seen = -1, person = ScriptedDancer.show
        person.parts = [.init(act: .party, seconds: 6)]
        floor.frame = whole; floor.isOn = true
        var line = "\(genre)".padding(toLength: 12, withPad: " ", startingAt: 0)
        for (name, heat, until) in [("warm", Float(0.35), 0.5), ("hot", 1, 0.5), ("everything", 1, 2.4)] {
            var now = Double(max(0, seen)) / 30
            while now < until + 1 {
                now += 1 / 60
                while seen < Int((now - 0.065) * 30) { seen += 1; floor.see(MotionSample(time: Double(seen) / 30, bodies: [person.pose(at: Double(seen) / 30, noise: &noise)!], aspect: 0.75)); _ = them.see(floor.body, at: floor.dancer.time) }
                floor.advance(to: now, levels: nil)
                d.step(1 / 60, partner: floor.partner, moment: .some(name == "everything" ? score.moment(at: now - 1) : nil), heat: heat, place: .beside(floor.standing, bird: false), person: heat)
            }
            var picture = EffectsPicture(d.light, genre: genre, juju: .beside(floor.standing, bird: false), scene: d.scene)
            picture.person = .init(floor.dancer, them, time: now - 0.05)
            func layers(_ c: any MTLCommandBuffer, _ amount: Float) {
                picture.amount = amount
                let size = amount < 1 ? coarse : full
                for (target, layer) in [(size.0, EffectsRenderer.Layer.back), (size.1, .front)] {
                    let p = MTLRenderPassDescriptor()
                    p.colorAttachments[0].texture = target
                    (p.colorAttachments[0].loadAction, p.colorAttachments[0].storeAction) = (.clear, .store)
                    let e = c.makeRenderCommandEncoder(descriptor: p)!
                    effects.draw(picture, layer, in: whole, lines: Float(target.height), into: e)
                    e.endEncoding()
                }
            }
            func juju(_ c: any MTLCommandBuffer, _ glow: DanceEffects.Glow) { renderer.encode(d.scene, pixels: 576, glow: glow, into: easel.pass(), commands: c) }
            var today = [Double](), extra = [Double](), thin = [Double]()
            _ = run { layers($0, 1) }
            for _ in 0..<9 {
                let plain = run { juju($0, .init()) }
                today.append(plain)
                extra.append(run { juju($0, d.light.glow); layers($0, 1) } - plain)
                thin.append(run { juju($0, d.light.glow); layers($0, 0.2) } - plain)
            }
            func middle(_ x: [Double]) -> Double { x.sorted()[x.count / 2] }
            line += String(format: "  %@ %+.2f (thinned %+.2f)", name, middle(extra), middle(thin))
            if name == "everything" { line += String(format: "  Juju alone %.2f ms", middle(today)) }
        }
        print(line)
    }
default: fatalError("alone, duet, solo, hands, safe or cost")
}
