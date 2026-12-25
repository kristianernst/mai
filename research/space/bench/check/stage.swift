// The stage of the check: one world at any size, song, clock and skin. Draws exactly what bench/space.swift draws, layer by layer.
import AppKit
import Metal
import simd

struct Frame {
    var view = SIMD4<Float>.zero, time = SIMD4<Float>.zero, beat = SIMD4<Float>.zero, sound = SIMD4<Float>.zero, mood = SIMD4<Float>.zero, veil = SIMD4<Float>.zero, eye = SIMD4<Float>.zero
    var c0 = SIMD4<Float>.zero, c1 = SIMD4<Float>.zero, c2 = SIMD4<Float>.zero, c3 = SIMD4<Float>.zero, c4 = SIMD4<Float>.zero
    var dancer = SIMD4<Float>.zero, head = SIMD4<Float>.zero, left = SIMD4<Float>.zero, right = SIMD4<Float>.zero, feet = SIMD4<Float>.zero, juju = SIMD4<Float>.zero
    var trail = (Hand(), Hand(), Hand(), Hand(), Hand(), Hand(), Hand(), Hand())
    var people = SIMD4<Float>.zero, heads = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero), steps = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero), touch = SIMD4<Float>(0, 0, -1, 0)
    var reach = (SIMD4<Float>(1, 1, -1, -1), SIMD4<Float>(1, 1, -1, -1), SIMD4<Float>(1, 1, -1, -1), SIMD4<Float>(1, 1, -1, -1), SIMD4<Float>(1, 1, -1, -1), SIMD4<Float>(1, 1, -1, -1), SIMD4<Float>(1, 1, -1, -1), SIMD4<Float>(1, 1, -1, -1))
    /// Four people with all their hands in the air and moving, as far as a world can tell. For the time it takes, not for the looks.
    func crowded() -> Frame {
        var f = self; f.trail = (trail.0, trail.1, trail.0, trail.1, trail.0, trail.1, trail.0, trail.1); f.reach = (reach.0, reach.1, reach.0, reach.1, reach.0, reach.1, reach.0, reach.1); f.people = SIMD4(4, 1, 0.8, 0)
        func beside(_ x: Float) -> SIMD4<Float> { SIMD4(head.x + x, head.y, head.z, 1) }; func below(_ x: Float) -> SIMD4<Float> { feet + SIMD4(x, 0, x, 0) }
        f.heads = (beside(0), beside(0.16), beside(-0.16), beside(0.28)); f.steps = (below(0), below(0.16), below(-0.16), below(0.28)); return f
    }
}
/// 16 places of one hand.
struct Hand { var a = SIMD16<Float>(repeating: -1), b = SIMD16<Float>(repeating: -1), c = SIMD16<Float>(repeating: -1), d = SIMD16<Float>(repeating: -1) }
struct Finish { var size = SIMD4<Float>.zero, grade = SIMD4<Float>(1, 1.06, 0.20, 0.018) }
struct Oops: Error { let text: String }

let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent(), root = here.appending(path: "../..").standardizedFileURL
// KIT=folder tries out a changed kit, as in bench/space.swift. OUT keeps its results apart.
let kit = ProcessInfo.processInfo.environment["KIT"].map { URL(fileURLWithPath: $0) } ?? worlds, worlds = root.appending(path: "../../Mai/UI/Space/Shaders").standardizedFileURL, scratch = URL(fileURLWithPath: ProcessInfo.processInfo.environment["OUT"] ?? "/tmp/space-check"), footage = URL(fileURLWithPath: "/tmp/juju-space-bench/show")
/// The files of the kit but Space.h: every one that isn't a world.
let kitFiles = ((try? FileManager.default.contentsOfDirectory(atPath: kit.path)) ?? []).filter { $0.hasSuffix(".metal") && (try? text(kit.appending(path: $0)).contains("\nSPACE_WORLD(")) == false }.sorted()
let device = MTLCreateSystemDefaultDevice()!, queue = device.makeCommandQueue(maxCommandBufferCount: 128)!

// MARK: - Shaders

