// The app's own SpaceRenderer on the Mac: pictures, films and costs without a simulator.
//   stage <space.metallib> still out.png world[,world…] seconds[,seconds…] [WxH]    a row for every world
//   stage <space.metallib> cost [WxH]                                              each world, a change, and the least there is
//   ROUGH=1 only joints, no cut-out   GENTLE=1 Reduce Motion   QUALITY=0.4 SHARE=0.72   TO=world with THROUGH=0.5   VEIL=0.5
import AppKit
import Metal
import simd

let args = CommandLine.arguments, env = ProcessInfo.processInfo.environment
func number(_ key: String, _ other: Float) -> Float { env[key].flatMap(Float.init) ?? other }
let device = MTLCreateSystemDefaultDevice()!, queue = device.makeCommandQueue()!
let library = try! device.makeLibrary(URL: URL(fileURLWithPath: args[1]))
let space = try! SpaceRenderer(device: device, queue: queue, library: library)
let show = "/tmp/juju-space-bench/show", poses = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: show + "/poses.json"))) as! [[String: Any]]

func load(_ path: String, _ format: MTLPixelFormat) -> any MTLTexture {
    let image = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil)!, 0, nil)!, grey = format == .r8Unorm, w = image.width, h = image.height
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * (grey ? 1 : 4), space: grey ? CGColorSpaceCreateDeviceGray() : CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: grey ? 0 : CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false), t = device.makeTexture(descriptor: d)!
    t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: c.data!, bytesPerRow: c.bytesPerRow)
    return t
}

