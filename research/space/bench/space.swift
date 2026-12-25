// Films a world of Space with the rendered dancer in it. Shaders are read when it starts, so changing one needs no build.
//
//   space <world.metal> --out film.mp4 [--from 12] [--seconds 12]          a film, 1080x1920 at 30 pictures a second
//   space <world.metal> --out sheet.png --stills 0.5,2,4,6,8,10            stills side by side
//   space <world.metal> --to <other.metal> --at 6 --out change.mp4         a change of worlds
//   space <world.metal> --kind lift|land [--at 6] --out film.mp4           the lift-off out of the room, or the landing back in it (--still for Reduce Motion)
//   space <world.metal> --cost                                             GPU time of each layer at the size of the phone
//
//   --song groove|drop|calm|fast|stop   what the music does (drop: quiet, held breath at 5.0 s, drop at 6.0 s)     --bpm 120
//   --veil 1        how much of the room is gone, fixed. Without it the room gives way in the first two seconds
//   --only back|ground|echo|aura|front|room   one layer on its own    --colours "#0B0033,#FF5A1F,..."  the cover's tint
//   --ground glass|water|dust|grid|none       instead of the one the world asks for with “// ground: …”    --echoes 0.4  the same for “// echoes: …”
//   --size 1080x1920  --fps 30  --dark  --quality 0.5  --seed 0.3  --nobody  --people 2|3|4 (more dancers)  --alone (no Juju)  --marks (draws the joints)
//   --footage DIR   default /tmp/juju-space-bench/show, made by footage.sh
//   KIT=folder of Space.h, Stage.metal and the rest, if you test a changed kit. Every .metal file in it is loaded.
//   Ground.metal, Echo.metal and Change.metal are drawn as soon as they exist. One that doesn't compile is left out with a warning.
import AppKit
import AVFoundation
import Metal
import simd

struct SpaceFrame {
    var view = SIMD4<Float>.zero, time = SIMD4<Float>.zero, beat = SIMD4<Float>.zero, sound = SIMD4<Float>.zero, mood = SIMD4<Float>.zero, veil = SIMD4<Float>.zero, eye = SIMD4<Float>.zero
    var c0 = SIMD4<Float>.zero, c1 = SIMD4<Float>.zero, c2 = SIMD4<Float>.zero, c3 = SIMD4<Float>.zero, c4 = SIMD4<Float>.zero
    var dancer = SIMD4<Float>.zero, head = SIMD4<Float>.zero, left = SIMD4<Float>.zero, right = SIMD4<Float>.zero, feet = SIMD4<Float>.zero, juju = SIMD4<Float>.zero
    var trail = (Hand(), Hand(), Hand(), Hand(), Hand(), Hand(), Hand(), Hand())
    var people = SIMD4<Float>.zero, heads = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero), steps = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero), touch = SIMD4<Float>(0, 0, -1, 0)
    var reach = (SIMD4<Float>(1, 1, -1, -1), SIMD4<Float>(1, 1, -1, -1), SIMD4<Float>(1, 1, -1, -1), SIMD4<Float>(1, 1, -1, -1), SIMD4<Float>(1, 1, -1, -1), SIMD4<Float>(1, 1, -1, -1), SIMD4<Float>(1, 1, -1, -1), SIMD4<Float>(1, 1, -1, -1))
}
/// 16 places of one hand, field by field what half of Frame.trail is.
struct Hand { var a = SIMD16<Float>(repeating: -1), b = SIMD16<Float>(repeating: -1), c = SIMD16<Float>(repeating: -1), d = SIMD16<Float>(repeating: -1) }
struct Finish { var size = SIMD4<Float>.zero, grade = SIMD4<Float>(1, 1.06, 0.20, 0.018) }

func fail(_ text: String) -> Never { FileHandle.standardError.write(Data((text + "\n").utf8)); exit(1) }
var args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? { args.firstIndex(of: "--" + name).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } }
func has(_ name: String) -> Bool { args.contains("--" + name) }
guard let first = args.first, !first.hasPrefix("--") else { fail("usage: space <world.metal> --out film.mp4 | sheet.png | --cost   (see the top of space.swift)") }
let env = ProcessInfo.processInfo.environment
let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent(), kit = env["KIT"].map { URL(fileURLWithPath: $0) } ?? here.appending(path: "../kit")
let footage = URL(fileURLWithPath: option("footage") ?? "/tmp/juju-space-bench/show")
let size = (option("size") ?? "1080x1920").split(separator: "x").map { Int($0)! }, W = size[0], H = size[1], aspect = Float(W) / Float(H)
let fps = Double(option("fps") ?? "30")!, from = Double(option("from") ?? "12")!, seconds = Double(option("seconds") ?? "12")!, bpm = Double(option("bpm") ?? "120")!
let song = option("song") ?? "groove", kind = ["lift": 1, "land": 3][option("kind") ?? ""] ?? 0, change: Double? = kind == 1 ? 0.1 : option("to") != nil || kind == 3 ? Double(option("at") ?? "6")! : nil

// MARK: - Shaders