func text(_ url: URL) throws -> String { do { return try String(contentsOf: url, encoding: .utf8) } catch { throw Oops(text: "can't read \(url.path)") } }
func part(_ url: URL) throws -> String { "#line 1 \"\(url.lastPathComponent)\"\n" + (try text(url)).replacingOccurrences(of: #"(?m)^\s*#include\s+"Space\.h".*$"#, with: "", options: .regularExpression) + "\n" }
func compile(_ source: String) throws -> any MTLLibrary {
    let o = MTLCompileOptions(); o.languageVersion = .version3_2; o.mathMode = .fast
    do { return try device.makeLibrary(source: part(kit.appending(path: "Space.h")) + source, options: o) }
    catch { throw Oops(text: "\(error.localizedDescription)".components(separatedBy: "\n").first { $0.contains("error:") } ?? "\(error)") }
}
struct World {
    let id: String, name: String, colours: [SIMD3<Float>], ground: Int, echoes: Float, library: any MTLLibrary
    init(_ id: String) throws {
        let source = try text(worlds.appending(path: id + ".metal")), lines = source.components(separatedBy: "\n")
        func line(_ key: String) -> String? { lines.first { $0.hasPrefix("// \(key):") }.map { $0.dropFirst(key.count + 4).trimmingCharacters(in: .whitespaces) } }
        self.id = id; name = line("name") ?? id
        colours = (line("colours") ?? "").matches(of: #/\#([0-9A-Fa-f]{6})/#).map { m in
            let v = Int(m.1, radix: 16)!
            return SIMD3(linear(Float(v >> 16 & 255) / 255), linear(Float(v >> 8 & 255) / 255), linear(Float(v & 255) / 255))
        }
        guard colours.count == 5 else { throw Oops(text: "needs one line “// colours: #deep #body #accent #glow #spark”") }
        ground = ["none", "glass", "water", "dust", "grid"].firstIndex(of: line("ground") ?? "glass") ?? 1
        echoes = min(1, max(0, line("echoes").flatMap(Float.init) ?? 1))
        library = try compile(part(worlds.appending(path: id + ".metal")))
        guard library.makeFunction(name: id + "_back") != nil || library.functionNames.contains(where: { $0.hasSuffix(id + "_back") }) else { throw Oops(text: "needs SPACE_WORLD(\(id)) at the end") }
    }
}
func linear(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }

final class Kit: @unchecked Sendable {
    let libraries: [any MTLLibrary]; var missing = [String]()
    init() throws {
        var all = [try compile(part(kit.appending(path: "Stage.metal")) + part(here.appending(path: "check.metal")))]
        for name in kitFiles where name != "Stage.metal" {
            do { all.append(try compile(part(kit.appending(path: name)))) } catch { missing.append("\(name) doesn't compile: \((error as? Oops)?.text ?? "")") }
        }
        libraries = all
        let b = device.makeBuffer(length: 4, options: .storageModeShared)!, c = queue.makeCommandBuffer()!, e = c.makeComputeCommandEncoder()!
        e.setComputePipelineState(kernel("check_size")); e.setBuffer(b, offset: 0, index: 0); e.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1)); e.endEncoding(); c.go()
        let size = Int(b.contents().load(as: UInt32.self))
        guard size == MemoryLayout<Frame>.stride else { throw Oops(text: "Frame in Space.h has \(size) bytes now, the check still fills \(MemoryLayout<Frame>.stride). bench/check/stage.swift must follow first (Checks)") }
    }
    func function(_ name: String, _ more: (any MTLLibrary)? = nil) -> (any MTLFunction)? {
        for l in libraries + (more.map { [$0] } ?? []) { for n in [name, "space::" + name] { if let f = l.makeFunction(name: n) { return f } } }
        return nil
    }
    private var made = [String: any MTLRenderPipelineState](), kernels = [String: any MTLComputePipelineState](); private let lock = NSLock()
    func brush(_ name: String, _ format: MTLPixelFormat = .rgba16Float, from world: World? = nil, adds: Bool = false, over: Bool = false) -> (any MTLRenderPipelineState)? {
        let key = "\(name) \(format.rawValue) \(adds) \(over)"; if let old = lock.withLock({ made[key] }) { return old }
        guard let new = make(name, format, world, adds, over) else { return nil }
        lock.withLock { made[key] = new }; return new
    }
    private func make(_ name: String, _ format: MTLPixelFormat, _ world: World?, _ adds: Bool, _ over: Bool) -> (any MTLRenderPipelineState)? {
        let d = MTLRenderPipelineDescriptor(); d.vertexFunction = function("quad")
        guard let f = function(name, world?.library) else { return nil }
        d.fragmentFunction = f; let c = d.colorAttachments[0]!; c.pixelFormat = format
        if adds || over { (c.isBlendingEnabled, c.destinationRGBBlendFactor, c.destinationAlphaBlendFactor) = (true, adds ? .one : .oneMinusSourceAlpha, adds ? .one : .oneMinusSourceAlpha) }
        return try? device.makeRenderPipelineState(descriptor: d)
    }
    func kernel(_ name: String) -> any MTLComputePipelineState {
        if let old = lock.withLock({ kernels[name] }) { return old }
        let new = try! device.makeComputePipelineState(function: function(name)!); lock.withLock { kernels[name] = new }; return new
    }
}
func canvas(_ w: Int, _ h: Int, _ format: MTLPixelFormat = .rgba16Float, shared: Bool = false) -> any MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: max(1, w), height: max(1, h), mipmapped: false)
    (d.usage, d.storageMode) = ([.renderTarget, .shaderRead, .shaderWrite], shared ? .shared : .private)
    return device.makeTexture(descriptor: d)!
}

/// Four noises that tile: r soft clouds, g ridges, b cells, a fine grain. The same as in bench/space.swift, kept on disk because it takes a while.
let noise: any MTLTexture = {
    let n = 512, kept = scratch.appending(path: "noise-1.raw"); var bytes = [UInt8](repeating: 0, count: n * n * 4)
    if let old = try? Data(contentsOf: kept), old.count == bytes.count { bytes = [UInt8](old) } else {
        func h(_ x: Int, _ y: Int, _ s: UInt32) -> Float { var v = UInt32(truncatingIfNeeded: x) &* 374761393 &+ UInt32(truncatingIfNeeded: y) &* 668265263 &+ s &* 2246822519; v = (v ^ (v >> 13)) &* 1274126177; return Float((v ^ (v >> 16)) & 0xffff) / 65535 }
        func value(_ x: Float, _ y: Float, _ period: Int, _ s: UInt32) -> Float {
            let i = Int(floor(x)), j = Int(floor(y)); var f = x - Float(i), g = y - Float(j); f = f * f * f * (f * (f * 6 - 15) + 10); g = g * g * g * (g * (g * 6 - 15) + 10)
            func at(_ a: Int, _ b: Int) -> Float { h(((a % period) + period) % period, ((b % period) + period) % period, s) }
            let p = at(i, j) + (at(i + 1, j) - at(i, j)) * f, q = at(i, j + 1) + (at(i + 1, j + 1) - at(i, j + 1)) * f
            return p + (q - p) * g
        }
        bytes.withUnsafeMutableBufferPointer { raw in
            let raw = Loose(raw)
            DispatchQueue.concurrentPerform(iterations: n) { y in
                for x in 0..<n {
                    let u = Float(x) / Float(n), v = Float(y) / Float(n); var soft: Float = 0, ridge: Float = 0, a: Float = 0.5, period = 6
                    for o in 0..<5 { let k = value(u * Float(period), v * Float(period), period, UInt32(o)); soft += a * k; ridge += a * (1 - abs(value(u * Float(period), v * Float(period), period, UInt32(o + 20)) * 2 - 1)); a *= 0.5; period *= 2 }
                    var cell: Float = 9; let cu = u * 16, cv = v * 16, ci = Int(cu), cj = Int(cv)
                    for b in -1...1 { for c in -1...1 { let p = ((ci + c) % 16 + 16) % 16, q = ((cj + b) % 16 + 16) % 16, dx = Float(ci + c) + h(p, q, 40) - cu, dy = Float(cj + b) + h(p, q, 41) - cv; cell = min(cell, dx * dx + dy * dy) } }
                    let k = (y * n + x) * 4, all = [min(1, max(0, (soft / 0.97 - 0.18) / 0.64)), min(1, ridge / 0.97), min(1, cell.squareRoot()), h(x, y, 77)]
                    for (c, value) in all.enumerated() { raw.p[k + c] = UInt8(value * 255) }
                }
            }
        }
        try? Data(bytes).write(to: kept, options: .atomic)
    }
    let t = device.makeTexture(descriptor: .texture2DDescriptor(pixelFormat: .rgba8Unorm, width: n, height: n, mipmapped: false))!
    t.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: bytes, bytesPerRow: n * 4)
    return t
}()
/// Lets threads that never touch the same place share an array.
struct Loose<T>: @unchecked Sendable { let p: UnsafeMutableBufferPointer<T>; init(_ p: UnsafeMutableBufferPointer<T>) { self.p = p } }