let isGentle = env["GENTLE"] != nil, isRough = env["ROUGH"] != nil
@MainActor final class Stage {
    let boards: SpaceBoards, page: any MTLTexture, w: Int, h: Int
    var echoes = SpaceEchoes(), steps = SpaceSteps()
    init(_ w: Int, _ h: Int) {
        (self.w, self.h) = (w, h)
        boards = SpaceBoards(device, width: w, height: h)!
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        (d.usage, d.storageMode) = ([.renderTarget, .shaderRead], .shared)
        page = device.makeTexture(descriptor: d)!
    }
    /// The same music as `--song groove` of the bench.
    func frame(_ world: SpaceWorld, _ t: Double, _ body: BodyPose?) -> SpaceFrame {
        var f = SpaceFrame()
        let aspect = Float(w) / Float(h), beats = t * 2, phase = Float(beats - beats.rounded(.down)), loud: Float = 0.72
        f.view = SIMD4(aspect, 1 / Float(h), 0.2, number("QUALITY", 1))
        f.time = SIMD4(Float(t), Float(t), Float(t) * 0.79, 0.37)
        f.beat = SIMD4(phase, Float(beats), Float((beats / 4).truncatingRemainder(dividingBy: 1)), 2)
        f.sound = SIMD4(loud * (0.35 + 0.65 * exp(-phase * 6)), loud * (0.5 + 0.2 * sin(Float(t) * 3.1)), loud * (0.35 + 0.4 * exp(-Float((beats * 2).truncatingRemainder(dividingBy: 1)) * 7)), loud)
        f.mood = SIMD4(0.6, 0.55, number("DROP", 0), 0)
        f.veil.x = number("VEIL", 1)
        f.wear(world.colours)
        f.eye.w = world.floor
        if let body {
            let k: Float = 0.75 > aspect ? 1 : aspect / 0.75
            func at(_ j: BodyPose.Joint) -> SIMD2<Float> { (body.point(j) - SIMD2(0.375, 0.5)) * k }
            let low = min(at(.leftAnkle).y, at(.rightAnkle).y), tall = at(.head).y + 0.08 - low
            f.dancer = SIMD4(at(.root).x, (at(.root).y + at(.neck).y) / 2, tall, 1)
            f.head = SIMD4(at(.head).x, at(.head).y + 0.015, tall * 0.085, 0)
            (f.hands[0], f.hands[1]) = (SIMD4(lowHalf: at(.leftWrist), highHalf: .zero), SIMD4(lowHalf: at(.rightWrist), highHalf: .zero))
            (f.hands[0].z, f.hands[1].z) = (number("SPEED", 1.2), number("SPEED", 1.2))
            f.feet = SIMD4(lowHalf: at(.leftAnkle), highHalf: at(.rightAnkle))
            f.veil.w = low - 0.02
        }
        f.juju = SIMD4(0.10, f.veil.w + 0.05, 0.24, 0)
        return f
    }
    func draw(_ world: SpaceWorld, _ t: Double, times: Bool = false) -> Double {
        let index = Int((14 + t) * 30), room = load(show + String(format: "/room/%05d.jpg", index), .bgra8Unorm), matte = load(show + String(format: "/matte/%05d.png", index), .r8Unorm)
        var body = BodyPose()
        for (i, j) in ((poses[index]["bodies"] as! [[[Double]]]).first ?? []).enumerated() { body[BodyPose.Joint(rawValue: i)!] = SIMD3(Float(j[0]), Float(j[1]), Float(j[2])) }
        boards.fit(room.width, room.height, device)
        var shot = SpaceShot(), f = frame(world, t, body)
        f.eye = SIMD4(f.dancer.x * 0.35 + 0.022 * Float(sin(t * 0.31)), f.dancer.y * 0.12, 0.018 * Float(sin(t * 0.17)), f.eye.w)
        (shot.isRough, shot.isGentle) = (isRough, isGentle)
        shot.scenes = [(world, f)]
        if let to = env["TO"].flatMap(SpaceWorld.named) {
            space.load(to)
            var g = f
            g.wear(to.colours)
            g.eye.w = to.floor
            shot.scenes.append((to, g))
            shot.through = number("THROUGH", 0.5)
            for i in 0..<2 { shot.scenes[i].frame.veil.y = shot.through }
        }
        if shot.scenes.count == 1, !isRough, let lift = env["LIFT"].flatMap(Float.init) { (shot.flight, shot.through) = (.liftOff, lift) }
        steps.see(f, beats: t * 2, at: t)
        shot.steps = steps.all
        if isGentle { for i in shot.scenes.indices { shot.scenes[i].frame.rest() } }
        space.load(world)
        let c = queue.makeCommandBuffer()!
        space.take([room], how: .zero, matte: isRough ? nil : matte, limbs: isRough ? body.limbs : [], on: boards, c)
        if let slice = echoes.next(shot.frame, beats: t * 2, at: t) { space.keep(slice, shot.frame, on: boards, c) }
        space.draw(shot, ages: echoes.ages(beats: t * 2, amount: shot.echoes, at: t), share: number("SHARE", 1), on: boards, c)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = page
        (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (.clear, .store)
        let e = c.makeRenderCommandEncoder(descriptor: pass)!, size = MTLSize(width: w, height: h, depth: 1)
        space.finish(shot, from: boards, onto: size, e)
        space.lens(shot, from: boards, onto: size, e)
        e.endEncoding()
        c.commit()
        c.waitUntilCompleted()
        if let error = c.error { fatalError("\(error)") }
        return c.gpuEndTime - c.gpuStartTime
    }
    var image: CGImage {
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        page.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}
func size(_ i: Int, _ other: String) -> (Int, Int) { let s = (args.count > i ? args[i] : other).split(separator: "x").map { Int($0)! }; return (s[0], s[1]) }

switch args[2] {
case "still":
    let worlds = args[4] == "all" ? SpaceWorld.all : args[4].split(separator: ",").map { SpaceWorld.named(String($0))! }, times = args[5].split(separator: ",").map { Double($0)! }
    let (w, h) = size(6, "1080x1920"), k = min(1, 2400 / CGFloat(w * times.count), 2400 / CGFloat(h * worlds.count))
    let cw = Int(CGFloat(w) * k), ch = Int(CGFloat(h) * k)
    let sheet = CGContext(data: nil, width: cw * times.count, height: ch * worlds.count, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
    sheet.interpolationQuality = .high
    for (row, world) in worlds.enumerated() {
        let stage = Stage(w, h)
        for (column, t) in times.enumerated() {
            for back in stride(from: 8, through: 1, by: -1) { _ = stage.draw(world, max(0, t - Double(back) / 8)) }
            _ = stage.draw(world, t)
            sheet.draw(stage.image, in: CGRect(x: column * cw, y: (worlds.count - 1 - row) * ch, width: cw, height: ch))
        }
    }
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: args[3]) as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(d, sheet.makeImage()!, nil)
    CGImageDestinationFinalize(d)
default:
    let (w, h) = size(3, "883x1920"), stage = Stage(w, h)
    for world in SpaceWorld.all {
        for i in 0..<6 { _ = stage.draw(world, 1 + Double(i) / 30) }
        let all = (0..<14).map { stage.draw(world, 2 + Double($0) / 30) }.sorted()
        print(world.id.padding(toLength: 11, withPad: " ", startingAt: 0), String(format: "%.2f ms", all[7] * 1000))
    }
}