let device = MTLCreateSystemDefaultDevice()!, queue = device.makeCommandQueue()!
func text(_ url: URL) -> String { (try? String(contentsOf: url, encoding: .utf8)) ?? { fail("can't read \(url.path)") }() }
func part(_ url: URL) -> String { "#line 1 \"\(url.lastPathComponent)\"\n" + text(url).replacingOccurrences(of: #"(?m)^\s*#include\s+"Space\.h".*$"#, with: "", options: .regularExpression) + "\n" }
let grounds = ["none", "glass", "water", "dust", "grid"]
struct World { let name: String, colours: [SIMD3<Float>], ground: Int, echoes: Float, library: any MTLLibrary }
func world(_ path: String) -> World {
    let url = URL(fileURLWithPath: path), source = text(url), lines = source.components(separatedBy: "\n")
    guard let name = source.range(of: #"(?m)^SPACE_WORLD\((\w+)\)"#, options: .regularExpression).map({ String(source[$0].dropFirst(12).dropLast()) }) else { fail("\(url.lastPathComponent) has no line SPACE_WORLD(name)") }
    guard let line = lines.first(where: { $0.hasPrefix("// colours:") }) else { fail("\(url.lastPathComponent) has no line “// colours: #deep #body #accent #glow #spark”") }
    let list = colours(line)
    guard list.count == 5 else { fail("five colours, please: \(line)") }
    let word = option("ground") ?? lines.first { $0.hasPrefix("// ground:") }?.dropFirst(10).trimmingCharacters(in: .whitespaces) ?? "glass"
    guard let ground = grounds.firstIndex(of: word) else { fail("no ground called “\(word)”. There are \(grounds.joined(separator: ", ")).") }
    let number = option("echoes") ?? lines.first { $0.hasPrefix("// echoes:") }?.dropFirst(10).trimmingCharacters(in: .whitespaces) ?? "1"
    guard let echoes = Float(number) else { fail("“// echoes: \(number)” should be a number from 0 to 1") }
    do { return World(name: name, colours: list, ground: ground, echoes: min(1, max(0, echoes)), library: try compile(part(url))) } catch { fail("\(error)") }
}
func colours(_ text: String) -> [SIMD3<Float>] {
    text.matches(of: #/\#([0-9A-Fa-f]{6})/#).map { m in
        let v = Int(m.1, radix: 16)!
        func l(_ c: Int) -> Float { let x = Float(c & 255) / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return SIMD3(l(v >> 16), l(v >> 8), l(v))
    }
}
let options = MTLCompileOptions(); options.languageVersion = .version3_2; options.mathMode = .fast
/// Every file is a library of its own, as in the app, so helpers in two files may have the same name.
func compile(_ source: String) throws -> any MTLLibrary { try device.makeLibrary(source: part(kit.appending(path: "Space.h")) + source, options: options) }
let stage: any MTLLibrary = { do { return try compile(part(kit.appending(path: "Stage.metal"))) } catch { fail("\(error)") } }()
let extras: [any MTLLibrary] = ((try? FileManager.default.contentsOfDirectory(atPath: kit.path)) ?? []).filter { $0.hasSuffix(".metal") && $0 != "Stage.metal" }.sorted().compactMap { name in
    do { return try compile(part(kit.appending(path: name))) }
    catch { FileHandle.standardError.write(Data("\(name) doesn't compile, so it's left out:\n\(error)\n".utf8)); return nil }
}
let one = world(first), two = option("to").map(world)
func shader(_ name: String) -> (any MTLFunction)? {
    for library in [stage] + extras + [one.library] + (two.map { [$0.library] } ?? []) { for n in [name, "space::" + name] { if let f = library.makeFunction(name: n) { return f } } }
    return nil
}
func brush(_ name: String, _ format: MTLPixelFormat, adds: Bool = false, over: Bool = false) -> any MTLRenderPipelineState {
    let d = MTLRenderPipelineDescriptor()
    d.vertexFunction = shader("quad")
    guard let f = shader(name) else { fail("no shader called \(name)") }
    d.fragmentFunction = f
    let c = d.colorAttachments[0]!
    c.pixelFormat = format
    if adds || over { (c.isBlendingEnabled, c.destinationRGBBlendFactor, c.destinationAlphaBlendFactor) = (true, adds ? .one : .oneMinusSourceAlpha, adds ? .one : .oneMinusSourceAlpha) }
    return try! device.makeRenderPipelineState(descriptor: d)
}
func kernel(_ name: String) -> any MTLComputePipelineState { try! device.makeComputePipelineState(function: shader(name)!) }
func canvas(_ w: Int, _ h: Int, _ format: MTLPixelFormat = .rgba16Float, shared: Bool = false) -> any MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: max(1, w), height: max(1, h), mipmapped: false)
    (d.usage, d.storageMode) = ([.renderTarget, .shaderRead, .shaderWrite], shared ? .shared : .private)
    return device.makeTexture(descriptor: d)!
}

/// Four noises that tile: r soft clouds, g ridges, b cells, a fine grain.
let noise: any MTLTexture = {
    let n = 512; var bytes = [UInt8](repeating: 0, count: n * n * 4)
    func h(_ x: Int, _ y: Int, _ s: UInt32) -> Float { var v = UInt32(truncatingIfNeeded: x) &* 374761393 &+ UInt32(truncatingIfNeeded: y) &* 668265263 &+ s &* 2246822519; v = (v ^ (v >> 13)) &* 1274126177; return Float((v ^ (v >> 16)) & 0xffff) / 65535 }
    func value(_ x: Float, _ y: Float, _ period: Int, _ s: UInt32) -> Float {
        let i = Int(floor(x)), j = Int(floor(y)); var f = x - Float(i), g = y - Float(j); f = f * f * f * (f * (f * 6 - 15) + 10); g = g * g * g * (g * (g * 6 - 15) + 10)
        func at(_ a: Int, _ b: Int) -> Float { h(((a % period) + period) % period, ((b % period) + period) % period, s) }
        let p = at(i, j) + (at(i + 1, j) - at(i, j)) * f, q = at(i, j + 1) + (at(i + 1, j + 1) - at(i, j + 1)) * f
        return p + (q - p) * g
    }
    DispatchQueue.concurrentPerform(iterations: n) { y in
        for x in 0..<n {
            let u = Float(x) / Float(n), v = Float(y) / Float(n); var soft: Float = 0, ridge: Float = 0, a: Float = 0.5, period = 6
            for o in 0..<5 { let k = value(u * Float(period), v * Float(period), period, UInt32(o)); soft += a * k; ridge += a * (1 - abs(value(u * Float(period), v * Float(period), period, UInt32(o + 20)) * 2 - 1)); a *= 0.5; period *= 2 }
            var cell: Float = 9; let cu = u * 16, cv = v * 16, ci = Int(cu), cj = Int(cv)
            for b in -1...1 { for c in -1...1 { let p = ((ci + c) % 16 + 16) % 16, q = ((cj + b) % 16 + 16) % 16, dx = Float(ci + c) + h(p, q, 40) - cu, dy = Float(cj + b) + h(p, q, 41) - cv; cell = min(cell, dx * dx + dy * dy) } }
            let k = (y * n + x) * 4, all = [min(1, max(0, (soft / 0.97 - 0.18) / 0.64)), min(1, ridge / 0.97), min(1, cell.squareRoot()), h(x, y, 77)]
            bytes.withUnsafeMutableBufferPointer { raw in for (c, value) in all.enumerated() { raw[k + c] = UInt8(value * 255) } }
        }
    }
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: n, height: n, mipmapped: false), t = device.makeTexture(descriptor: d)!
    t.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: bytes, bytesPerRow: n * 4)
    return t
}()

// MARK: - The dancer