// MARK: - The dancer

typealias Body = [SIMD3<Float>]
/// Where Juju is in every picture. The check never draws Juju, but worlds leave room there.
let places = ((try? String(contentsOf: footage.appending(path: "juju.csv"), encoding: .utf8)) ?? "").split(separator: "\n").map { $0.split(separator: ",").compactMap { Float($0) } }
/// A room in the evening as a phone films it: little light, a warm cast, weak colour, flat blacks and noise. As in bench/space.swift.
func darken(_ p: inout [UInt8], _ seed: UInt32) {
    var r = seed &* 2654435761 | 1
    func noise() -> Float { r ^= r << 13; r ^= r >> 17; r ^= r << 5; return Float(r & 0xffff) / 65535 - 0.5 }
    for i in 0..<p.count / 4 {
        let b = Float(p[i * 4]), g = Float(p[i * 4 + 1]), r = Float(p[i * 4 + 2]), y = 0.2126 * r + 0.7152 * g + 0.0722 * b, n = (noise() + noise()) * 11
        func out(_ c: Float, _ k: Float) -> UInt8 { UInt8(max(0, min(255, 7 + (y + (c - y) * 0.75) * k + n + noise() * 7))) }
        (p[i * 4], p[i * 4 + 1], p[i * 4 + 2]) = (out(b, 0.30), out(g, 0.36), out(r, 0.42))
    }
}
let poses = (try? JSONSerialization.jsonObject(with: Data(contentsOf: footage.appending(path: "poses.json")))) as? [[String: Any]] ?? []
func joints(_ index: Int, _ aspect: Float) -> Body? {
    guard poses.indices.contains(index), let body = (poses[index]["bodies"] as? [[[Double]]])?.first else { return nil }
    let room: Float = 0.75, k = room > aspect ? 1 : aspect / room
    return body.map { SIMD3((Float($0[0]) - room / 2) * k, (Float($0[1]) - 0.5) * k, Float($0[2])) }
}
enum Skin: String, CaseIterable {
    case light, medium, dark
    /// What the lit side of the cheek becomes.
    var target: SIMD3<Float> { switch self { case .light: SIMD3(linear(0.92), linear(0.77), linear(0.68)); case .medium: SIMD3(linear(0.67), linear(0.46), linear(0.33)); case .dark: SIMD3(linear(0.34), linear(0.22), linear(0.165)) } }
}
/// One picture of the dancer, mirrored as on the phone.
func bytes(_ folder: String, _ index: Int, _ kind: String, _ w: Int, _ h: Int, grey: Bool) -> [UInt8]? {
    guard let s = CGImageSourceCreateWithURL(footage.appending(path: folder + String(format: "/%05d.", index) + kind) as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return nil }
    var out = [UInt8](repeating: 0, count: w * h * (grey ? 1 : 4))
    out.withUnsafeMutableBytes { raw in
        let c = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * (grey ? 1 : 4), space: grey ? CGColorSpaceCreateDeviceGray() : CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: grey ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        c.interpolationQuality = .medium; c.translateBy(x: CGFloat(w), y: 0); c.scaleBy(x: -1, y: 1); c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    return out
}
func upload(_ b: [UInt8], _ w: Int, _ h: Int, grey: Bool) -> any MTLTexture {
    let t = device.makeTexture(descriptor: .texture2DDescriptor(pixelFormat: grey ? .r8Unorm : .bgra8Unorm, width: w, height: h, mipmapped: false))!
    t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: b, bytesPerRow: w * (grey ? 1 : 4)); return t
}
struct Shot { let room: any MTLTexture, matte: any MTLTexture }
final class Film: @unchecked Sendable {
    private var kept = [Int: Shot](), lock = NSLock(), loading = NSLock()
    private func key(_ i: Int, _ dark: Bool) -> Int { dark ? -i - 1 : i }
    /// Small pictures are enough for films, and quick.
    func load(_ range: Range<Int>, dark: Bool) {
        loading.lock(); defer { loading.unlock() }
        let need = lock.withLock { range.filter { kept[key($0, dark)] == nil } }
        DispatchQueue.concurrentPerform(iterations: need.count) { i in let s = self.read(need[i], 270, 360, dark); self.lock.withLock { self.kept[self.key(need[i], dark)] = s } }
    }
    private func read(_ index: Int, _ w: Int, _ h: Int, _ dark: Bool) -> Shot? {
        guard var r = bytes("room", index, "jpg", w, h, grey: false), let m = bytes("matte", index, "png", 384, 512, grey: true) else { return nil }
        if dark { darken(&r, UInt32(index)) }
        return Shot(room: upload(r, w, h, grey: false), matte: upload(m, 384, 512, grey: true))
    }
    func small(_ index: Int, dark: Bool) -> Shot { func look() -> Shot? { lock.withLock { kept[key(index, dark)] } }; if let s = look() { return s }; load(index..<index + 1, dark: dark); return look()! }
    func large(_ index: Int, dark: Bool) -> Shot { read(index, 540, 720, dark)! }
    /// The same picture with other skin. Only the head is recoloured, nobody looks at the hands here.
    func recoloured(_ index: Int, _ skin: Skin, dark: Bool) -> any MTLTexture {
        let w = 540, h = 720; var b = bytes("room", index, "jpg", w, h, grey: false)!
        guard let head = joints(index, 0.75)?.first else { return upload(b, w, h, grey: false) }
        let cx = (head.x / 0.75 + 0.5) * Float(w), cy = (0.5 - head.y) * Float(h), lit = SIMD3<Float>(linear(190 / 255), linear(161 / 255), linear(141 / 255)), gain = skin.target / lit
        let neck = (0.5 - joints(index, 0.75)![1].y) * Float(h), low = Int(cy + (neck - cy) * 0.78)
        for y in max(0, Int(cy) - 60)..<min(h, low) { for x in max(0, Int(cx) - 45)..<min(w, Int(cx) + 45) {
            let k = (y * w + x) * 4, c = SIMD3(linear(Float(b[k + 2]) / 255), linear(Float(b[k + 1]) / 255), linear(Float(b[k]) / 255))
            let warm = c.y / max(0.001, c.x), bright = c.x
            // Skin is warmer than the wall and the eyes, and brighter than the hair. The shirt starts below.
            let k1 = min(1, max(0, (0.80 - warm) / 0.05)) * min(1, max(0, (bright - 0.12) / 0.06))
            let new = c * (SIMD3(repeating: 1) + (gain - 1) * k1)
            for (o, v) in [(2, new.x), (1, new.y), (0, new.z)] { let s = v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055; b[k + o] = UInt8(min(255, max(0, s * 255 + 0.5))) }
        } }
        if dark { darken(&b, UInt32(index)) }
        return upload(b, w, h, grey: false)
    }
}
let film = Film()

