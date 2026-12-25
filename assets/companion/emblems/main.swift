// Renders the genre reveals offscreen with the real rig, renderer and shaders. Run it with film.sh.
import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd
import SwiftUI
import UniformTypeIdentifiers

enum AgentState: Equatable, Sendable { case idle, playing, paused, listening, thinking, speaking }

final class Stage {
    let renderer: CompanionRenderer, pixels: Int
    private let color, depth: any MTLTexture
    let target: any MTLTexture
    var aura: AuraField?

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

    func encode(_ scene: CompanionScene, clear: SIMD4<Double>, into commands: any MTLCommandBuffer) {
        let p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = color
        p.colorAttachments[0].resolveTexture = target
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].storeAction = .multisampleResolve
        p.colorAttachments[0].clearColor = MTLClearColorMake(clear.x, clear.y, clear.z, clear.w)
        p.depthAttachment.texture = depth
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.storeAction = .dontCare
        p.depthAttachment.clearDepth = 1
        if scene.emblem.y > 0, aura == nil { aura = AuraField(renderer.device, pixels: pixels) }
        renderer.encode(scene, pixels: Float(pixels), aura: aura, into: p, commands: commands)
    }

    func draw(_ scene: CompanionScene, clear: SIMD4<Double>) {
        let c = renderer.queue.makeCommandBuffer()!
        encode(scene, clear: clear, into: c)
        c.commit()
        c.waitUntilCompleted()
        precondition(c.error == nil, "\(c.error!)")
    }

    var bytes: [UInt8] {
        var all = [UInt8](repeating: 0, count: pixels * pixels * 4)
        target.getBytes(&all, bytesPerRow: pixels * 4, from: MTLRegionMake2D(0, 0, pixels, pixels), mipmapLevel: 0)
        return all
    }
}

struct Sheet {
    let cell, columns, rows: Int
    var bytes: [UInt8]
    init(cell: Int, columns: Int, rows: Int) {
        (self.cell, self.columns, self.rows) = (cell, columns, rows)
        bytes = [UInt8](repeating: 255, count: cell * cell * columns * rows * 4)
    }
    mutating func place(_ image: [UInt8], _ x: Int, _ y: Int) {
        for row in 0..<cell {
            let to = ((y * cell + row) * columns + x) * cell * 4
            bytes.replaceSubrange(to..<(to + cell * 4), with: image[(row * cell * 4)..<((row + 1) * cell * 4)])
        }
    }
    func save(_ path: String) {
        let w = cell * columns, h = cell * rows
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info,
                            provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil,
                            shouldInterpolate: false, intent: .defaultIntent)!
        let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(d, image, nil)
        CGImageDestinationFinalize(d)
    }
}

/// Plays the real motion and rig, 120 steps a second.
@MainActor
final class Actor {
    static let tint = Color(hue: 0.58, saturation: 0.50, brightness: 0.94)
    let motion = CompanionMotion(), dark: Bool, look: CompanionLook
    var rig = CompanionRig(), scene = CompanionScene(), genre = CompanionGenre.unmarked
    private var date = Date(timeIntervalSinceReferenceDate: 0)

    init(_ who: CompanionLook.Character, dark: Bool, _ genre: CompanionGenre) {
        look = CompanionLook(character: who)
        (self.dark, self.genre) = (dark, genre)
        run(0.35, CompanionMotion.Pose(tint: Self.tint))
    }

    func run(_ seconds: Double, _ pose: CompanionMotion.Pose? = nil) {
        let pose = pose ?? CompanionMotion.Pose(state: .playing, energy: 0.55, tint: Self.tint)
        for _ in 0..<Int((seconds * 120).rounded()) {
            date += 1.0 / 120
            motion.advance(to: date, pose: pose, sound: 0)
            var f = CompanionFrame(motion, tint: motion.tint, isDark: dark, pose: pose)
            f.genre = genre
            scene = rig.step(f, look: look)
        }
    }
    var clear: SIMD4<Double> { dark ? [0.045, 0.057, 0.085, 1] : [0.914, 0.912, 0.919, 1] }
}

let args = CommandLine.arguments
let device = MTLCreateSystemDefaultDevice()!
let packs = URL(fileURLWithPath: args[2])
let renderer = try CompanionRenderer(device: device, library: device.makeLibrary(URL: URL(fileURLWithPath: args[1])),
                                     stereoURL: packs.appending(path: "stereo.pack"), chirpURL: packs.appending(path: "chirp.pack"))
func genres(_ list: String) -> [CompanionGenre] {
    list == "all" ? CompanionGenre.allCases.filter { $0 != .unmarked } : list.split(separator: ",").map { CompanionGenre(rawValue: Int($0)!)! }
}
func casts(_ list: String) -> [(CompanionLook.Character, Bool)] {
    list.split(separator: ",").map { (($0.first == "s") ? .stereo : .chirp, $0.last == "d") }
}