let poses = (try? JSONSerialization.jsonObject(with: Data(contentsOf: footage.appending(path: "poses.json")))) as? [[String: Any]] ?? []
/// A room in the evening as a phone films it: little light, a warm cast, weak colour, flat blacks and noise.
func darken(_ p: UnsafeMutablePointer<UInt8>, _ count: Int, _ seed: UInt32) {
    var r = seed &* 2654435761 | 1
    func noise() -> Float { r ^= r << 13; r ^= r >> 17; r ^= r << 5; return Float(r & 0xffff) / 65535 - 0.5 }
    for i in 0..<count {
        let b = Float(p[i * 4]), g = Float(p[i * 4 + 1]), r = Float(p[i * 4 + 2]), y = 0.2126 * r + 0.7152 * g + 0.0722 * b, n = (noise() + noise()) * 11
        func out(_ c: Float, _ k: Float) -> UInt8 { UInt8(max(0, min(255, 7 + (y + (c - y) * 0.75) * k + n + noise() * 7))) }
        (p[i * 4], p[i * 4 + 1], p[i * 4 + 2]) = (out(b, 0.30), out(g, 0.36), out(r, 0.42))
    }
}
func picture(_ folder: String, _ index: Int, _ kind: String, _ format: MTLPixelFormat, mirrored: Bool = true) -> (any MTLTexture)? {
    guard let source = CGImageSourceCreateWithURL(footage.appending(path: folder + String(format: "/%05d.", index) + kind) as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    let w = image.width, h = image.height, grey = format == .r8Unorm
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * (grey ? 1 : 4), space: grey ? CGColorSpaceCreateDeviceGray() : CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: grey ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    let dim = has("dark") && folder == "room"
    // Mirrored, as the dancer sees it on the phone.
    if mirrored { c.translateBy(x: CGFloat(w), y: 0); c.scaleBy(x: -1, y: 1) }
    c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    if dim { darken(c.data!.assumingMemoryBound(to: UInt8.self), w * h, UInt32(index)) }
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false), t = device.makeTexture(descriptor: d)!
    t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: c.data!, bytesPerRow: c.bytesPerRow)
    return t
}
/// Juju as the app's own renderer drew it for this dance, in a square. Where it stands is in juju.csv.
let places: [[Float]] = has("alone") || has("nobody") ? [] : ((try? String(contentsOf: footage.appending(path: "juju.csv"), encoding: .utf8)) ?? "").split(separator: "\n").map { $0.split(separator: ",").map { Float($0)! } }
let clear = { let t = canvas(4, 4, .bgra8Unorm_srgb, shared: true); t.replace(region: MTLRegionMake2D(0, 0, 4, 4), mipmapLevel: 0, withBytes: [UInt8](repeating: 0, count: 64), bytesPerRow: 16); return t }()
func juju(_ index: Int) -> any MTLTexture { places.indices.contains(index) ? picture("juju", index, "png", .bgra8Unorm_srgb, mirrored: false) ?? clear : clear }
/// More dancers: the same one from another moment, mirrored, a little smaller or larger, side by side on the same floor.
struct Extra { let later: Int, mirrored: Bool, size: CGFloat, x: CGFloat }
let crowd: [Extra] = switch Int(option("people") ?? "1")! {
case 2: [Extra(later: 0, mirrored: false, size: 0.98, x: -0.115), Extra(later: 97, mirrored: true, size: 0.92, x: 0.125)]
case 3: [Extra(later: 0, mirrored: false, size: 0.94, x: 0), Extra(later: 97, mirrored: true, size: 0.84, x: 0.185), Extra(later: 211, mirrored: false, size: 0.78, x: -0.185)]
case 4...: [Extra(later: 0, mirrored: false, size: 0.84, x: -0.075), Extra(later: 97, mirrored: true, size: 0.76, x: 0.085), Extra(later: 211, mirrored: false, size: 0.70, x: -0.215), Extra(later: 158, mirrored: true, size: 0.72, x: 0.220)]
default: []
}
let floorLine: CGFloat = 0.27, cleanRoom = URL(fileURLWithPath: "/tmp/juju-space-bench/show/room/01740.jpg")  // the moment in which nobody is in the picture
func moment(_ index: Int, _ later: Int) -> Int { (index + later) % max(1, poses.count - 60) }
/// The room without anybody, then everybody cut out of their own moment, furthest first. In heights of the picture, mirrored like everything here.
func crowded(_ index: Int) -> (any MTLTexture, any MTLTexture)? {
    func load(_ folder: String, _ i: Int, _ kind: String) -> CGImage? { CGImageSourceCreateWithURL(footage.appending(path: folder + String(format: "/%05d.", i) + kind) as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) } }
    guard let plate = CGImageSourceCreateWithURL(cleanRoom as CFURL, nil).flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) }) else { return nil }
    let w = plate.width, h = plate.height, all = CGRect(x: 0, y: 0, width: w, height: h), H = CGFloat(h), grey = CGColorSpaceCreateDeviceGray()
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    let m = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: grey, bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    m.setFillColor(gray: 0, alpha: 1); m.fill(all)
    for x in [c, m] { x.interpolationQuality = .high; x.translateBy(x: CGFloat(w), y: 0); x.scaleBy(x: -1, y: 1) }
    c.draw(plate, in: all)
    for x in [c, m] { x.scaleBy(x: -1, y: 1); x.translateBy(x: -CGFloat(w), y: 0) }
    for e in crowd.sorted(by: { $0.size < $1.size }) {
        let i = moment(index, e.later)
        guard let picture = load("room", i, "jpg"), let matte = load("matte", i, "png"), let own = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: grey, bitmapInfo: CGImageAlphaInfo.none.rawValue) else { continue }
        own.interpolationQuality = .high; own.draw(matte, in: all)
        for x in [c, m] {
            x.saveGState()
            x.translateBy(x: CGFloat(w) / 2 + e.x * H, y: floorLine * H); x.scaleBy(x: e.size * (e.mirrored ? 1 : -1), y: e.size); x.translateBy(x: -CGFloat(w) / 2, y: -floorLine * H)
            x.clip(to: all, mask: own.makeImage()!)
            if x === c { c.draw(picture, in: all) } else { m.setFillColor(gray: 1, alpha: 1); m.fill(all) }
            x.restoreGState()
        }
    }
    if has("dark") { darken(c.data!.assumingMemoryBound(to: UInt8.self), w * h, UInt32(index)) }
    func texture(_ x: CGContext, _ format: MTLPixelFormat) -> any MTLTexture {
        let t = device.makeTexture(descriptor: .texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false))!
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: x.data!, bytesPerRow: x.bytesPerRow); return t
    }
    return (texture(c, .bgra8Unorm), texture(m, .r8Unorm))
}
/// The joints of everybody, first the one Juju dances with.
func bodies(_ index: Int, _ room: Float) -> [[SIMD3<Float>]] {
    guard !crowd.isEmpty else { return joints(index, room).map { [$0] } ?? [] }
    let k = room > aspect ? 1 : aspect / room, floor = (Float(floorLine) - 0.5) * k
    return crowd.compactMap { e in
        guard var b = single(moment(index, e.later), room) else { return nil }
        if e.mirrored { b = Array(b[0...2]) + b[9...14] + b[3...8] }
        return b.map { SIMD3($0.x * Float(e.size) * (e.mirrored ? -1 : 1) + Float(e.x) * k, floor + ($0.y - floor) * Float(e.size), $0.z) }
    }
}
func joints(_ index: Int, _ room: Float) -> [SIMD3<Float>]? { crowd.isEmpty ? single(index, room) : bodies(index, room).first }
func single(_ index: Int, _ room: Float) -> [SIMD3<Float>]? {
    guard poses.indices.contains(index), let bodies = poses[index]["bodies"] as? [[[Double]]], let body = bodies.first, !has("nobody") else { return nil }
    let k = room > aspect ? 1 : aspect / room
    return body.map { SIMD3((Float($0[0]) - room / 2) * k, (Float($0[1]) - 0.5) * k, Float($0[2])) }
}

// MARK: - The song

/// What a song does over the seconds. `drop` has everything a world has to show.
func hear(_ t: Double) -> (energy: Float, loud: Float, drop: Float, hush: Float, dance: Float) {
    func ramp(_ a: Double, _ b: Double) -> Float { let k = Float(min(1, max(0, (t - a) / (b - a)))); return k * k * (3 - 2 * k) }
    /// Held breath, as the Director sends it: 0.85 after a third of a second, then slowly on to 1 for as long as it lasts.
    func breath(_ from: Double) -> Float { 0.85 * ramp(from, from + 0.35) + 0.15 * ramp(from + 0.35, from + 1.35) }
    switch song {
    case "calm": return (0.22, 0.35, 0, 0, 0.2)
    case "fast": return (0.95, 0.95, 0, 0, 0.9)
    case "stop": return (0.6, 0.8 * (1 - ramp(6, 6.3)), 0, breath(6) * (1 - ramp(9, 9.2)), 0.6)
    case "drop": let bar = 4 * 60 / bpm; return (0.35 + 0.6 * ramp(5.9, 6.1), t < 5 ? 0.35 + 0.35 * ramp(0, 5) : t < 6 ? 0.12 : 1, t < 6 ? 0 : Float(max(0, 1 - (t - 6) / (2 * bar))), breath(5) * (1 - ramp(6.0, 6.3)), 0.3 + 0.6 * ramp(6, 7))
    default: return (0.6, 0.72, 0, 0, 0.55)
    }
}

final class Eye { var at = SIMD2<Float>.zero, travel: Float = 0, hands = [SIMD2<Float>](repeating: .zero, count: 2), speeds = [Float](repeating: 0, count: 2), last = -1.0, loud: Float = -1, seen = -1, step = Float(1.0 / 30), past = [[(at: Double, place: SIMD2<Float>, speed: Float)]](repeating: [], count: 8), others = [SIMD2<Float>](repeating: .zero, count: 8), quick = [Float](repeating: 0, count: 8), together: Float = 0, touched = (place: SIMD2<Float>.zero, at: -1.0, hard: Float(0), near: false) }
let eye = Eye(), seed = Float(option("seed") ?? "0.37")!, tint = option("colours").map(colours)

