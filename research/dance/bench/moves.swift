// Looks at single moves without an app or a person.
// moves sheet <out.png> <stereo|chirp> <move,move…> [frames] [pixels] [from] [to]   one row for each move, seconds are optional
// A name like lead:robot is led for six seconds. step:wave and step:jump are the moves, wave and jump the answers.
// moves floor [move]                                                                every point against the floor and the picture
// moves edges <move>                                                                   how much air is left in the square, counted in pixels
// BPM=128 in front of either plays it at that tempo.
// moves film  <stereo|chirp> <move> <seconds> <pixels> [label]                        raw BGRA, 60 a second
// BPM=170 plays another song, SHOES=1 only shows the feet, twice as large.
import AppKit
import Foundation
import ImageIO
import Metal
import simd
import SwiftUI
import UniformTypeIdentifiers

enum AgentState: Equatable, Sendable { case idle, playing, paused, listening, thinking, speaking }

final class Offscreen {
    let renderer: CompanionRenderer, pixels: Int
    private let color, depth, target: any MTLTexture
    init(_ renderer: CompanionRenderer, pixels: Int) {
        (self.renderer, self.pixels) = (renderer, pixels)
        func texture(_ f: MTLPixelFormat, _ samples: Int, _ mode: MTLStorageMode) -> any MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: pixels, height: pixels, mipmapped: false)
            d.usage = samples > 1 ? .renderTarget : [.renderTarget, .shaderRead]
            d.storageMode = mode
            if samples > 1 { d.textureType = .type2DMultisample; d.sampleCount = samples }
            return renderer.device.makeTexture(descriptor: d)!
        }
        color = texture(CompanionRenderer.format, CompanionRenderer.samples, .memoryless)
        depth = texture(.depth32Float, CompanionRenderer.samples, .memoryless)
        target = texture(CompanionRenderer.format, 1, .shared)
    }
    /// Seconds the last picture took on the GPU.
    private(set) var cost = 0.0
    func bytes(_ scene: CompanionScene, clear: SIMD3<Double> = isInSpace ? [0.05, 0.06, 0.13] : isDark ? [0.17, 0.16, 0.18] : [0.86, 0.85, 0.84], alpha: Double = 1) -> Data {
        let p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = color
        p.colorAttachments[0].resolveTexture = target
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].storeAction = .multisampleResolve
        p.colorAttachments[0].clearColor = MTLClearColorMake(clear.x * alpha, clear.y * alpha, clear.z * alpha, alpha)
        p.depthAttachment.texture = depth
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.clearDepth = 1
        let commands = renderer.queue.makeCommandBuffer()!
        renderer.encode(scene, pixels: Float(pixels), into: p, commands: commands)
        commands.commit()
        commands.waitUntilCompleted()
        cost = commands.gpuEndTime - commands.gpuStartTime
        var all = Data(count: pixels * pixels * 4)
        all.withUnsafeMutableBytes { target.getBytes($0.baseAddress!, bytesPerRow: pixels * 4, from: MTLRegionMake2D(0, 0, pixels, pixels), mipmapLevel: 0) }
        return all
    }
    func image(_ scene: CompanionScene) -> CGImage {
        let all = whole(scene)
        guard ProcessInfo.processInfo.environment["SHOES"] != nil else { return all }
        return all.cropping(to: CGRect(x: pixels / 4, y: pixels * 45 / 100, width: pixels / 2, height: pixels / 2))!
    }
    private func whole(_ scene: CompanionScene) -> CGImage {
        CGImage(width: pixels, height: pixels, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pixels * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                provider: CGDataProvider(data: bytes(scene) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}

/// SPACE=1 is out there, with a helmet and in the light of a world.
let isInSpace = ProcessInfo.processInfo.environment["SPACE"] != nil
/// DARK=1 is a dark room, and CUT=1.8 breaks the move off after so many seconds with another one.
let isDark = ProcessInfo.processInfo.environment["DARK"] != nil, cut = ProcessInfo.processInfo.environment["CUT"].flatMap(Double.init)

/// STAGE=idle or STAGE=playing is the main stage after somebody asked for the move, without music or with it. The camera is closer without.
let stage = ProcessInfo.processInfo.environment["STAGE"]

/// Runs one move from its first moment and hands out every frame, 120 a second.
@MainActor func perform(_ move: String, _ character: CompanionLook.Character, seconds: Double, tempo: Double = Double(ProcessInfo.processInfo.environment["BPM"] ?? "120")! / 60, each: (Double, CompanionScene) -> Void) {
    var rig = CompanionRig(), space = CompanionSpace.room
    if isInSpace { (space.amount, space.hasHelmet, space.margin) = (1, true, CompanionSpace.wide) }
    let look = CompanionLook(character: character), motion = CompanionMotion(), lead = 1.0
    let parts = move.split(separator: "@"), name = String(parts[0]), turn = parts.count > 1 ? Float(parts[1])! : 0
    for i in 0..<Int((lead + seconds) * 120) {
        let t = Double(i) / 120
        // The main stage gets there by a heart, the dance for two by a cue.
        let isSolo = name == "solo"
        let pose = CompanionMotion.Pose(state: stage == "idle" ? .idle : .playing, isLoving: isSolo && t < 0.2, energy: 0.6, tint: Color(hue: 0.58, saturation: 0.5, brightness: 0.94))
        motion.advance(to: Date(timeIntervalSinceReferenceDate: t), pose: pose, sound: 0)
        var frame = CompanionFrame(motion, isDark: isDark, pose: pose)
        frame.genre = .pop
        frame.turn = turn
        if stage != nil, let step = CompanionStep(rawValue: name) { (frame.trick, frame.trickStep) = (t < lead ? 1 : Float(min(1, (t - lead) / step.seconds)), step) }
        else if !isSolo { frame.partner = partner(name, at: t - lead, beats: t * tempo, tempo: Float(tempo)) }
        let scene = rig.step(frame, look: look, in: space)
        if t >= lead { each(t - lead, scene) }
    }
}

@MainActor func partner(_ name: String, at t: Double, beats: Double, tempo: Float) -> DancePartner {
    var p = DancePartner()
    (p.beats, p.tempo, p.energy) = (beats, tempo, 0.3)
    // ROOM=0.08,0.3 is a place next to the left edge. SIDE=-1 mirrors the move.
    if let room = ProcessInfo.processInfo.environment["ROOM"]?.split(separator: ",").compactMap({ Float($0) }), room.count == 2 { p.room = SIMD2(room[0], room[1]) }
    let side = Float(ProcessInfo.processInfo.environment["SIDE"] ?? "1")!
    // “lead:robot” is led for six seconds, about as fast as people do it.
    if name.hasPrefix("lead:"), let step = CompanionStep(rawValue: String(name.dropFirst(5))) {
        if t >= 0 { p.cue = .init(id: 1, reply: .follow(step)) }
        p.lead = t < 6 ? step.loop.map { $0.cycles > 1 ? 1.5 : 0 } ?? 0 : nil
    }
    if t >= 0, let reply = replies[name] ?? CompanionStep(rawValue: name.replacingOccurrences(of: "step:", with: "")).map(DancePartner.Reply.step) { p.cue = .init(id: 1, reply: reply, side: side) }
    if let cut, t >= cut { p.cue = .init(id: 2, reply: .step(.twist), side: side) }
    return p
}
let replies: [String: DancePartner.Reply] = ["jump": .jump, "spin": .spin, "clap": .clap, "wave": .wave, "low": .low, "cheer": .cheer, "dizzy": .dizzy, "greet": .greet,
                                             "invite": .invite, "hop": .hop]

let a = CommandLine.arguments, root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MAI"]!)
let device = MTLCreateSystemDefaultDevice()!
let renderer = try CompanionRenderer(device: device, library: device.makeLibrary(URL: URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHADERS"] ?? "/tmp/mai-dance-bench/companion.metallib")),
                                     stereoURL: root.appending(path: "Mai/Resources/Companion/stereo.pack"), chirpURL: root.appending(path: "Mai/Resources/Companion/chirp.pack"))
if a[1] == "floor" {
    // The lowest and the highest point of the real model in every move, skinned the way Companion.metal does it.
    struct Model {
        var points: [(p: SIMD3<Float>, material: Int)] = []
        init(_ url: URL) {
            let data = try! Data(contentsOf: url), count = Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
            data.withUnsafeBytes { raw in
                for i in 0..<count {
                    let at = 16 + 16 * i
                    func half(_ k: Int) -> Float { Float(raw.loadUnaligned(fromByteOffset: at + 2 * k, as: Float16.self)) }
                    points.append((SIMD3(half(0), half(1), half(2)), Int(half(7).rounded())))
                }
            }
        }
        func range(_ s: CompanionScene) -> (low: Float, high: Float, left: Float, right: Float) {
            var low: Float = 9, high: Float = -9, left: Float = 9, right: Float = -9
            func smooth(_ x: Float) -> Float { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }
            for (p, material) in points {
                var q: SIMD4<Float>
                let foot = p.x < 0 ? s.left : s.right, bird = s.move.x > 0
                if material == 2 { q = foot * SIMD4(p, 1) } else {
                    let size = SIMD3(1 + 0.34 * s.body.x, 1 - s.body.x, 1 + 0.34 * s.body.x)
                    var on = p * size
                    // The limbo, as arch() bends it. What's stiff is close enough.
                    if s.bend.x > 0 {
                        let c = on * SIMD3(1 + 0.12 * s.bend.y, 1 + 0.10 * s.bend.y, 1 - s.bend.y), a = s.bend.x * min(1, max(0, (c.y - 0.2) / 0.7)), r = 0.7 / s.bend.x
                        let along = SIMD3(0, cos(a), -sin(a)), front = SIMD3(0, sin(a), cos(a))
                        on = SIMD3(c.x, min(c.y, 0.2), 0) + r * SIMD3(0, sin(a), cos(a) - 1) + max(0, c.y - 0.9) * along + c.z * front
                    }
                    q = s.transform * SIMD4(on - SIMD3(0, 0.52, 0), 1)
                    if !bird, material == 0, p.y < 0.56 {
                        let dance = s.detail.y * (1 - smooth(s.move.y / 0.68)), band = SIMD2<Float>(0.146, 0.381) * (1 - dance) + SIMD2<Float>(0.196, 0.528) * dance
                        let a = smooth((abs(p.x) - (0.098 + (0.073 - 0.098) * dance)) / band.x), b = smooth((p.y - (0.049 + (0.032 - 0.049) * dance)) / band.y)
                        let inner = s.middle * SIMD4(p, 1), outer = foot * SIMD4(p, 1), base = inner + (outer - inner) * a
                        q = base + (q - base) * b
                    }
                }
                if s.flex.x > 0, bird ? material != 2 : true {
                    // Bent, and soft where it lies.
                    let on: SIMD3<Float>? = material == 1 ? SIMD3(p.x < 0 ? -0.56 : 0.56, 0.492, 0.035) : material == 3 ? SIMD3(0, 0.529, 0.40) : nil
                    q = s.bent(p, riding: on).columns.3
                    let h = q.y + 0.52
                    if material == 0 { q.y += s.flex.x * 0.5 * ((h * h + s.flex.y * s.flex.y).squareRoot() - h) }
                }
                let zoom = (1.15 + 0.035 * s.move.x) * (1 - 0.068 * s.detail.y) * 7.5 / (7.5 - q.z)
                // The camera of the limbo looks down a little, so the floor in front is lower.
                low = min(low, q.y + q.z * s.bend.z); high = max(high, (q.y - 0.026 - 0.027 * s.move.x) * zoom); left = min(left, q.x * zoom); right = max(right, q.x * zoom)
            }
            return (low, high, left, right)
        }
    }
    for character in CompanionLook.Character.allCases {
        let model = Model(root.appending(path: "Mai/Resources/Companion/\(character.rawValue).pack"))
        for step in CompanionStep.allCases where step.suited(bird: character == .chirp) == step && (a.count < 3 || a[2] == step.rawValue) {
            var low: (Float, Double) = (9, 0), high: Float = -9, left: Float = 9, right: Float = -9, i = 0
            perform(step.rawValue, character, seconds: 4.6) { t, scene in
                i += 1
                guard i.isMultiple(of: 4) else { return }
                let r = model.range(scene)
                if r.low < low.0 { low = (r.low, t) }
                high = max(high, r.high); left = min(left, r.left); right = max(right, r.right)
            }
            let flag = (low.0 < -0.545 ? "  THROUGH THE FLOOR" : "") + (high > 0.995 ? "  OUT AT THE TOP" : "") + (max(-left, right) > 0.995 ? "  OUT AT THE SIDE" : "")
            print(String(format: "%@ %@ lowest %.3f at %.2f s, top %.2f, from %.2f to %.2f%@", character.rawValue, step.rawValue.padding(toLength: 12, withPad: " ", startingAt: 0), low.0, low.1, high, left, right, flag))
        }
    }
} else if a[1] == "try" {
    // try <out> <pitch:eyes:spread:up>…   the trunk at eight points of its circle, the whole body tipped back, eyes moved up and apart.
    let rows = a.dropFirst(3).map { $0.split(separator: ":").map { Float($0)! } }, pixels = 220, screen = Offscreen(renderer, pixels: 440)
    let context = CGContext(data: nil, width: 8 * pixels, height: rows.count * pixels, bitsPerComponent: 8, bytesPerRow: 8 * pixels * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    for (row, v) in rows.enumerated() {
        var base = CompanionScene()
        perform("greet", .stereo, seconds: 0.01) { _, s in base = s }
        for i in 0..<8 {
            var s = base
            let angle = Float(i) * .pi / 4, q = simd_quatf(angle: v[0], axis: SIMD3(1, 0, 0))
            s.transform = simd_float4x4(q); s.transform.columns.3 = SIMD4(0, 0.16, 0, 1)
            var down = matrix_identity_float4x4; down.columns.3 = SIMD4(0, -0.52, 0, 1)
            (s.left, s.right, s.middle) = (s.transform * down, s.transform * down, s.transform * down)
            s.trunk = SIMD4(-sin(angle), v[3] - cos(angle), 1, 1); s.move.y = 1
            s.face.w += v[1]
            for k in [0, 1] { s.strokes[k].x -= v[2] }
            for k in [3, 4] { s.strokes[k].x += v[2] }
            context.draw(screen.image(s), in: CGRect(x: i * pixels, y: (rows.count - 1 - row) * pixels, width: pixels, height: pixels))
        }
    }
    let file = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[2]) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(file, context.makeImage()!, nil); CGImageDestinationFinalize(file)
} else if a[1] == "edges" {
    // edges <move> [pixels]   how much of the square stays free around everything solid in it, over the whole move, in hundredths of its width.
    // LIST=0.1 also says it every tenth of a second.
    let screen = Offscreen(renderer, pixels: a.count > 3 ? Int(a[3])! : 600), n = screen.pixels
    for character in CompanionLook.Character.allCases {
        var air = SIMD4<Int>(repeating: n), at = SIMD4<Double>.zero, i = 0
        perform(a[2], character, seconds: 9.8) { t, scene in
            i += 1
            guard i.isMultiple(of: 2) else { return }
            var now = SIMD4<Int>(repeating: n)
            screen.bytes(scene, alpha: 0).withUnsafeBytes { all in
                // Shadows let the room through, the coat doesn't.
                for y in 0..<n { for x in 0..<n where all[(y * n + x) * 4 + 3] > 236 { now = pointwiseMin(now, SIMD4(x, n - 1 - x, y, n - 1 - y)) } }
            }
            if let list = ProcessInfo.processInfo.environment["LIST"].flatMap(Double.init), Int(t / list) != Int((t - 1.0 / 60) / list) { print(String(format: "   %.2f s  left %.1f  right %.1f  top %.1f", t, Double(now.x) * 100 / Double(n), Double(now.y) * 100 / Double(n), Double(now.z) * 100 / Double(n))) }
            for k in 0..<4 where now[k] < air[k] { (air[k], at[k]) = (now[k], t) }
        }
        let free = (0..<4).map { String(format: "%@ %.1f at %.2f s", ["left", "right", "top", "bottom"][$0], Double(air[$0]) * 100 / Double(n), at[$0]) }
        print(character.rawValue.padding(toLength: 7, withPad: " ", startingAt: 0), free.joined(separator: ", "), air.min() == 0 ? "  CUT OFF" : "")
    }
} else if a[1] == "cost" {
    // cost <move> [pixels]   what a frame in the middle of it takes the GPU. SHADERS can point to an older build.
    let screen = Offscreen(renderer, pixels: a.count > 3 ? Int(a[3])! : 1200)
    for character in CompanionLook.Character.allCases {
        var all = [Double](), i = 0
        for _ in 0..<3 {
            perform(a[2], character, seconds: 3.6) { t, scene in
                i += 1
                if t > 1, i.isMultiple(of: 3) { _ = screen.bytes(scene); all.append(screen.cost * 1000) }
            }
        }
        all.sort()
        print(character.rawValue, a[2], String(format: "median %.3f ms, 90 %% under %.3f ms, %d frames", all[all.count / 2], all[all.count * 9 / 10], all.count))
    }
} else if a[1] == "film" {
    let pixels = Int(a[5])!, screen = Offscreen(renderer, pixels: pixels), label = a.count > 6 ? a[6] : a[3]
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    var i = 0
    perform(a[3], .init(rawValue: a[2])!, seconds: Double(a[4])!) { _, scene in
        if i.isMultiple(of: 2) {
            context.draw(screen.image(scene), in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
            (label as NSString).draw(at: CGPoint(x: 14, y: pixels - 34), withAttributes: [.font: NSFont.systemFont(ofSize: 20, weight: .semibold), .foregroundColor: NSColor(white: 0.2, alpha: 1)])
            FileHandle.standardOutput.write(Data(bytes: context.data!, count: pixels * pixels * 4))
        }
        i += 1
    }
} else {
    let moves = a[4].split(separator: ",").map(String.init), count = a.count > 5 ? Int(a[5])! : 12, pixels = a.count > 6 ? Int(a[6])! : 180
    let from = a.count > 7 ? Double(a[7])! : 0, to = a.count > 8 ? Double(a[8])! : 3
    let label = 18, width = count * pixels, height = moves.count * (pixels + label), screen = Offscreen(renderer, pixels: pixels * 2)
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: width, height: height)); context.interpolationQuality = .high
    for (row, move) in moves.enumerated() {
        var column = 0
        let y = height - (row + 1) * (pixels + label)
        perform(move, .init(rawValue: a[3])!, seconds: to + 0.02) { t, scene in
            guard column < count, t >= from + (to - from) * Double(column) / Double(max(1, count - 1)) - 0.0001 else { return }
            context.draw(screen.image(scene), in: CGRect(x: column * pixels, y: y, width: pixels, height: pixels))
            column += 1
        }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        ("\(a[3]) \(move)  \(from)–\(to) s" as NSString).draw(at: CGPoint(x: 4, y: y + pixels + 1), withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)])
        NSGraphicsContext.restoreGraphicsState()
    }
    let file = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[2]) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(file, context.makeImage()!, nil); CGImageDestinationFinalize(file)
}