// MARK: - The song

struct Song {
    var kind = "groove", bpm = 120.0, dark = false, veil: Float?, quality: Float = 1, from = 14.0
    /// The dancer stands as they were at this second, and the eye rests. What still moves is the world.
    var frozen: Double?
    /// Music and beat rest too, only the clocks run.
    var steady = false
    var still = false, silent = false
    /// A change of worlds in the middle, and which one the world being checked is.
    var change: Double?
}
func hear(_ song: Song, _ t: Double) -> (energy: Float, loud: Float, drop: Float, hush: Float, dance: Float) {
    func ramp(_ a: Double, _ b: Double) -> Float { let k = Float(min(1, max(0, (t - a) / (b - a)))); return k * k * (3 - 2 * k) }
    if song.silent { return (0, 0, 0, 0, 0.2) }
    switch song.kind {
    case "calm": return (0.22, 0.35, 0, 0, 0.2)
    case "fast": return (0.95, 0.95, 0, 0, 0.9)
    case "drop": let bar = 4 * 60 / song.bpm; return (0.35 + 0.6 * ramp(5.9, 6.1), t < 5 ? 0.35 + 0.35 * ramp(0, 5) : t < 6 ? 0.12 : 1, t < 6 ? 0 : Float(max(0, 1 - (t - 6) / (2 * bar))), ramp(5, 5.25) * (1 - ramp(6.0, 6.3)), 0.3 + 0.6 * ramp(6, 7))
    default: return (0.6, 0.72, 0, 0, 0.55)
    }
}
let changeLength = 2.6
/// Two colours that meet without turning grey, as blend() in Space.h.
func blend(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ k: Float) -> SIMD4<Float> {
    let toLMS = simd_float3x3(rows: [SIMD3(0.4122214708, 0.5363325363, 0.0514459929), SIMD3(0.2119034982, 0.6806995451, 0.1073969566), SIMD3(0.0883024619, 0.2817188376, 0.6299787005)])
    func root(_ c: SIMD4<Float>) -> SIMD3<Float> { let l = toLMS * SIMD3(c.x, c.y, c.z); return SIMD3(cbrt(l.x), cbrt(l.y), cbrt(l.z)) }
    let l = root(a) + (root(b) - root(a)) * k; return SIMD4(simd_max(toLMS.inverse * (l * l * l), .zero), 1)
}

