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


let pixels = 4096, stage = Stage(renderer, pixels: pixels)
for (name, who) in [("stereo", CompanionLook.Character.stereo), ("chirp", .chirp)] {
    let a = Actor(who, dark: false, .unmarked)
    a.run(1.2, CompanionMotion.Pose(state: .idle, tint: Color(hue: 0.95, saturation: 0.5, brightness: 1)))
    stage.draw(a.scene, clear: .zero)
    var sheet = Sheet(cell: pixels, columns: 1, rows: 1)
    sheet.place(stage.bytes, 0, 0)
    sheet.save(args[3] + "/big-" + name + ".png")
}
