// Looks at single moves without an app or a person.
// moves sheet <out.png> <stereo|chirp> <move,move…> [frames] [pixels] [from] [to]   one row for each move, seconds are optional
// A name like lead:robot is led for six seconds. step:wave and step:jump are the moves, wave and jump the answers.
// moves film  <stereo|chirp> <move> <seconds> <pixels> [label]                        raw BGRA, 60 a second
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
    func bytes(_ scene: CompanionScene, clear: SIMD3<Double> = [0.86, 0.85, 0.84]) -> Data {
        let p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = color
        p.colorAttachments[0].resolveTexture = target
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].storeAction = .multisampleResolve
        p.colorAttachments[0].clearColor = MTLClearColorMake(clear.x, clear.y, clear.z, 1)
        p.depthAttachment.texture = depth
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.clearDepth = 1
        let commands = renderer.queue.makeCommandBuffer()!
        renderer.encode(scene, pixels: Float(pixels), into: p, commands: commands)
        commands.commit()
        commands.waitUntilCompleted()
        var all = Data(count: pixels * pixels * 4)
        all.withUnsafeMutableBytes { target.getBytes($0.baseAddress!, bytesPerRow: pixels * 4, from: MTLRegionMake2D(0, 0, pixels, pixels), mipmapLevel: 0) }
        return all
    }
    func image(_ scene: CompanionScene) -> CGImage {
        CGImage(width: pixels, height: pixels, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pixels * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                provider: CGDataProvider(data: bytes(scene) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}

/// Runs one move from its first moment and hands out every frame, 120 a second.
@MainActor func perform(_ move: String, _ character: CompanionLook.Character, seconds: Double, tempo: Double = 2, each: (Double, CompanionScene) -> Void) {
    var rig = CompanionRig()
    let look = CompanionLook(character: character), motion = CompanionMotion(), lead = 1.0
    let parts = move.split(separator: "@"), name = String(parts[0]), turn = parts.count > 1 ? Float(parts[1])! : 0
    for i in 0..<Int((lead + seconds) * 120) {
        let t = Double(i) / 120
        // The main stage gets there by a heart, the dance for two by a cue.
        let isSolo = name == "solo"
        let pose = CompanionMotion.Pose(state: .playing, isLoving: isSolo && t < 0.2, energy: 0.6, tint: Color(hue: 0.58, saturation: 0.5, brightness: 0.94))
        motion.advance(to: Date(timeIntervalSinceReferenceDate: t), pose: pose, sound: 0)
        var frame = CompanionFrame(motion, tint: motion.tint, isDark: false, pose: pose)
        frame.genre = .pop
        frame.turn = turn
        if !isSolo { frame.partner = partner(name, at: t - lead, beats: t * tempo, tempo: Float(tempo)) }
        let scene = rig.step(frame, look: look)
        if t >= lead { each(t - lead, scene) }
    }
}

@MainActor func partner(_ name: String, at t: Double, beats: Double, tempo: Float) -> DancePartner {
    var p = DancePartner()
    (p.beats, p.tempo, p.energy) = (beats, tempo, 0.3)
    // “lead:robot” is led for six seconds, about as fast as people do it.
    if name.hasPrefix("lead:"), let step = CompanionStep(rawValue: String(name.dropFirst(5))) {
        if t >= 0 { p.cue = .init(id: 1, reply: .follow(step)) }
        p.lead = t < 6 ? step.loop.map { $0.cycles > 1 ? 1.5 : 0 } ?? 0 : nil
    }
    if t >= 0, let reply = replies[name] ?? CompanionStep(rawValue: name.replacingOccurrences(of: "step:", with: "")).map(DancePartner.Reply.step) { p.cue = .init(id: 1, reply: reply) }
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
        func range(_ s: CompanionScene, bird: Bool) -> (low: Float, high: Float, side: Float) {
            var low: Float = 9, high: Float = -9, side: Float = 0
            func smooth(_ x: Float) -> Float { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }
            for (p, material) in points {
                var q: SIMD4<Float>
                let foot = p.x < 0 ? s.left : s.right
                if material == 2 { q = foot * SIMD4(p, 1) } else {
                    let size = SIMD3(1 + 0.34 * s.body.x, 1 - s.body.x, 1 + 0.34 * s.body.x)
                    q = s.transform * SIMD4(p * size - SIMD3(0, 0.52, 0), 1)
                    if !bird, material == 0, p.y < 0.56 {
                        let dance = s.detail.y * (1 - smooth(s.move.y / 0.68)), band = SIMD2<Float>(0.146, 0.381) * (1 - dance) + SIMD2<Float>(0.196, 0.528) * dance
                        let a = smooth((abs(p.x) - (0.098 + (0.073 - 0.098) * dance)) / band.x), b = smooth((p.y - (0.049 + (0.032 - 0.049) * dance)) / band.y)
                        let inner = s.middle * SIMD4(p, 1), outer = foot * SIMD4(p, 1), base = inner + (outer - inner) * a
                        q = base + (q - base) * b
                    }
                }
                let zoom = 1.15 * 0.932 * 7.5 / (7.5 - q.z)
                low = min(low, q.y); high = max(high, (q.y - 0.026) * zoom); side = max(side, abs(q.x) * zoom)
            }
            return (low, high, side)
        }
    }
    for character in CompanionLook.Character.allCases {
        let model = Model(root.appending(path: "Mai/Resources/Companion/\(character.rawValue).pack"))
        for step in CompanionStep.allCases where step.suited(bird: character == .chirp) == step {
            var low: (Float, Double) = (9, 0), high: Float = -9, side: Float = 0, i = 0
            perform(step.rawValue, character, seconds: 4.6) { t, scene in
                i += 1
                guard i.isMultiple(of: 4) else { return }
                let r = model.range(scene, bird: character == .chirp)
                if r.low < low.0 { low = (r.low, t) }
                high = max(high, r.high); side = max(side, r.side)
            }
            let flag = (low.0 < -0.545 ? "  THROUGH THE FLOOR" : "") + (high > 0.995 ? "  OUT AT THE TOP" : "") + (side > 0.995 ? "  OUT AT THE SIDE" : "")
            print(String(format: "%@ %@ lowest %.3f at %.2f s, top %.2f, side %.2f%@", character.rawValue, step.rawValue.padding(toLength: 12, withPad: " ", startingAt: 0), low.0, low.1, high, side, flag))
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
        perform(move, .init(rawValue: a[3])!, seconds: to + 0.01) { t, scene in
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