/// The way of one hand: where it is now, then where it was at every full tenth of a second.
func trail(_ past: [(at: Double, place: SIMD2<Float>, speed: Float)], _ t: Double) -> Hand {
    var h = Hand(), all = [Float](repeating: -1, count: 64)
    guard let newest = past.last, t - newest.at < 0.2 else { return h }
    func put(_ i: Int, _ p: SIMD2<Float>, _ ago: Double, _ speed: Float) { (all[i * 4], all[i * 4 + 1], all[i * 4 + 2], all[i * 4 + 3]) = (p.x, p.y, Float(ago), speed) }
    put(0, newest.place, t - newest.at, newest.speed)
    let tick = floor(newest.at * 10 - 0.15) / 10
    for i in 1..<16 {
        let time = tick - Double(i - 1) / 10, near = past.filter { abs($0.at - time) < 0.051 }; guard !near.isEmpty else { break }
        let w = near.map { Float(1 - abs($0.at - time) / 0.06) }, sum = w.reduce(0, +)
        put(i, zip(near, w).reduce(SIMD2.zero) { $0 + $1.0.place * $1.1 } / sum, t - time, zip(near, w).reduce(0) { $0 + $1.0.speed * $1.1 } / sum)
    }
    withUnsafeMutableBytes(of: &h) { raw in all.withUnsafeBytes { raw.copyMemory(from: $0) } }
    return h
}
/// Walks through a song. A picture depends on what came before: the eye, how far we've flown, the hands, and the echoes.
final class Walker {
    let song: Song, aspect: Float, pixel: Float
    var at = SIMD2<Float>.zero, travel: Float = 0, hands = [SIMD2<Float>](repeating: .zero, count: 2), speeds = [Float](repeating: 0, count: 2), last = -1.0, past = [[(at: Double, place: SIMD2<Float>, speed: Float)]](repeating: [], count: 2)
    var kept = [(at: Double, speed: Float)?](repeating: nil, count: 12), step = 0, before: Body?, time = 0.0, speed: Float = 0, peak: Float = 0
    init(_ song: Song, aspect: Float, pixel: Float) { (self.song, self.aspect, self.pixel) = (song, aspect, pixel) }
    func index(_ t: Double) -> Int { Int(((song.from + (song.frozen ?? t)) * 30).rounded()) }
    func ages(_ strength: Float) -> [SIMD4<Float>] { kept.map { $0.map { SIMD4(Float(time - $0.at), Float((time - $0.at) * song.bpm / 60), $0.speed, strength) } ?? .zero } }
    /// The slice a new echo goes to, whenever half a beat has gone by.
    func echo(_ t: Double, _ body: Body?) -> Int? {
        if let body, let before, t > time { let v = [2, 5, 8, 11, 14].map { simd_distance(SIMD2(body[$0].x, body[$0].y), SIMD2(before[$0].x, before[$0].y)) }.max()! / Float(t - time); speed += (min(6, v) - speed) * 0.4; peak = max(peak, speed) }
        (before, time) = (body, t)
        let now = Int(floor(t * song.bpm / 30 + 1e-6)); guard now != step else { return nil }
        step = now; kept[now % 12] = body == nil ? nil : (t, peak); peak = 0; return now % 12
    }
    /// Reduce Motion as the Director does it: the beat stands still, time runs at 12% and the flight at 5% (DIRECTOR.md).
    func frame(_ t: Double, _ world: World) -> Frame {
        var f = Frame(); let s = hear(song, t), dt = Float(last < 0 ? 1.0 / 60 : t - last); last = t
        let beats = song.steady ? 16.5 : t * song.bpm / 60, phase = Float(beats - floor(beats)), clock = song.still ? 20 + t * 0.12 : t
        // Reduce Motion: no beat in the light, and clocks that hardly move.
        let thump = song.still || song.steady ? 0.35 : exp(-phase * 6), tick = song.still || song.steady ? 0.35 : exp(-Float((beats * 2).truncatingRemainder(dividingBy: 1)) * 7)
        let middle = 0.5 + 0.2 * sin(song.steady || song.still ? 0 : Float(t) * 3.1)
        f.view = SIMD4(aspect, pixel, song.dark ? 1 : 0.2, song.quality)
        travel += dt * (0.25 + 0.9 * s.energy + 3.4 * s.drop * s.drop) * (1 - 0.92 * s.hush) * (song.still ? 0.05 : 1)
        f.time = SIMD4(Float(clock.truncatingRemainder(dividingBy: 1024)), Float(clock), travel, 0.37)
        f.beat = song.still ? SIMD4(0.5, 16.5, 0.125, Float(song.bpm / 60)) : SIMD4(phase, Float(beats.truncatingRemainder(dividingBy: 1024)), Float((beats / 4).truncatingRemainder(dividingBy: 1)), Float(song.bpm / 60))
        f.sound = SIMD4(s.loud * (0.35 + 0.65 * thump), s.loud * middle, s.loud * (0.35 + 0.4 * tick), s.loud)
        f.mood = SIMD4(s.energy, s.dance, s.drop, s.hush)
        let opens = Float(min(1, max(0, (t - 0.1) / 1.9))), veil = song.veil ?? opens * opens * (3 - 2 * opens)
        f.veil = SIMD4(veil, 0, -0.10, -0.30)
        (f.c0, f.c1, f.c2, f.c3, f.c4) = (SIMD4(world.colours[0], 1), SIMD4(world.colours[1], 1), SIMD4(world.colours[2], 1), SIMD4(world.colours[3], 1), SIMD4(world.colours[4], 1))
        if let body = joints(index(t), aspect) {
            let head = body[0], neck = body[1], hip = body[2], feet = [body[8], body[14]], tall = max(0.2, head.y + 0.08 - min(feet[0].y, feet[1].y))
            f.dancer = SIMD4(hip.x, (hip.y + neck.y) / 2, tall, 1); f.head = SIMD4(head.x, head.y + 0.015, tall * 0.085, 0)
            for (i, j) in [5, 11].enumerated() {
                let p = SIMD2(body[j].x, body[j].y), v = simd_distance(p, hands[i]) / max(0.001, dt)
                speeds[i] += (min(6, v) - speeds[i]) * 0.4; hands[i] = p
                let elbow = SIMD2(body[j - 1].x, body[j - 1].y); past[i].removeAll { t - $0.at > 1.8 || $0.at >= t }; past[i].append((t, p + (p - elbow) * 0.28, speeds[i]))
            }
            (f.left, f.right) = (SIMD4(hands[0].x, hands[0].y, speeds[0], 0), SIMD4(hands[1].x, hands[1].y, speeds[1], 0))
            f.feet = SIMD4(feet[0].x, feet[0].y, feet[1].x, feet[1].y); f.veil.w = min(feet[0].y, feet[1].y) - 0.02
            at += (SIMD2(hip.x * 0.35, hip.y * 0.12) - at) * (1 - exp(-dt * 3))
        }
        f.trail.0 = trail(past[0], t); f.trail.1 = trail(past[1], t)
        var boxes = [SIMD4<Float>](repeating: SIMD4(1, 1, -1, -1), count: 8)
        withUnsafeBytes(of: f.trail) { raw in
            for h in 0..<2 {
                var box = SIMD4<Float>(1, 1, -1, -1), first = true
                for i in 0..<16 {
                    let q = raw.load(fromByteOffset: (h * 16 + i) * 16, as: SIMD4<Float>.self); guard q.z >= 0 else { continue }
                    box = first ? SIMD4(q.x, q.y, q.x, q.y) : SIMD4(min(box.x, q.x), min(box.y, q.y), max(box.z, q.x), max(box.w, q.y)); first = false
                }
                boxes[h] = box
            }
        }
        withUnsafeMutableBytes(of: &f.reach) { raw in for h in 0..<8 { raw.storeBytes(of: boxes[h], toByteOffset: h * 16, as: SIMD4<Float>.self) } }
        if f.dancer.w > 0 { f.heads.0 = SIMD4(f.head.x, f.head.y, f.head.z, 1); f.steps.0 = f.feet; f.people = SIMD4(1, ((f.left.y > f.head.y ? 1 : 0) + (f.right.y > f.head.y ? 1 : 0)) / 2, 0, 0) }
        let drift = Float(song.frozen ?? clock)
        f.eye = SIMD4(at.x + 0.022 * sin(drift * 0.31), at.y + 0.016 * sin(drift * 0.23 + 1), 0.018 * sin(drift * 0.17), Float(world.ground))
        f.juju = SIMD4(0.10, f.veil.w + 0.05, 0.24, 0)
        if places.indices.contains(index(t)), places[index(t)].count > 4 { let p = places[index(t)], k = 0.75 > aspect ? 1 : aspect / 0.75, side = p[3] * k; f.juju = SIMD4((p[1] - 0.375) * k, (p[2] - 0.5) * k + side * (0.5 - p[4]), side * 0.57, side) }
        return f
    }
}

// MARK: - Time