/// The way of one hand: where it is now, then where it was at every full tenth of a second, so what's written stays where it is.
func trail(_ past: [(at: Double, place: SIMD2<Float>, speed: Float)], _ t: Double) -> Hand {
    var h = Hand(), all = [Float](repeating: -1, count: 64)
    guard let newest = past.last, t - newest.at < 0.2 else { return h }
    func put(_ i: Int, _ p: SIMD2<Float>, _ ago: Double, _ speed: Float) { (all[i * 4], all[i * 4 + 1], all[i * 4 + 2], all[i * 4 + 3]) = (p.x, p.y, Float(ago), speed) }
    put(0, newest.place, t - newest.at, newest.speed)
    let tick = floor(newest.at * 10 - 0.15) / 10
    for i in 1..<16 {
        let time = tick - Double(i - 1) / 10
        // The three nearest pictures, so that a joint that shakes doesn't bend the line.
        let near = past.filter { abs($0.at - time) < 0.051 }
        guard !near.isEmpty else { break }
        let w = near.map { Float(1 - abs($0.at - time) / 0.06) }, sum = w.reduce(0, +)
        put(i, zip(near, w).reduce(SIMD2.zero) { $0 + $1.0.place * $1.1 } / sum, t - time, zip(near, w).reduce(0) { $0 + $1.0.speed * $1.1 } / sum)
    }
    withUnsafeMutableBytes(of: &h) { raw in all.withUnsafeBytes { raw.copyMemory(from: $0) } }
    return h
}

/// How far a change of worlds, a lift-off or a landing has come, 0…1. In a change, 0.4 of the way is the moment asked for.
let length = kind == 0 ? 2.6 : kind == 1 ? 1.9 : 2.6
func passage(_ t: Double) -> Float { change.map { Float(min(1, max(0, (t - $0 + (kind == 0 ? length * 0.4 : 0)) / length))) } ?? 0 }
/// Two colours that meet without turning grey, as blend() in Space.h.
func blend(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ k: Float) -> SIMD4<Float> {
    let toLMS = simd_float3x3(rows: [SIMD3(0.4122214708, 0.5363325363, 0.0514459929), SIMD3(0.2119034982, 0.6806995451, 0.1073969566), SIMD3(0.0883024619, 0.2817188376, 0.6299787005)])
    func root(_ c: SIMD4<Float>) -> SIMD3<Float> { let l = toLMS * SIMD3(c.x, c.y, c.z); return SIMD3(cbrt(l.x), cbrt(l.y), cbrt(l.z)) }
    let l = root(a) + (root(b) - root(a)) * k, c = simd_max(toLMS.inverse * (l * l * l), .zero)  // Oklab is linear in these roots
    return SIMD4(c, 1)
}

/// Where the floor is, and where feet came down. The floor only follows feet that stand still, so a jump leaves it alone.
/// The last place belongs to the drop, the others take turns. Every step: xy where on the picture, z seconds since, w how hard 0…1, negative for the left foot, 2 at the drop, 0 for empty.
final class Steps {
    private(set) var floor: Float?
    private(set) var all = [SIMD4<Float>](repeating: .zero, count: 6)
    private var next = 0, was = [SIMD2<Float>](), fall: [Float] = [0, 0], still: [Float] = [0, 0], up: [Float] = [0, 0], beat = 0.0, dropped = false

    func see(_ feet: [SIMD2<Float>], dt: Float, beats: Double, dance: Float, drop: Float) {
        for i in all.indices { all[i].z += dt; if all[i].z > 6 { all[i] = .zero } }
        let low = min(feet[0].y, feet[1].y) - 0.02, now = beats.rounded(.down)
        guard was.count == 2, var floor else { (was, floor, beat) = (feet, low, now); return }
        for i in 0..<2 {
            let v = (feet[i] - was[i]) / max(dt, 0.001)
            still[i] = simd_length(v) < 0.06 ? still[i] + dt : 0
            fall[i] = min(fall[i], v.y)
        }
        if low < floor { floor += (low - floor) * (1 - exp(-dt * 24)) } else if still.min()! > 0.12 { floor += (low - floor) * (1 - exp(-dt * 7)) }
        for i in 0..<2 {
            let lift = feet[i].y - 0.02 - floor, down = (feet[i].y - was[i].y) / max(dt, 0.001)
            up[i] = max(up[i], lift)
            if up[i] > 0.010, lift < 0.007, down > -0.25 { add(SIMD2(feet[i].x, floor), min(1, 0.35 + up[i] * 9 - fall[i] * 0.25), i == 0); (up[i], fall[i]) = (0, 0) }
        }
        if now != beat {
            let i = Int(now) & 1
            if !all.contains(where: { $0.w != 0 && $0.z < 0.18 }), dance > 0.05, feet[i].y - 0.02 - floor < 0.02 { add(SIMD2(feet[i].x, floor), 0.12 + 0.38 * dance, i == 0) }
        }
        if drop > 0, !dropped { all[5] = SIMD4((feet[0].x + feet[1].x) / 2, floor, 0, 2) }
        (was, beat, dropped, self.floor) = (feet, now, drop > 0, floor)
    }
    private func add(_ at: SIMD2<Float>, _ hard: Float, _ left: Bool) { all[next] = SIMD4(at.x, at.y, 0, left ? -hard : hard); next = (next + 1) % 5 }
}
let steps = Steps()

/// Heads, feet and hands of everybody, what they do together, and where two hands met.
func everybody(_ f: inout SpaceFrame, _ all: [[SIMD3<Float>]], _ t: Double, _ dt: Float, _ isNew: Bool) {
    var hands = [SIMD2<Float>?](repeating: nil, count: 8), up = 0
    withUnsafeMutableBytes(of: &f.heads) { heads in withUnsafeMutableBytes(of: &f.steps) { steps in
        for (i, b) in all.prefix(4).enumerated() {
            let tall = max(0.2, b[0].y + 0.08 - min(b[8].y, b[14].y))
            heads.storeBytes(of: SIMD4(b[0].x, b[0].y + 0.015, tall * 0.085, 1), toByteOffset: i * 16, as: SIMD4<Float>.self)
            steps.storeBytes(of: SIMD4(b[8].x, b[8].y, b[14].x, b[14].y), toByteOffset: i * 16, as: SIMD4<Float>.self)
            for (h, j) in [5, 11].enumerated() {
                // Light comes from the fingers, a little further on than the wrist.
                let wrist = SIMD2(b[j].x, b[j].y), hand = wrist + (wrist - SIMD2(b[j - 1].x, b[j - 1].y)) * 0.28, n = i * 2 + h
                let v = eye.others[n] == .zero ? 0 : simd_distance(hand, eye.others[n]) / eye.step
                if isNew { eye.quick[n] += (min(6, v) - eye.quick[n]) * 0.4; eye.others[n] = hand }; hands[n] = hand; if hand.y > b[0].y { up += 1 }
                eye.past[n].removeAll { t - $0.at > 1.8 || $0.at >= t }; eye.past[n].append((t, hand, eye.quick[n]))
            }
        }
    } }
    let n = min(4, all.count)
    var boxes = [SIMD4<Float>](repeating: SIMD4(1, 1, -1, -1), count: 8)
    withUnsafeMutableBytes(of: &f.trail) { raw in
        for h in 0..<n * 2 {
            raw.storeBytes(of: trail(eye.past[h], t), toByteOffset: h * MemoryLayout<Hand>.stride, as: Hand.self)
            // Once per picture: the box around everything in this trail.
            var box = SIMD4<Float>(1, 1, -1, -1), first = true
            for i in 0..<16 {
                let q = raw.load(fromByteOffset: (h * 16 + i) * 16, as: SIMD4<Float>.self); guard q.z >= 0 else { continue }
                box = first ? SIMD4(q.x, q.y, q.x, q.y) : SIMD4(min(box.x, q.x), min(box.y, q.y), max(box.z, q.x), max(box.w, q.y)); first = false
            }
            boxes[h] = box
        }
    }
    withUnsafeMutableBytes(of: &f.reach) { raw in for h in 0..<8 { raw.storeBytes(of: boxes[h], toByteOffset: h * 16, as: SIMD4<Float>.self) } }
    if n > 1 {
        // Together: their arms are equally fast. One number for now, the app compares the moves.
        let fast = (0..<n).map { eye.quick[$0 * 2] + eye.quick[$0 * 2 + 1] }, alike = 1 - (fast.max()! - fast.min()!) / max(0.6, fast.max()!)
        eye.together += (alike * min(1, fast.max()!) - eye.together) * (1 - exp(-dt * 2))
        var least: (Float, SIMD2<Float>, Float) = (9, .zero, 0)
        for a in 0..<n * 2 { for b in (a / 2 + 1) * 2..<max((a / 2 + 1) * 2, n * 2) { if let p = hands[a], let q = hands[b], simd_distance(p, q) < least.0 { least = (simd_distance(p, q), (p + q) / 2, eye.quick[a] + eye.quick[b]) } } }
        if least.0 < 0.05, !eye.touched.near { eye.touched = (least.1, t, min(1, 0.35 + least.2 * 0.25), true) } else if least.0 > 0.10 { eye.touched.near = false }
    }
    f.people = SIMD4(Float(n), n == 0 ? 0 : Float(up) / Float(n * 2), n > 1 ? eye.together : 0, 0)
    f.touch = eye.touched.at < 0 || t - eye.touched.at > 30 ? SIMD4(0, 0, -1, 0) : SIMD4(eye.touched.place.x, eye.touched.place.y, Float(t - eye.touched.at), eye.touched.hard)
}