switch args[3] {
case "sheet":  // sheet out.png pixels genres casts times
    let cell = Int(args[5])!, items = genres(args[6]), who = casts(args[7]), times = args[8].split(separator: ",").map { Double($0)! }
    let stage = Stage(renderer, pixels: cell)
    var sheet = Sheet(cell: cell, columns: times.count * who.count, rows: items.count)
    for (i, genre) in items.enumerated() {
        for (j, (character, dark)) in who.enumerated() {
            let a = Actor(character, dark: dark, genre)
            var last = 0.0
            for (k, t) in times.enumerated() {
                a.run(t - last)
                last = t
                stage.draw(a.scene, clear: a.clear)
                sheet.place(stage.bytes, j * times.count + k, i)
            }
        }
    }
    sheet.save(args[4])
case "film":  // film pixels genres casts seconds fps, raw BGRA on stdout, casts side by side
    let pixels = Int(args[4])!, fps = Int(args[8])!, stage = Stage(renderer, pixels: pixels), who = casts(args[6])
    for genre in genres(args[5]) {
        let actors = who.map { Actor($0.0, dark: $0.1, genre) }
        for _ in 0..<Int(Double(args[7])! * Double(fps)) {
            var row = Sheet(cell: pixels, columns: who.count, rows: 1)
            for (i, a) in actors.enumerated() {
                a.run(1 / Double(fps))
                stage.draw(a.scene, clear: a.clear)
                row.place(stage.bytes, i, 0)
            }
            FileHandle.standardOutput.write(Data(row.bytes))
        }
    }
case "audit":  // audit pixels casts genres: whole and interrupted reveals, frame by frame
    let pixels = Int(args[4])!, stage = Stage(renderer, pixels: pixels)
    for genre in genres(args.count > 6 ? args[6] : "all") {
        for (character, dark) in casts(args[5]) {
            for cut in [9, 1.1] {
                let a = Actor(character, dark: dark, genre)
                var last = [UInt8](), steps = [Int](), glowing = 0, edge = 0
                for frame in 0..<Int(min(3, cut + 0.8) * 60) {
                    let paused = Double(frame) / 60 > cut
                    a.run(1.0 / 60, paused ? CompanionMotion.Pose(state: .paused, tint: Actor.tint) : nil)
                    stage.draw(a.scene, clear: .zero)
                    let now = stage.bytes
                    a.scene.emblem.x = 0
                    stage.draw(a.scene, clear: .zero)
                    let plain = stage.bytes
                    var change = 0
                    for y in 0..<pixels {
                        for x in 0..<pixels {
                            let i = (y * pixels + x) * 4, alpha = now[i + 3]
                            if max(now[i], now[i + 1], now[i + 2]) > alpha &+ 1, alpha < 254 { glowing += 1 }
                            if x == 0 || y == 0 || x == pixels - 1 || y == pixels - 1 { edge = max(edge, Int(alpha) - Int(plain[i + 3])) }
                            if !last.isEmpty { change += abs(Int(alpha) - Int(last[i + 3])) + abs(Int(now[i + 1]) - Int(last[i + 1])) }
                        }
                    }
                    steps.append(change * 100 / (pixels * pixels))
                    last = now
                }
                let peak = steps.max()!
                print("\(genre) \(character) \(dark ? "dark" : "light")\(cut < 3 ? " interrupted" : "")  largest step \(Double(peak) / 100) levels a pixel at \(Double(steps.firstIndex(of: peak)!) / 60) s, median \(Double(steps.sorted()[steps.count / 2]) / 100), \(glowing) pixels brighter than their alpha, aura at the edge \(edge)")
            }
        }
    }
case "cost":  // cost pixels cast genres: frames with and without the aura, in turns
    let pixels = Int(args[4])!, stage = Stage(renderer, pixels: pixels), (who, dark) = casts(args[5])[0]
    func batch(_ scene: CompanionScene) -> Double {
        let c = renderer.queue.makeCommandBuffer()!
        for _ in 0..<8 { stage.encode(scene, clear: .zero, into: c) }
        c.commit()
        c.waitUntilCompleted()
        return (c.gpuEndTime - c.gpuStartTime) * 1000 / 8
    }
    func median(_ all: [Double]) -> Double { all.sorted()[all.count / 2] }
    for genre in genres(args.count > 6 ? args[6] : "all") {
        let a = Actor(who, dark: dark, genre)
        a.run(0.9)
        var bare = a.scene
        bare.emblem = .zero
        bare.aura = .zero
        _ = batch(a.scene)
        var with = [Double](), without = [Double]()
        for _ in 0..<15 {
            with.append(batch(a.scene))
            without.append(batch(bare))
        }
        let extra = zip(with, without).map(-)
        print(String(format: "%-11@ %4d px  %.3f ms without, %.3f ms with, %+.3f ms extra (quartiles %+.3f to %+.3f)",
                     "\(genre)" as NSString, pixels, median(without), median(with), median(extra), extra.sorted()[3], extra.sorted()[11]))
    }
default: fatalError("sheet, film, audit or cost")
}