/// The GPU writes down itself when every pass begins and ends. Times of whole commands are wrong on a busy Mac: one starts while the last is still running.
final class Clock {
    let buffer: any MTLCounterSampleBuffer; private(set) var passes = 0; let most: Int
    init?(_ most: Int) {
        guard device.supportsCounterSampling(.atStageBoundary), let set = device.counterSets?.first(where: { $0.name == MTLCommonCounterSet.timestamp.rawValue }) else { return nil }
        let d = MTLCounterSampleBufferDescriptor(); (d.counterSet, d.sampleCount, d.storageMode) = (set, most * 2, .shared)
        guard let b = try? device.makeCounterSampleBuffer(descriptor: d) else { return nil }; (buffer, self.most) = (b, most)
    }
    /// The place for the next pass, if there's one left.
    func next() -> Int? { guard passes < most else { return nil }; passes += 1; return passes * 2 - 2 }
    func reset() { passes = 0 }
    /// When every pass began and ended, in ms.
    func read() -> [(from: Double, to: Double)] {
        guard passes > 0, let data = try? buffer.resolveCounterRange(0..<passes * 2) else { return [] }
        return data.withUnsafeBytes { raw in let t = raw.bindMemory(to: MTLCounterResultTimestamp.self), zero = t[0].timestamp; return (0..<passes).map { (Double(Int64(bitPattern: t[$0 * 2].timestamp &- zero)) / 1e6, Double(Int64(bitPattern: t[$0 * 2 + 1].timestamp &- zero)) / 1e6) } }
    }
}
/// Set while speed is measured, which happens on one thread, before everything else.
nonisolated(unsafe) var clock: Clock?
func compute(_ c: any MTLCommandBuffer) -> any MTLComputeCommandEncoder {
    let d = MTLComputePassDescriptor(); d.dispatchType = .concurrent
    if let clock, let i = clock.next() { let a = d.sampleBufferAttachments[0]!; a.sampleBuffer = clock.buffer; (a.startOfEncoderSampleIndex, a.endOfEncoderSampleIndex) = (i, i + 1) }
    return c.makeComputeCommandEncoder(descriptor: d)!
}

// MARK: - Drawing

struct Brushes {
    let back, aura, front: any MTLRenderPipelineState
    init(_ world: World, _ tools: Kit) throws {
        guard let b = tools.brush(world.id + "_back", from: world), let a = tools.brush(world.id + "_aura", from: world), let f = tools.brush(world.id + "_front", from: world) else { throw Oops(text: "back, aura or front is missing") }
        (back, aura, front) = (b, a, f)
    }
}
func paint(_ c: any MTLCommandBuffer, _ target: any MTLTexture, _ brush: any MTLRenderPipelineState, _ f: Frame, _ textures: [any MTLTexture], clears: Bool = true, extra: SIMD4<Float>? = nil, finish: Finish? = nil, ages: [SIMD4<Float>]? = nil, slice: Int = 0) {
    let pass = MTLRenderPassDescriptor(); pass.colorAttachments[0].texture = target; pass.colorAttachments[0].slice = slice
    if let clock, let i = clock.next() { let a = pass.sampleBufferAttachments[0]!; a.sampleBuffer = clock.buffer; (a.startOfVertexSampleIndex, a.endOfVertexSampleIndex, a.startOfFragmentSampleIndex, a.endOfFragmentSampleIndex) = (MTLCounterDontSample, MTLCounterDontSample, i, i + 1) }
    (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (clears ? .clear : .load, .store); pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
    let e = c.makeRenderCommandEncoder(descriptor: pass)!; var f = f
    e.setRenderPipelineState(brush)
    e.setVertexBytes(&f, length: MemoryLayout<Frame>.stride, index: 0); e.setFragmentBytes(&f, length: MemoryLayout<Frame>.stride, index: 0)
    if var extra { e.setFragmentBytes(&extra, length: 16, index: 1) }
    if let ages { e.setFragmentBytes(ages, length: 16 * ages.count, index: 1) }
    if var finish { e.setFragmentBytes(&finish, length: MemoryLayout<Finish>.stride, index: 1) }
    for (i, t) in textures.enumerated() { e.setFragmentTexture(t, index: i) }
    e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4); e.endEncoding()
}