func frame(_ t: Double, room: Float, body: [SIMD3<Float>]?) -> SpaceFrame {
    var f = SpaceFrame(); var s = hear(t); let dt = Float(eye.last < 0 ? 1 / fps : t - eye.last); eye.last = t
    // As in the app: loudness rises within a picture and falls over a third of a second.
    eye.loud = eye.loud < 0 ? s.loud : eye.loud + (s.loud - eye.loud) * (1 - exp(-dt / (s.loud > eye.loud ? 0.008 : 0.12))); s.loud = eye.loud
    // The joints are new 30 times a second, whatever the film does. Speeds only count then.
    let shotNow = Int(((from + t) * 30).rounded()), isNew = shotNow != eye.seen; eye.step = eye.seen < 0 ? 1 / 30 : Float(max(1, shotNow - eye.seen)) / 30; eye.seen = shotNow
    let beats = t * bpm / 60, phase = Float(beats - floor(beats)), thump = exp(-phase * 6)
    f.view = SIMD4(aspect, 1 / Float(H), has("dark") ? 1 : 0.2, Float(option("quality") ?? "1")!)
    eye.travel += dt * (0.25 + 0.9 * s.energy + 3.4 * s.drop * s.drop) * (1 - 0.92 * s.hush)
    f.time = SIMD4(Float(t.truncatingRemainder(dividingBy: 1024)), Float(t), eye.travel, seed)
    f.beat = SIMD4(phase, Float(beats.truncatingRemainder(dividingBy: 1024)), Float((beats / 4).truncatingRemainder(dividingBy: 1)), Float(bpm / 60))
    f.sound = SIMD4(s.loud * (0.35 + 0.65 * thump), s.loud * (0.5 + 0.2 * sin(Float(t) * 3.1)), s.loud * (0.35 + 0.4 * exp(-Float((beats * 2).truncatingRemainder(dividingBy: 1)) * 7)), s.loud)
    f.mood = SIMD4(s.energy, s.dance, s.drop, s.hush)
    let opens = Float(min(1, max(0, (t - 0.1) / 1.9))), veil = option("veil").map { Float($0)! } ?? (kind == 3 ? { let k = Float(min(1, max(0, (t - change!) / length))); return 1 - k * k * (3 - 2 * k) }() : opens * opens * (3 - 2 * opens))
    f.veil = SIMD4(veil, 0, -0.10, -0.30)
    let list = tint ?? one.colours
    (f.c0, f.c1, f.c2, f.c3, f.c4) = (SIMD4(list[0], 1), SIMD4(list[1], 1), SIMD4(list[2], 1), SIMD4(list[3], 1), SIMD4(list[4], 1))
    if let body {
        let head = body[0], neck = body[1], root = body[2], feet = [body[8], body[14]], tall = max(0.2, head.y + 0.08 - min(feet[0].y, feet[1].y))
        f.dancer = SIMD4(root.x, (root.y + neck.y) / 2, tall, 1)
        f.head = SIMD4(head.x, head.y + 0.015, tall * 0.085, song == "drop" && t >= 6 ? max(0.001, Float((t - 6) * bpm / 60)) : 999)
        for (i, j) in [5, 11].enumerated() {
            let p = SIMD2(body[j].x, body[j].y), v = simd_distance(p, eye.hands[i]) / eye.step
            if isNew { eye.speeds[i] += (min(6, v) - eye.speeds[i]) * 0.4; eye.hands[i] = p }
        }
        (f.left, f.right) = (SIMD4(eye.hands[0].x, eye.hands[0].y, eye.speeds[0], 0), SIMD4(eye.hands[1].x, eye.hands[1].y, eye.speeds[1], 0))
        f.feet = SIMD4(feet[0].x, feet[0].y, feet[1].x, feet[1].y)
        // The floor stays where it is when somebody jumps.
        if isNew { steps.see(feet.map { SIMD2($0.x, $0.y) }, dt: eye.step, beats: beats, dance: s.dance * (1 - s.hush), drop: s.drop) }
        f.veil.w = steps.floor!
        eye.at += (SIMD2(root.x * 0.35, (root.y - 0.0) * 0.12) - eye.at) * (1 - exp(-dt * 3))
    }
    everybody(&f, bodies(shotNow, room), t, dt, isNew)
    f.eye = SIMD4(eye.at.x + 0.022 * sin(Float(t) * 0.31), eye.at.y + 0.016 * sin(Float(t) * 0.23 + 1), 0.018 * sin(Float(t) * 0.17), 0)
    f.juju = SIMD4(0.10, f.veil.w + 0.05, 0.24, 0)
    let index = Int(((from + t) * 30).rounded())
    if places.indices.contains(index) {
        let p = places[index], k = room > aspect ? 1 : aspect / room, side = p[3] * k
        f.juju = SIMD4((p[1] - room / 2) * k, (p[2] - 0.5) * k + side * (0.5 - p[4]), side * 0.57, side)
    }
    return f
}

// MARK: - Drawing

let half = (W / 2, H / 2)
struct Set { let back, aura, front: any MTLRenderPipelineState }
let brushes = ([one] + (two.map { [$0] } ?? [])).map { Set(back: brush($0.name + "_back", .rgba16Float), aura: brush($0.name + "_aura", .rgba16Float), front: brush(shader($0.name + "_front_on") == nil ? $0.name + "_front" : $0.name + "_front_on", .rgba16Float)) }
func extra(_ name: String, over: Bool = false) -> (any MTLRenderPipelineState)? { shader(name).map { _ in brush(name, .rgba16Float, over: over) } }
let warp = change == nil ? nil : extra("change"), fade = shader("change") == nil, isLive = shader("ground_live") != nil, ground = extra(isLive ? "ground_live" : "ground"), burst = extra("touch", over: true), echo = extra("echo", over: true), lay = brush("lay", .rgba16Float, over: true), cut = brush(shader("echo_cutout") == nil ? "cutout" : "echo_cutout", .rgba8Unorm_srgb)
let finish = brush("finish", .bgra8Unorm)
/// What a warm phone leaves out. The engine takes the same steps.
let calm = Float(option("quality") ?? "1")!, tall = calm > 0.85 ? 360 : calm > 0.55 ? 288 : 216, finer = calm > 0.55, from4 = calm > 0.85 ? 4 : calm > 0.55 ? 6 : 8, softly = calm > 0.85 ? 2 : calm > 0.55 ? 3 : 4, rest = calm > 0.85 ? 2 : calm > 0.55 ? 3 : 4
let revealing = brush("reveal", .rgba16Float), softReveal = canvas(W / softly, H / softly)
let mend = kernel("mend"), mended = canvas(384, 512, .r8Unorm), refine = kernel("refine"), lightWide = kernel("light_wide"), lightLamp = kernel("light_lamp"), bloomFirst = kernel("bloom_first"), bloomDown = kernel("bloom_down"), bloomUp = kernel("bloom_up")
let cw = calm > 0.85 ? 192 : 144, ch = calm > 0.85 ? 256 : 192, fit = canvas(cw, ch), own = canvas(cw, ch), old = canvas(cw, ch), wide = canvas(W / 32, H / 32), lamps = [canvas(8, 1), canvas(8, 1)]
let seedKernel = kernel("outline_seed"), jump = kernel("outline_jump"), end = kernel("outline_end")
let backs = [canvas(half.0, half.1), canvas(half.0, half.1)], auras = [canvas(half.0, half.1), canvas(half.0, half.1)], fronts = [canvas(half.0, half.1), canvas(half.0, half.1)]
let floors = [canvas(half.0, half.1), canvas(half.0, half.1)]
let mixed = [canvas(half.0, half.1), canvas(half.0, half.1), canvas(half.0, half.1)]
let downs = (0...4).map { canvas((W / from4) >> $0, (H / from4) >> $0) }, ups = (0...3).map { canvas((W / from4) >> $0, (H / from4) >> $0) }, page = canvas(W, H, .bgra8Unorm, shared: true)
let oh = tall, ow = Int((Float(oh) * aspect).rounded()), floods = [canvas(ow, oh, .rg32Float), canvas(ow, oh, .rg32Float)], outline = canvas(ow, oh)
let nothing = canvas(4, 4, .r8Unorm, shared: true), black = canvas(4, 4, .bgra8Unorm, shared: true)
nothing.replace(region: MTLRegionMake2D(0, 0, 4, 4), mipmapLevel: 0, withBytes: [UInt8](repeating: 0, count: 16), bytesPerRow: 4)
black.replace(region: MTLRegionMake2D(0, 0, 4, 4), mipmapLevel: 0, withBytes: [UInt8](repeating: 40, count: 64), bytesPerRow: 16)

func paint(_ c: any MTLCommandBuffer, _ target: any MTLTexture, _ brush: any MTLRenderPipelineState, _ f: SpaceFrame, _ textures: [(any MTLTexture)?], clears: Bool = true, extra: SIMD4<Float>? = nil, finish: Finish? = nil, ages: [SIMD4<Float>]? = nil, slice: Int = 0) {
    let pass = MTLRenderPassDescriptor(); pass.colorAttachments[0].texture = target; pass.colorAttachments[0].slice = slice
    (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (clears ? .clear : .load, .store); pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
    let e = c.makeRenderCommandEncoder(descriptor: pass)!; var f = f
    e.setRenderPipelineState(brush)
    e.setVertexBytes(&f, length: MemoryLayout<SpaceFrame>.stride, index: 0); e.setFragmentBytes(&f, length: MemoryLayout<SpaceFrame>.stride, index: 0)
    if var extra { e.setFragmentBytes(&extra, length: 16, index: 1) }
    if let ages { e.setFragmentBytes(ages, length: 16 * ages.count, index: 1) }
    if var finish { e.setFragmentBytes(&finish, length: MemoryLayout<Finish>.stride, index: 1) }
    for (i, t) in textures.enumerated() { e.setFragmentTexture(t, index: i) }
    e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4); e.endEncoding()
}

// Earlier cut-outs for the echoes: a ring of 12, one every half beat.
let past: any MTLTexture = {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb, width: W / 3, height: H / 3, mipmapped: false)
    (d.textureType, d.arrayLength, d.usage, d.storageMode) = (.type2DArray, 12, [.renderTarget, .shaderRead], .private)
    return device.makeTexture(descriptor: d)!
}()
final class Past { var kept = [(at: Double, speed: Float)?](repeating: nil, count: 12), last = 0, body: [SIMD3<Float>]?, time = 0.0, speed: Float = 0, peak: Float = 0 }
let memory = Past()
func ages(_ t: Double, _ strength: Float) -> [SIMD4<Float>] { memory.kept.map { $0.map { SIMD4(Float(t - $0.at), Float((t - $0.at) * bpm / 60), $0.speed, strength) } ?? .zero } }
func shot(_ t: Double) -> (room: any MTLTexture, matte: any MTLTexture, wide: Float, body: [SIMD3<Float>]?) {
    let index = Int(((from + t) * 30).rounded())
    if !crowd.isEmpty, !has("nobody"), let (room, matte) = crowded(index) { let wide = Float(room.width) / Float(room.height); return (room, matte, wide, joints(index, wide)) }
    let room = picture("room", index, "jpg", .bgra8Unorm) ?? black, matte = has("nobody") ? nothing : picture("matte", index, "png", .r8Unorm) ?? nothing
    let wide = room === black ? 0.75 : Float(room.width) / Float(room.height)
    return (room, matte, wide, joints(index, wide))
}
/// Keeps a cut-out whenever a half beat has gone by. `body` is where the dancer is now.
func keep(_ t: Double, _ body: [SIMD3<Float>]?, _ c: (any MTLCommandBuffer)? = nil, _ now: (room: any MTLTexture, matte: any MTLTexture, wide: Float)? = nil) {
    if let body, let before = memory.body, t > memory.time, body[5] != before[5] || body[11] != before[11] || body[2] != before[2] { let v = [2, 5, 8, 11, 14].map { simd_distance(SIMD2(body[$0].x, body[$0].y), SIMD2(before[$0].x, before[$0].y)) }.max()! / Float(t - memory.time); memory.speed += (min(6, v) - memory.speed) * 0.4; memory.peak = max(memory.peak, memory.speed) }
    if body?.first != memory.body?.first || body?[2] != memory.body?[2] { (memory.body, memory.time) = (body, t) }
    let step = Int(floor(t * bpm / 30 + 1e-6))
    guard step != memory.last else { return }
    memory.last = step
    guard echo != nil, body != nil else { memory.kept[step % 12] = nil; return }
    let s = now ?? { let s = shot(t); return (s.room, s.matte, s.wide) }(), own = c ?? queue.makeCommandBuffer()!
    var f = SpaceFrame(); f.view = SIMD4(aspect, 1 / Float(H), 0, 1)
    paint(own, past, cut, f, [s.room, s.matte], extra: SIMD4(Float(W), Float(H), s.wide, 0), slice: step % 12)
    memory.kept[step % 12] = (t, memory.peak); memory.peak = 0  // the fastest moment since the last one, because good dancers stop on the beat
    if c == nil { own.commit() }
}