/// Every world is compiled once, whoever asks first.
final class Cast: @unchecked Sendable {
    typealias Role = (world: World, brushes: Brushes)
    let tools: Kit; private var known = [String: Result<Role, any Error>](), lock = NSLock()
    init(_ tools: Kit) { self.tools = tools }
    func role(_ id: String) throws -> Role {
        if let old = lock.withLock({ known[id] }) { return try old.get() }
        let new = Result { let w = try World(id); return (world: w, brushes: try Brushes(w, tools)) }
        lock.withLock { known[id] = new }; return try new.get()
    }
}
struct Patch { let x: Int, y: Int, w: Int, h: Int }
/// Everything needed to draw at one size.
final class Studio {
    let W: Int, H: Int, aspect: Float, tools: Kit
    let backs, auras, fronts, floors, mixed, downs, ups, floods: [any MTLTexture], page, outline, past, mended, fit, own, old, wide: any MTLTexture, lamps: [any MTLTexture], ow: Int, oh = 360
    /// The lamps of this picture and of the one before, so that they can move softly.
    private var lit = (at: Float(-1), now: 0)
    private var traced: Double?
    /// The world on its own, without ground and echoes, which belong to somebody else.
    var bare = false
    let finish, plain: any MTLRenderPipelineState, change, ground, echo, lay, cut: (any MTLRenderPipelineState)?
    let mend, seed, jump, end, refine, lightWide, lightLamp, bloomFirst, bloomDown, bloomUp: any MTLComputePipelineState
    /// `share` is how much of their usual width and height the layers have. The engine takes some away when the phone is hot.
    init(_ w: Int, _ h: Int, _ tools: Kit, share: Double = 1) {
        (W, H, aspect, self.tools) = (w, h, Float(w) / Float(h), tools)
        let lw = Int(Double(w / 2) * share), lh = Int(Double(h / 2) * share)
        func pair() -> [any MTLTexture] { (0..<2).map { _ in canvas(lw, lh, shared: true) } }
        (backs, auras, fronts, floors, mixed) = (pair(), pair(), pair(), pair(), pair() + [canvas(lw, lh, shared: true)])
        downs = (2...6).map { canvas(w >> $0, h >> $0) }; ups = (2...5).map { canvas(w >> $0, h >> $0) }; page = canvas(w, h, .bgra8Unorm, shared: true)
        (mended, fit, own, old, wide) = (canvas(384, 512, .r8Unorm), canvas(192, 256), canvas(192, 256), canvas(192, 256), canvas(w / 32, h / 32)); lamps = [canvas(8, 1), canvas(8, 1)]
        let o = Int((360 * Float(w) / Float(h)).rounded()); ow = o; floods = [canvas(o, 360, .rg32Float), canvas(o, 360, .rg32Float)]; outline = canvas(o, 360, shared: true)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb, width: w / 3, height: h / 3, mipmapped: false)
        (d.textureType, d.arrayLength, d.usage, d.storageMode) = (.type2DArray, 12, [.renderTarget, .shaderRead], .private); past = device.makeTexture(descriptor: d)!
        (finish, plain) = (tools.brush("finish", .bgra8Unorm)!, tools.brush("check_room", .bgra8Unorm)!)
        (change, ground, echo, lay, cut) = (tools.brush("change"), tools.brush("ground"), tools.brush("echo", over: true), tools.brush("lay", over: true), tools.brush("echo_cutout", .rgba8Unorm_srgb) ?? tools.brush("cutout", .rgba8Unorm_srgb))
        (mend, seed, jump, end, refine) = (tools.kernel("mend"), tools.kernel("outline_seed"), tools.kernel("outline_jump"), tools.kernel("outline_end"), tools.kernel("refine"))
        (lightWide, lightLamp, bloomFirst, bloomDown, bloomUp) = (tools.kernel("light_wide"), tools.kernel("light_lamp"), tools.kernel("bloom_first"), tools.kernel("bloom_down"), tools.kernel("bloom_up"))
    }
    func walker(_ song: Song) -> Walker { Walker(song, aspect: aspect, pixel: 1 / Float(H)) }

    /// The mended cut-out, the outline and the finer cut-out.
    func trace(_ c: any MTLCommandBuffer, _ f: Frame, _ shot: Shot) {
        let k = compute(c); var f = f, how = SIMD4<Float>(Float(W), Float(H), 0.75, 0); var shape = SIMD4<Float>(aspect, 0.75, 0, 0), now = 0
        func run(_ p: any MTLComputePipelineState, _ a: any MTLTexture, _ b: any MTLTexture, _ stride: Int32? = nil) {
            k.setComputePipelineState(p); k.setTexture(a, index: 0); k.setTexture(b, index: 1); k.setBytes(&shape, length: 16, index: 0)
            if var stride { k.setBytes(&stride, length: 4, index: 1) }
            k.dispatchThreads(MTLSize(width: ow, height: oh, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
        }
        k.setComputePipelineState(mend); for (i, t) in [shot.room, shot.matte, mended].enumerated() { k.setTexture(t, index: i) }
        k.setBytes(&f, length: MemoryLayout<Frame>.stride, index: 0); k.setBytes(&how, length: 16, index: 1)
        k.dispatchThreads(MTLSize(width: 384, height: 512, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        k.memoryBarrier(scope: .textures)
        k.setComputePipelineState(refine); for (i, t) in [shot.room, mended, fit, own, old].enumerated() { k.setTexture(t, index: i) }
        k.dispatchThreads(MTLSize(width: 192, height: 256, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        run(seed, mended, floods[0])
        for step in [128, 64, 32, 16, 8, 4, 2, 1] { k.memoryBarrier(scope: .textures); run(jump, floods[now], floods[1 - now], Int32(step)); now = 1 - now }
        k.memoryBarrier(scope: .textures); k.setTexture(mended, index: 2); run(end, floods[now], outline); k.endEncoding()
    }
    /// Where the light of the world comes from, and the bloom.
    func shine(_ c: any MTLCommandBuffer, _ f: Frame, _ l: [any MTLTexture], _ shot: Shot) {
        var f = f, how = SIMD4<Float>(0.55, 0.75, 0, 0); let k = compute(c)
        func run(_ p: any MTLComputePipelineState, _ textures: [any MTLTexture], _ size: any MTLTexture) {
            k.setComputePipelineState(p); for (i, t) in textures.enumerated() { k.setTexture(t, index: i) }
            k.dispatchThreads(MTLSize(width: size.width, height: size.height, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        }
        k.setBytes(&f, length: MemoryLayout<Frame>.stride, index: 0); k.setBytes(&how, length: 16, index: 1)
        run(bloomFirst, [l[0], l[1], mended, downs[0]], downs[0]); run(lightWide, [l[0], l[1], wide], wide)
        for i in 1..<downs.count { k.memoryBarrier(scope: .textures); run(bloomDown, [downs[i - 1], downs[i]], downs[i]) }
        for i in (0..<downs.count - 1).reversed() { k.memoryBarrier(scope: .textures); run(bloomUp, [downs[i], i == downs.count - 2 ? downs[i + 1] : ups[i + 1], ups[i]], ups[i]) }
        let gone = f.time.x - lit.at; how.z = lit.at < 0 || gone < 0 || gone > 0.5 ? 0 : gone; lit = (f.time.x, 1 - lit.now)
        k.memoryBarrier(scope: .textures); k.setComputePipelineState(lightLamp); k.setBytes(&how, length: 16, index: 1); for (i, t) in [wide, shot.room, lamps[lit.now], own, ups[0], lamps[1 - lit.now]].enumerated() { k.setTexture(t, index: i) }
        k.setThreadgroupMemoryLength(16 * 5 * 64, index: 0); k.dispatchThreadgroups(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 32, depth: 1)); k.endEncoding()
    }
    private func remember(_ c: any MTLCommandBuffer, _ t: Double, _ walk: Walker, _ f: Frame, _ shot: @autoclosure () -> Shot) {
        guard let slice = walk.echo(t, joints(walk.index(t), aspect)), let cut, echo != nil, !bare else { return }
        let s = shot(); paint(c, past, cut, f, [s.room, s.matte], extra: SIMD4(Float(W), Float(H), 0.75, 0), slice: slice)
    }
    /// Everything up to a moment. Only the cut-outs for the echoes are drawn.
    func skip(_ walk: Walker, to t: Double, _ world: World) {
        let c = queue.makeCommandBuffer()!; var s = walk.last < 0 ? 0 : walk.last + 1.0 / 30
        while s < t - 0.016 { let f = walk.frame(s, world); remember(c, s, walk, f, film.small(walk.index(s), dark: walk.song.dark)); s += 1.0 / 30 }
        c.commit()
    }
    struct Drawn { var layers: [any MTLTexture], frame: Frame }
    /// All layers of one moment. `cast` is one world, or two while they change.
    func layers(_ c: any MTLCommandBuffer, _ t: Double, _ walk: Walker, _ cast: [(world: World, brushes: Brushes)], _ shot: Shot, frame given: Frame? = nil) -> Drawn {
        let base = given ?? walk.frame(t, cast[0].world)
        // A dancer who stands still keeps the outline.
        if let still = walk.song.frozen, traced == still { } else { trace(c, base, shot); traced = walk.song.frozen }
        if given == nil { remember(c, t, walk, base, Shot(room: shot.room, matte: mended)) }
        let through = walk.song.change.map { Float(min(1, max(0, (t - $0 + changeLength * 0.4) / changeLength))) } ?? 0, changed = walk.song.change.map { t >= $0 } ?? false
        let live = cast.count < 2 || through <= 0 ? [0] : through >= 1 ? [1] : [0, 1]
        func dressed(_ i: Int) -> Frame {
            var d = base; d.veil.y = through; let w = cast[i].world; d.eye.w = Float(w.ground)
            if let at = walk.song.change, i == 1 { d.time.y = Float(max(0, t - at + changeLength * 0.4)) }
            (d.c0, d.c1, d.c2, d.c3, d.c4) = (SIMD4(w.colours[0], 1), SIMD4(w.colours[1], 1), SIMD4(w.colours[2], 1), SIMD4(w.colours[3], 1), SIMD4(w.colours[4], 1)); return d
        }
        for i in live {
            let f = dressed(i), b = cast[i].brushes
            paint(c, backs[i], b.back, f, [noise]); paint(c, auras[i], b.aura, f, [noise, outline]); paint(c, fronts[i], b.front, f, [noise])
            if !bare, let ground, let lay, f.eye.w > 0 { paint(c, floors[i], ground, f, [noise, shot.room, mended, backs[i], outline]); paint(c, backs[i], lay, f, [floors[i]], clears: false) }
        }
        var out = Drawn(layers: [backs[live[0]], auras[live[0]], fronts[live[0]]], frame: dressed(live.count == 1 ? live[0] : changed ? 1 : 0))
        if live.count == 2 {
            for (n, pair) in [backs, auras, fronts].enumerated() {
                if let change { paint(c, mixed[n], change, out.frame, [pair[0], pair[1], noise, outline], extra: SIMD4(through, Float(n), 0, 0)); out.layers[n] = mixed[n] } else { out.layers[n] = pair[changed ? 1 : 0] }
            }
            let a = dressed(0), b = dressed(1), u = min(1, max(0, (through - 0.38) / 0.37)), k = u * u * (3 - 2 * u)
            (out.frame.c0, out.frame.c1, out.frame.c2, out.frame.c3, out.frame.c4) = (blend(a.c0, b.c0, k), blend(a.c1, b.c1, k), blend(a.c2, b.c2, k), blend(a.c3, b.c3, k), blend(a.c4, b.c4, k))
        }
        if !bare, let echo, cast.contains(where: { $0.world.echoes > 0 }) { paint(c, out.layers[0], echo, out.frame, [noise, outline, past], clears: false, ages: walk.ages(live.count == 2 ? cast[0].world.echoes + (cast[1].world.echoes - cast[0].world.echoes) * through * through * (3 - 2 * through) : cast[live[0]].world.echoes)) }
        return out
    }
    /// The camera's picture in `page`, without any of this.
    func camera(_ c: any MTLCommandBuffer, _ f: Frame, _ room: any MTLTexture) { paint(c, page, plain, f, [room]) }
    /// The finished picture in `page`.
    func finish(_ c: any MTLCommandBuffer, _ d: Drawn, _ shot: Shot, grain: Bool = true) {
        let f = d.frame, l = d.layers
        shine(c, f, l, shot)
        var how = Finish(); how.size = SIMD4(Float(W), Float(H), 0.75, 0); if !grain { how.grade.w = 0 }
        paint(c, page, finish, f, [shot.room, mended, l[0], l[1], ups[0], outline, noise, l[2], nothing, fit, own, old, wide, lamps[lit.now]], finish: how)
    }
    func pixels() -> [UInt8] { var p = [UInt8](repeating: 0, count: W * H * 4); page.getBytes(&p, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0); return p }
    /// Only a part of it: x, y, width, height.
    func pixels(_ r: Patch) -> [UInt8] { var p = [UInt8](repeating: 0, count: r.w * r.h * 4); page.getBytes(&p, bytesPerRow: r.w * 4, from: MTLRegionMake2D(r.x, r.y, r.w, r.h), mipmapLevel: 0); return p }
    func image() -> CGImage {
        CGImage(width: W, height: H, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                provider: CGDataProvider(data: Data(pixels()) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}
let nothing: any MTLTexture = { let t = canvas(2, 2, shared: true); t.replace(region: MTLRegionMake2D(0, 0, 2, 2), mipmapLevel: 0, withBytes: [UInt8](repeating: 0, count: 32), bytesPerRow: 16); return t }()
extension MTLCommandBuffer { func go() { commit(); waitUntilCompleted() } }

// MARK: - In step with the bench

/// The parts of bench/space.swift that this file repeats. When they change, somebody has to look whether this file must follow.
func fingerprint() -> String {
    guard let s = try? text(root.appending(path: "bench/space.swift")) else { return "?" }
    func cut(_ a: String, _ b: String) -> Substring { guard let i = s.range(of: a), let j = s.range(of: b, range: i.upperBound..<s.endIndex) else { return "" }; return s[i.lowerBound..<j.lowerBound] }
    var h: UInt64 = 14695981039346656037
    for part in [cut("struct SpaceFrame", "func fail"), cut("func darken", "func picture("), cut("func hear(", "// MARK: - Drawing"), cut("struct World ", "func colours("), cut("func outlines(", "var pixels")] { for b in part.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 } }
    return String(h, radix: 36)
}
let step = here.appending(path: "in-step.txt")