let only = option("only")
var outlined = -1
/// First: the outline and the finer cut-out.
func outlines(_ c: any MTLCommandBuffer, _ f: SpaceFrame, _ room: any MTLTexture, _ raw: any MTLTexture, _ roomShape: Float) {
    var f = f, how = SIMD4<Float>(Float(W), Float(H), roomShape, 0); let matte = mended
    let k = c.makeComputeCommandEncoder(dispatchType: .concurrent)!; var shape = SIMD4(aspect, roomShape, 0, 0), now = 0
    func run(_ p: any MTLComputePipelineState, _ a: any MTLTexture, _ b: any MTLTexture, _ stride: Int32? = nil) {
        k.setComputePipelineState(p); k.setTexture(a, index: 0); k.setTexture(b, index: 1); k.setBytes(&shape, length: 16, index: 0)
        if var stride { k.setBytes(&stride, length: 4, index: 1) }
        k.dispatchThreads(MTLSize(width: ow, height: oh, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    }
    k.setComputePipelineState(mend); for (i, t) in [room, raw, mended].enumerated() { k.setTexture(t, index: i) }
    k.setBytes(&f, length: MemoryLayout<SpaceFrame>.stride, index: 0); k.setBytes(&how, length: 16, index: 1)
    k.dispatchThreads(MTLSize(width: mended.width, height: mended.height, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
    k.memoryBarrier(scope: .textures)
    // The finer cut-out and the outline don't need each other, so they run side by side.
    if finer { k.setComputePipelineState(refine); for (i, t) in [room, matte, fit, own, old].enumerated() { k.setTexture(t, index: i) } }
    if finer { k.dispatchThreads(MTLSize(width: cw, height: ch, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1)) }
    run(seedKernel, matte, floods[0])
    for step in (oh > 300 ? [128] : []) + [64, 32, 16, 8, 4, 2, 1] { k.memoryBarrier(scope: .textures); run(jump, floods[now], floods[1 - now], Int32(step)); now = 1 - now }
    k.memoryBarrier(scope: .textures); k.setTexture(matte, index: 2); run(end, floods[now], outline)
    k.endEncoding()
}
/// The lamps of this picture and of the one before, so that they can move softly.
var lit = (at: -1.0, now: 0)
/// Then, with the world drawn: where its light comes from, and the bloom. layers are back (with ground and echoes on it), aura and front.
func light(_ c: any MTLCommandBuffer, _ f: SpaceFrame, _ layers: [any MTLTexture], _ room: any MTLTexture, _ matte: any MTLTexture, _ roomShape: Float) {
    var f = f
    let k = c.makeComputeCommandEncoder(dispatchType: .concurrent)!
    func run(_ p: any MTLComputePipelineState, _ textures: [any MTLTexture], _ size: any MTLTexture) {
        k.setComputePipelineState(p); for (i, t) in textures.enumerated() { k.setTexture(t, index: i) }
        k.dispatchThreads(MTLSize(width: size.width, height: size.height, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
    }
    var how = SIMD4<Float>(0.55, roomShape, 0, 0); k.setBytes(&f, length: MemoryLayout<SpaceFrame>.stride, index: 0); k.setBytes(&how, length: 16, index: 1)
    run(bloomFirst, [layers[0], layers[1], matte, downs[0], layers[2]], downs[0])
    // Where the lamps are changes slowly, and the lamps have weight anyway. So this isn't done in every picture.
    let since = Double(f.time.x) - lit.at, due = lit.at < 0 || since < 0 || since >= Double(rest) / 60 - 0.002
    if due { run(lightWide, [layers[0], layers[1], wide], wide) }
    for i in 1..<downs.count { k.memoryBarrier(scope: .textures); run(bloomDown, [downs[i - 1], downs[i]], downs[i]) }
    for i in (0..<downs.count - 1).reversed() { k.memoryBarrier(scope: .textures); run(bloomUp, [downs[i], i == downs.count - 2 ? downs[i + 1] : ups[i + 1], ups[i]], ups[i]) }
    if due {
        k.memoryBarrier(scope: .textures); k.setComputePipelineState(lightLamp); let fresh = lit.at < 0 || Double(f.time.x) < lit.at || Double(f.time.x) - lit.at > 0.5
        how.z = fresh ? 0 : f.time.x - Float(lit.at); k.setBytes(&how, length: 16, index: 1); lit = (Double(f.time.x), 1 - lit.now)
        for (i, t) in [wide, room, lamps[lit.now], finer ? own : nil, ups[0], lamps[1 - lit.now]].enumerated() { k.setTexture(t, index: i) }
        k.setThreadgroupMemoryLength(16 * 5 * 64, index: 0); k.dispatchThreadgroups(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 32, depth: 1))
    }
    k.endEncoding()
}
func finishers(_ layers: [any MTLTexture], _ room: any MTLTexture, _ matte: any MTLTexture, _ juju: any MTLTexture) -> [(any MTLTexture)?] { [room, matte, layers[0], layers[1], ups[0], outline, noise, layers[2], juju, finer ? fit : nil, finer ? own : nil, finer ? old : nil, wide, lamps[lit.now], softReveal] }
func grading(_ roomShape: Float) -> Finish { var how = Finish(); how.size = SIMD4(Float(W), Float(H), roomShape, 0); return how }
/// Last: everything together.
func picture(_ c: any MTLCommandBuffer, _ f: SpaceFrame, _ all: [any MTLTexture], _ room: any MTLTexture, _ matte: any MTLTexture, _ roomShape: Float, juju: any MTLTexture) {
    var layers = all
    light(c, f, layers, room, matte, roomShape)
    if let only { let empty = canvas(2, 2); if !["back", "ground", "echo"].contains(only) { layers[0] = empty }; if only != "aura" { layers[1] = empty }; if only != "front" { layers[2] = empty } }
    if f.veil.x > 0, f.veil.x < 1 { paint(c, softReveal, revealing, f, [room, noise, lamps[lit.now]], finish: grading(roomShape)) }
    paint(c, page, finish, f, finishers(layers, room, only == nil || only == "room" ? matte : nothing, juju), finish: grading(roomShape))
}
func draw(_ t: Double) -> Double {
    let (room, raw, roomShape, body) = shot(t), f = frame(t, room: roomShape, body: body), c = queue.makeCommandBuffer()!
    // The outline belongs to the camera's picture, so it's only worked out 30 times a second.
    let taken = Int(((from + t) * 30).rounded()); if taken != outlined { outlines(c, f, room, raw, roomShape); outlined = taken }
    let matte = mended
    keep(t, body, c, (room, matte, roomShape))

    let changed = kind == 0 && change.map { t >= $0 } == true, through = passage(t)
    let live = change == nil || kind > 0 ? [0] : through <= 0 ? [0] : through >= 1 ? [1] : [0, 1]
    var g = f; g.veil.y = through
    func dressed(_ i: Int) -> SpaceFrame {
        var d = g; d.eye.w = Float((i == 1 ? two! : one).ground)
        if i == 1, let change { d.time.y = Float(max(0, t - change + length * 0.4)) }
        if i == 1, let w = two, tint == nil { (d.c0, d.c1, d.c2, d.c3, d.c4) = (SIMD4(w.colours[0], 1), SIMD4(w.colours[1], 1), SIMD4(w.colours[2], 1), SIMD4(w.colours[3], 1), SIMD4(w.colours[4], 1)) }
        return d
    }
    for i in live {
        paint(c, backs[i], brushes[i].back, dressed(i), [noise]); paint(c, auras[i], brushes[i].aura, dressed(i), [noise, outline]); paint(c, fronts[i], brushes[i].front, dressed(i), [noise, outline])
        if let ground, dressed(i).eye.w > 0 {
            paint(c, floors[i], ground, dressed(i), [noise, room, matte, backs[i], outline] + (isLive ? [auras[i], only == nil ? juju(Int(((from + t) * 30).rounded())) : clear, wide] : []), ages: isLive ? steps.all : nil); paint(c, backs[i], lay, dressed(i), [floors[i]], clears: only == "ground")
        }
    }
    var layers = [backs[live[0]], auras[live[0]], fronts[live[0]]], last = dressed(changed ? 1 : 0)
    // Lift-off and landing are one world on its own. Both ends are held, or the aura would show in the room.
    if live.count == 2 || kind == 1 && through < 1 || kind == 3 && through > 0 {
        for (n, both) in [backs, auras, fronts].enumerated() {
            let pair = kind > 0 ? [both[0], both[0]] : both
            if let warp { paint(c, mixed[n], warp, last, [pair[0], pair[1], noise, outline], extra: SIMD4(through, Float(n), Float(kind), has("still") ? 1 : 0)) } else { layers[n] = pair[changed ? 1 : 0] }
        }
        if warp != nil { layers = mixed }
        // The light on the dancer turns with the opening.
        if kind == 0 {
            let a = dressed(0), b = dressed(1), u = min(1, max(0, (through - 0.38) / 0.37)), k = u * u * (3 - 2 * u)
            (last.c0, last.c1, last.c2, last.c3, last.c4) = (blend(a.c0, b.c0, k), blend(a.c1, b.c1, k), blend(a.c2, b.c2, k), blend(a.c3, b.c3, k), blend(a.c4, b.c4, k))
        }
    }
    let faint = live.count == 2 ? one.echoes + (two!.echoes - one.echoes) * through * through * (3 - 2 * through) : (live[0] == 1 ? two! : one).echoes
    if let echo, faint > 0 { paint(c, layers[0], echo, last, [noise, outline, past], clears: only == "echo", ages: ages(t, faint)) }
    // Two hands met: light, in the layer in front of everybody, which keeps clear of every face.
    if let burst, last.touch.z >= 0 { paint(c, layers[2], burst, last, [noise, outline], clears: false) }
    picture(c, last, layers, room, matte, roomShape, juju: only == nil ? juju(Int(((from + t) * 30).rounded())) : clear)
    c.commit(); c.waitUntilCompleted()
    if let error = c.error { fail("the GPU gave up: \(error)") }
    if has("marks"), let body { mark(body) }
    return c.gpuEndTime - c.gpuStartTime
}
var pixels = [UInt8](repeating: 0, count: W * H * 4)
func read() { page.getBytes(&pixels, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0) }
func mark(_ body: [SIMD3<Float>]) {
    read()
    for j in body { let x = Int((j.x / aspect + 0.5) * Float(W)), y = Int((0.5 - j.y) * Float(H)); for a in -5...5 { for b in -5...5 where (0..<W).contains(x + a) && (0..<H).contains(y + b) { let k = ((y + b) * W + x + a) * 4; pixels[k] = 0; pixels[k + 1] = 255; pixels[k + 2] = 60 } } }
    page.replace(region: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0, withBytes: pixels, bytesPerRow: W * 4)
}
func image() -> CGImage {
    read()
    return CGImage(width: W, height: H, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                   provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
}

if fade, two != nil { print("There’s no shader called “change” in the kit yet, so this is a hard cut.") }
if has("cost") {
    for i in 0..<90 { _ = draw(Double(i) / fps + 3) }
    let now = shot(6); var f = frame(6, room: 0.75, body: now.body); f.eye.w = Float(one.ground)
    print("\(one.name) at \(W)x\(H), layers at half of that. This Mac, the fastest tenth of 80, because others use it too. A phone needs about ten times as long.")
    var list: [(String, any MTLRenderPipelineState, [any MTLTexture], [SIMD4<Float>]?)] = [("back", brushes[0].back, [noise], nil), ("aura", brushes[0].aura, [noise, outline], nil), ("front", brushes[0].front, [noise, outline], nil)]
    if let ground { list.append(("ground", ground, [noise, now.room, now.matte, backs[0], outline] + (isLive ? [auras[0], juju(Int((from + 6) * 30)), wide] : []), isLive ? steps.all : nil)) }
    if let echo { list.append(("echo", echo, [noise, outline, past], ages(6, 1))) }
    for (name, brush, textures, ages) in list {
        var all = [Double]()
        for _ in 0..<80 { let c = queue.makeCommandBuffer()!; paint(c, backs[1], brush, f, textures, ages: ages); c.commit(); c.waitUntilCompleted(); all.append(c.gpuEndTime - c.gpuStartTime) }
        print(String(format: "  %@ %.3f ms", name.padding(toLength: 6, withPad: " ", startingAt: 0), all.sorted()[8] * 1000))
    }
    // The stage: outline, cut-out, light, bloom and the final picture. All of it, then part by part, then in the middle of the reveal.
    func time(_ name: String, _ work: (any MTLCommandBuffer) -> Void) {
        var all = [Double]()
        for _ in 0..<80 { let c = queue.makeCommandBuffer()!; work(c); c.commit(); c.waitUntilCompleted(); all.append(c.gpuEndTime - c.gpuStartTime) }
        print(String(format: "  %@ %.3f ms", name.padding(toLength: 9, withPad: " ", startingAt: 0), all.sorted()[8] * 1000))
    }
    let friend = juju(Int((from + 6) * 30)), layers = [backs[0], auras[0], fronts[0]]
    f.veil.x = 1
    time("stage") { outlines($0, f, now.room, now.matte, now.wide); picture($0, f, layers, now.room, now.matte, now.wide, juju: friend) }
    time(" outline") { outlines($0, f, now.room, now.matte, now.wide) }
    time(" light") { light($0, f, layers, now.room, now.matte, now.wide) }
    time(" finish") { paint($0, page, finish, f, finishers(layers, now.room, now.matte, friend), finish: grading(now.wide)) }
    f.veil.x = 0.5
    time("reveal") { outlines($0, f, now.room, now.matte, now.wide); picture($0, f, layers, now.room, now.matte, now.wide, juju: friend) }
    exit(0)
}
guard let out = option("out") else { fail("where to? --out film.mp4 or --out sheet.png") }
if out.hasSuffix(".png") {
    let times = (option("stills") ?? "0.5,2,4,6,8,10").split(separator: ",").map { Double($0)! }, columns = min(times.count, Int(option("columns") ?? "6")!), rows = (times.count + columns - 1) / columns
    let scale = min(1, 2400 / CGFloat(columns * W)), w = CGFloat(W) * scale, h = CGFloat(H) * scale
    let sheet = CGContext(data: nil, width: Int(w) * columns, height: Int(h) * rows, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    sheet.interpolationQuality = .high
    var t = 0.0
    for (i, time) in times.enumerated() {
        while t < time - 0.5 / fps { let body = joints(Int(((from + t) * 30).rounded()), 0.75); _ = frame(t, room: 0.75, body: body); keep(t, body); t += 1 / fps }
        _ = draw(time); t = time + 1 / fps
        sheet.draw(image(), in: CGRect(x: CGFloat(i % columns) * w.rounded(.down), y: CGFloat(rows - 1 - i / columns) * h.rounded(.down), width: w, height: h))
    }
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(d, sheet.makeImage()!, nil); CGImageDestinationFinalize(d)
} else {
    let p = Process(), pipe = Pipe(); p.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg"); p.standardInput = pipe
    p.arguments = ["-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(W)x\(H)", "-r", "\(fps)", "-i", "-", "-an", "-c:v", "h264_videotoolbox", "-b:v", "14M", "-pix_fmt", "yuv420p", "-movflags", "+faststart", out]
    try! p.run()
    for i in 0..<Int(seconds * fps) { _ = draw(Double(i) / fps); read(); pixels.withUnsafeBytes { try! pipe.fileHandleForWriting.write(contentsOf: $0) } }
    try! pipe.fileHandleForWriting.close(); p.waitUntilExit()
}
print(out)
