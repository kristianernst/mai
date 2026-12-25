// The measurements. Each takes numbers from the GPU and says what a person would see.
import Foundation
import Metal
import simd

/// The finished pictures of a stretch of a song, as a grid of mean linear light: 90 by 160 cells for 9:16.
final class Series {
    let cols: Int, rows: Int, frames: Int, fps: Double, start: Double, cells: UnsafeMutableBufferPointer<SIMD4<Float16>>, buffer: any MTLBuffer
    init(_ cols: Int, _ rows: Int, _ frames: Int, fps: Double, start: Double) {
        (self.cols, self.rows, self.frames, self.fps, self.start) = (cols, rows, frames, fps, start)
        buffer = device.makeBuffer(length: cols * rows * frames * 8, options: .storageModeShared)!
        cells = UnsafeMutableBufferPointer(start: buffer.contents().bindMemory(to: SIMD4<Float16>.self, capacity: cols * rows * frames), count: cols * rows * frames)
    }
    var size: Int { cols * rows }
    func time(_ f: Int) -> Double { start + Double(f) / fps }
    func rgb(_ f: Int, _ c: Int) -> SIMD3<Float> { let v = cells[f * size + c]; return SIMD3(Float(v.x), Float(v.y), Float(v.z)) }
    func light(_ f: Int, _ c: Int) -> Float { simd_dot(rgb(f, c), luma) }
    func mean(_ f: Int) -> Float { var s: Float = 0; for c in 0..<size { s += light(f, c) }; return s / Float(size) }
}
let luma = SIMD3<Float>(0.2126, 0.7152, 0.0722)
/// How often broken numbers were seen, and where first.
struct Bad { var broken = 0, below = 0, place = "", belowPlace = "" }

/// Films a stretch into a series. 60 pictures a second, because a flash of one picture counts too.
func record(_ studio: Studio, _ walk: Walker, _ cast: [(world: World, brushes: Brushes)], from: Double, to: Double, fps: Double = 60, cell: Int = 6, bad: inout Bad, faces: ((Double, SIMD2<Float>) -> Void)? = nil) -> Series {
    let n = Int(((to - from) * fps).rounded()), s = Series(studio.W / cell, studio.H / cell, n, fps: fps, start: from)
    film.load(walk.index(from)..<walk.index(to) + 1, dark: walk.song.dark); studio.skip(walk, to: from, cast[0].world)
    let grid = studio.tools.kernel("check_page"), wrong = studio.tools.kernel("check_bad"), face = studio.tools.kernel("check_face")
    let marks = device.makeBuffer(length: n * 3 * 16, options: .storageModeShared)!, onFace = device.makeBuffer(length: n * 16, options: .storageModeShared)!
    let m = marks.contents().bindMemory(to: SIMD4<UInt32>.self, capacity: n * 3); for i in 0..<n * 3 { m[i] = SIMD4(0, 0, .max, .max) }
    let gate = DispatchSemaphore(value: 6); var last: (any MTLCommandBuffer)?
    for i in 0..<n {
        gate.wait()
        let t = s.time(i), c = queue.makeCommandBuffer()!, shot = film.small(walk.index(t), dark: walk.song.dark), d = studio.layers(c, t, walk, cast, shot); studio.finish(c, d, shot)
        let k = c.makeComputeCommandEncoder()!; var shape = SIMD4<UInt32>(UInt32(s.cols), UInt32(s.rows), UInt32(cell), 0), f = d.frame
        k.setComputePipelineState(grid); k.setTexture(studio.page, index: 0); k.setBuffer(s.buffer, offset: i * s.size * 8, index: 0); k.setBytes(&shape, length: 16, index: 1)
        k.dispatchThreads(MTLSize(width: s.cols, height: s.rows, depth: 1), threadsPerThreadgroup: MTLSize(width: 10, height: 10, depth: 1))
        k.setComputePipelineState(wrong)
        for (j, layer) in d.layers.enumerated() { k.setTexture(layer, index: 0); k.setBuffer(marks, offset: (i * 3 + j) * 16, index: 0); k.dispatchThreads(MTLSize(width: layer.width, height: layer.height, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)) }
        k.setComputePipelineState(face); k.setTexture(d.layers[2], index: 0); k.setBuffer(onFace, offset: i * 16, index: 0); k.setBytes(&f, length: MemoryLayout<Frame>.stride, index: 1)
        k.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
        k.endEncoding(); c.addCompletedHandler { _ in gate.signal() }; c.commit(); last = c
    }
    last?.waitUntilCompleted()
    if let e = last?.error { bad.broken += 1; bad.place = "the GPU gave up: \(e.localizedDescription)" }
    for i in 0..<n { for (j, name) in ["back", "aura", "front"].enumerated() {
        let v = m[i * 3 + j]
        func spot(_ p: UInt32) -> String { let x = (Float(p & 0xffff) + 0.5) / Float(studio.W / 2), y = (Float(p >> 16) + 0.5) / Float(studio.H / 2); return "\(name) at \(clock(s.time(i))), p (\(two((x - 0.5) * studio.aspect)), \(two(0.5 - y)))" }
        if v.x > 0 { if bad.broken == 0 { bad.place = spot(v.z) }; bad.broken += Int(v.x) }
        if v.y > 0 { if bad.below == 0 { bad.belowPlace = spot(v.w) }; bad.below += Int(v.y) }
    } }
    if let faces { let p = onFace.contents().bindMemory(to: SIMD4<Float>.self, capacity: n); for i in 0..<n { faces(s.time(i), SIMD2(p[i].x, p[i].y)) } }
    return s
}
func clock(_ t: Double) -> String { String(format: "%.2f s", t) }
func two(_ v: Float) -> String { String(format: "%.2f", v) }
func percent(_ v: Float) -> String { v > 0 && v < 0.01 ? "under 1%" : "\(Int((v * 100).rounded()))%" }
/// A place in the view, in words and in the coordinates of a shader.
func place(_ x: Float, _ y: Float, _ aspect: Float) -> String {
    let h = x < 0.33 ? "left" : x > 0.67 ? "right" : "", v = y < 0.33 ? "top" : y > 0.67 ? "bottom" : ""
    let word = h.isEmpty && v.isEmpty ? "middle" : [v, h].filter { !$0.isEmpty }.joined(separator: " ")
    return "\(word), p (\(two((x - 0.5) * aspect)), \(two(0.5 - y)))"
}

// MARK: - Flashes

/// WCAG 2.3.1 and ITU-R BT.1702-3 agree on what counts: light that goes up and down again by a tenth of the brightest (20 of 200 cd/m²) with the darker side below 0.8 (160),
/// or a change to or from saturated red. More than three within a second are too many when they happen together over a quarter of the picture (ITU) or a quarter of any 10° of what one sees (WCAG).
/// A phone held at 30 cm: 10° are a square a third as high as the picture.
struct Flash {
    /// The most flashes in one second in the worst 10°, whether they're more than three, and the end of that second.
    var rate = 0, tooMany = false, time = 0.0, place = ""
    /// How much of the whole picture flashes at once, at most.
    var share: Float = 0
    /// How much of the picture sparkles more than three times a second, each place in its own time. That isn't a flash, but it's restless.
    var glitter: Float = 0
}
/// No standard counts changes between opposite colours that are equally bright, except red. But red against blue has hurt people, so we count them all.
enum Kind { case light, red, colour }
func flashes(_ s: Series, _ kind: Kind) -> Flash {
    let size = s.size, second = Int(s.fps); var turns = [Int8](repeating: 0, count: s.frames * size), restless = [UInt8](repeating: 0, count: size)
    turns.withUnsafeMutableBufferPointer { t in restless.withUnsafeMutableBufferPointer { q in
        let t = Loose(t), q = Loose(q)
        DispatchQueue.concurrentPerform(iterations: s.rows) { row in
            var y = [Float](repeating: 0, count: s.frames), z = y, red = [Bool](repeating: false, count: s.frames), lit = red
            for c in row * s.cols..<(row + 1) * s.cols {
                var found = [(frame: Int, up: Bool)]()
                if kind == .light {
                    for f in 0..<s.frames { y[f] = s.light(f, c) }
                    found = changes(y, step: 0.1) { a, b in min(y[a], y[b]) < 0.8 }
                } else {
                    var reddest: Float = 0
                    for f in 0..<s.frames {
                        let v = s.rgb(f, c), sum = v.x + v.y + v.z, share = v.x / max(1e-4, sum); red[f] = share >= 0.8; lit[f] = sum > 0.15; if sum > 0.05 { reddest = max(reddest, share) }
                        // CIE 1976, from white.
                        let X = simd_dot(v, SIMD3(0.4124564, 0.3575761, 0.1804375)), Y = simd_dot(v, SIMD3(0.2126729, 0.7151522, 0.0721750)), Z = simd_dot(v, SIMD3(0.0193339, 0.1191920, 0.9503041)), k = max(1e-6, X + 15 * Y + 3 * Z)
                        (y[f], z[f]) = sum < 0.05 ? (0, 0) : (4 * X / k - 0.1978, 9 * Y / k - 0.4683)
                    }
                    if kind == .colour {
                        // From one colour to its opposite, both easy to see.
                        let wide = y.max()! - y.min()!, high = z.max()! - z.min()!
                        if wide * wide + high * high >= 0.04 {
                            // Along the chart, up it, and both ways across.
                            for (a, b) in [(Float(1), Float(0)), (0, 1), (0.7071, 0.7071), (0.7071, -0.7071)] { let v = (0..<s.frames).map { y[$0] * a + z[$0] * b }, more = changes(v, step: 0.2) { i, k in lit[i] && lit[k] }; if more.count > found.count { found = more } }
                        }
                    } else if reddest >= 0.8 {
                        // The newer definition by colour, and the older one by strength, so that neither can miss it.
                        for f in 0..<s.frames { y[f] = y[f] * 0.977 + z[f] * 0.211; let v = s.rgb(f, c); z[f] = max(0, v.x - v.y - v.z) * 320 }
                        found = changes(y, step: 0.2) { a, b in red[a] || red[b] }; let other = changes(z, step: 20) { a, b in red[a] || red[b] }; if other.count > found.count { found = other }
                    }
                }
                for x in found { t.p[x.frame * size + c] = x.up ? 1 : -1 }
                if found.count > 6 { for k in 6..<found.count where found[k].frame - found[k - 6].frame < second { q.p[c] = 1; break } }
            }
        }
    } }
    // Every square of 10°, and the whole picture. Up minus down, so that sparks in their own time cancel out, over 50 ms for quick flashes and 130 ms for slower ones.
    let side = s.rows / 3, wide = min(side, s.cols), w = s.cols + 1, jump = 6
    var spots = [(x: Int, y: Int, w: Int, h: Int)](); for y in stride(from: 0, through: s.rows - side, by: jump) { for x in stride(from: 0, through: s.cols - wide, by: jump) { spots.append((x, y, wide, side)) } }
    spots.append((0, 0, s.cols, s.rows))
    var out = Flash(); out.glitter = restless.reduce(Float(0)) { $0 + Float($1) } / Float(size)
    for length in [max(2, second / 20), second * 2 / 15] {
        var net = [Int32](repeating: 0, count: size), sums = [Int32](repeating: 0, count: w * (s.rows + 1)), last = [Int](repeating: 0, count: spots.count), events = [[Int]](repeating: [], count: spots.count)
        for f in 0..<s.frames {
            for c in 0..<size { net[c] += Int32(turns[f * size + c]); if f >= length { net[c] -= Int32(turns[(f - length) * size + c]) } }
            for y in 0..<s.rows { var line: Int32 = 0; for x in 0..<s.cols { line += net[y * s.cols + x]; sums[(y + 1) * w + x + 1] = sums[y * w + x + 1] + line } }
            for (n, p) in spots.enumerated() {
                let v = Float(sums[(p.y + p.h) * w + p.x + p.w] - sums[p.y * w + p.x + p.w] - sums[(p.y + p.h) * w + p.x] + sums[p.y * w + p.x]) / Float(p.w * p.h), way = v >= 0.25 ? 1 : v <= -0.25 ? -1 : 0
                if n == spots.count - 1 { out.share = max(out.share, abs(v)) }
                guard way != 0, way != last[n] else { continue }
                last[n] = way; events[n].append(f); let e = events[n]
                // Six changes are three flashes. The seventh within a second is too many.
                let many = e.count > 6 && e[e.count - 1] - e[e.count - 7] < second, rate = e.reversed().prefix { f - $0 < second }.count
                let flashes = many ? max(4, rate / 2) : min(3, rate / 2)
                if flashes > out.rate || many && !out.tooMany { (out.rate, out.tooMany, out.time, out.place) = (max(flashes, out.rate), out.tooMany || many, s.time(f), place(Float(p.x + p.w / 2) / Float(s.cols), Float(p.y + p.h / 2) / Float(s.rows), Float(s.cols) / Float(s.rows))) }
            }
        }
    }
    return out
}
/// The moments at which something has gone up or down by a step since the last turn.
func changes(_ v: [Float], step: Float, counts: (Int, Int) -> Bool) -> [(frame: Int, up: Bool)] {
    var low = 0, high = 0, extreme = 0, rising = 0, out = [(frame: Int, up: Bool)]()
    for f in 1..<v.count {
        if rising == 0 {
            if v[f] < v[low] { low = f }; if v[f] > v[high] { high = f }
            if v[f] - v[low] >= step { rising = 1; if counts(low, f) { out.append((f, true)) }; extreme = f } else if v[high] - v[f] >= step { rising = -1; if counts(high, f) { out.append((f, false)) }; extreme = f }
        } else if rising > 0 {
            if v[f] > v[extreme] { extreme = f } else if v[extreme] - v[f] >= step { if counts(extreme, f) { out.append((f, false)) }; (extreme, rising) = (f, -1) }
        } else {
            if v[f] < v[extreme] { extreme = f } else if v[f] - v[extreme] >= step { if counts(extreme, f) { out.append((f, true)) }; (extreme, rising) = (f, 1) }
        }
    }
    return out
}
/// The biggest rise of the whole picture's light: how much, when, how long it takes to come, and to go again.
func swell(_ s: Series) -> (size: Float, time: Double, up: Double, down: Double) {
    let m = (0..<s.frames).map { s.mean($0) }, reach = Int(0.5 * s.fps); var best: (Float, Int, Int) = (0, 0, 0)
    for f in 0..<m.count { let from = max(0, f - reach / 3); if let low = (from...f).min(by: { m[$0] < m[$1] }), m[f] - m[low] > best.0 { best = (m[f] - m[low], low, f) } }
    var top = best.2; while top + 1 < m.count, m[top + 1] > m[top] { top += 1 }
    var begin = top; while begin > best.1, m[begin] > m[best.1] + 0.1 * best.0 { begin -= 1 }
    var end = top; let after = m[top..<min(m.count, top + 2 * reach)].min() ?? 0, goal = max(after + 0.1 * (m[top] - after), m[top] - 0.9 * best.0); while end + 1 < m.count, m[end] > goal { end += 1 }
    return (best.0, s.time(top), Double(top - begin) / s.fps, Double(end - top) / s.fps)
}

// MARK: - Jumps and loops

/// Places where a picture doesn't follow from the one before, apart from getting brighter or darker. The dancer stands still for this one.
func jumps(_ s: Series, except: [Double]) -> [(time: Double, much: Float, place: String)] {
    let b = 10, bw = s.cols / b, bh = s.rows / b, n = s.frames - 1
    var r = [Float](repeating: 0, count: n * bw * bh)
    r.withUnsafeMutableBufferPointer { raw in
        let raw = Loose(raw)
        DispatchQueue.concurrentPerform(iterations: n) { f in
            for by in 0..<bh { for bx in 0..<bw {
                var ab: Float = 0, aa: Float = 0, sum: Float = 0
                for y in by * b..<by * b + b { for x in bx * b..<bx * b + b { let c = y * s.cols + x, p = s.rgb(f, c), q = s.rgb(f + 1, c); ab += simd_dot(p, q); aa += simd_dot(p, p); sum += p.x + p.y + p.z + q.x + q.y + q.z } }
                let gain = min(3, max(0.33, ab / max(1e-6, aa))); var off: Float = 0
                for y in by * b..<by * b + b { for x in bx * b..<bx * b + b { let c = y * s.cols + x; off += simd_reduce_add(abs(s.rgb(f + 1, c) - gain * s.rgb(f, c))) } }
                raw.p[f * bw * bh + by * bw + bx] = off / (sum / 2 + 3 * Float(b * b) * 0.012)
            } }
        }
    }
    var found = [(time: Double, much: Float, place: String)]()
    for f in 4..<n - 4 {
        let t = s.time(f + 1); if except.contains(where: { abs($0 - t) < 0.026 }) { continue }
        var worst: Float = 0, at = 0
        for k in 0..<bw * bh {
            let v = r[f * bw * bh + k]; guard v > worst, v > 0.10 else { continue }
            // Something quick that flies by is in the places around it just before or after. A jump comes from nowhere.
            var around: Float = 0.008
            for g in [f - 4, f - 3, f - 2, f + 2, f + 3, f + 4] { for y in max(0, k / bw - 2)...min(bh - 1, k / bw + 2) { for x in max(0, k % bw - 2)...min(bw - 1, k % bw + 2) { around = max(around, r[g * bw * bh + y * bw + x]) } } }
            if v > 3 * around { (worst, at) = (v, k) }
        }
        if worst > 0 { found.append((t, worst, place((Float(at % bw) + 0.5) / Float(bw), (Float(at / bw) + 0.5) / Float(bh), Float(s.cols) / Float(s.rows)))) }
    }
    return found.sorted { $0.much > $1.much }
}
/// The shortest time after which a part of the picture is back where it was, with beat and music at rest.
func loop(_ s: Series) -> (seconds: Double, share: Float)? {
    let gw = 3, gh = 5, cw = s.cols / gw, ch = s.rows / gh, longest = min(s.frames * 2 / 3, Int(45 * s.fps)); var found = [Int]()
    let light = (0..<s.frames).map { f in (0..<s.size).map { min(1, s.light(f, $0)).squareRoot() } }
    let results = UnsafeMutableBufferPointer<Int>.allocate(capacity: gw * gh); results.initialize(repeating: 0); defer { results.deallocate() }; let shared = Loose(results)
    DispatchQueue.concurrentPerform(iterations: gw * gh) { g in
        let x0 = g % gw * cw, y0 = g / gw * ch; var far: Float = 0
        for lag in 1..<longest {
            var d: Float = 0, level: Float = 0, count: Float = 0
            for f in stride(from: 0, to: s.frames - lag, by: 5) { for y in stride(from: y0, to: y0 + ch, by: 2) { for x in x0..<x0 + cw { let c = y * s.cols + x; d += abs(light[f][c] - light[f + lag][c]); level += light[f][c]; count += 1 } } }
            d /= count; level /= count
            if far > 0.012, far > 0.08 * level, d < 0.3 * far { shared.p[g] = lag; return }
            far = max(far, d)
        }
    }
    for lag in results where lag > 0 { found.append(lag) }
    guard found.count >= 2, let shortest = found.min() else { return nil }
    return (Double(shortest) / s.fps, Float(found.count) / Float(gw * gh))
}

// MARK: - Fine flaws

/// Thin lines and stars that flicker while the eye moves: the picture against the same picture drawn four times as finely, so real movement cancels out.
func shimmer(_ world: World, _ brushes: Brushes, _ tools: Kit, _ frame: Frame, front: Bool) -> (share: Float, much: Float, place: String) {
    let w = 540, h = 960, n = 24, cell = 6, cols = w / cell, rows = h / cell, plain = canvas(w, h), fine = canvas(w * 3, h * 3), k = tools.kernel("check_layer"), brush = front ? brushes.front : brushes.back
    let a = Series(cols, rows, n, fps: 60, start: 0), b = Series(cols, rows, n, fps: 60, start: 0)
    for i in 0..<n {
        var f = frame; f.view = SIMD4(Float(w) / Float(h), 1 / Float(h * 2), 0.2, 1); f.eye.x += 0.0015 * Float(i); f.eye.y += 0.0004 * Float(i)
        let c = queue.makeCommandBuffer()!; paint(c, plain, brush, f, [noise]); paint(c, fine, brush, f, [noise])
        let e = c.makeComputeCommandEncoder()!; e.setComputePipelineState(k)
        for (t, s, size) in [(plain, a, cell), (fine, b, cell * 3)] {
            var shape = SIMD4<UInt32>(UInt32(cols), UInt32(rows), UInt32(size), 0); e.setTexture(t, index: 0); e.setBuffer(s.buffer, offset: i * s.size * 8, index: 0); e.setBytes(&shape, length: 16, index: 1)
            e.dispatchThreads(MTLSize(width: cols, height: rows, depth: 1), threadsPerThreadgroup: MTLSize(width: 10, height: 10, depth: 1))
        }
        e.endEncoding(); c.commit(); if i == n - 1 { c.waitUntilCompleted() }
    }
    var flickers = 0, lit = 0, worst: Float = 0, at = 0
    for c in 0..<a.size {
        var e: Float = 0, ee: Float = 0, m: Float = 0
        for f in 0..<n { let v = a.light(f, c), t = b.light(f, c), d = v - t; e += d; ee += d * d; m += t }
        let k = Float(n), off = max(0, ee / k - e * e / k / k).squareRoot(), mean = m / k; guard mean > 0.004 || off > 0.004 else { continue }
        lit += 1; let r = off / (mean + 0.008)
        if r > 0.12 { flickers += 1 }; if r > worst { (worst, at) = (r, c) }
    }
    return (Float(flickers) / Float(max(1, max(lit, a.size / 20))), worst, place((Float(at % cols) + 0.5) / Float(cols), (Float(at / cols) + 0.5) / Float(rows), Float(w) / Float(h)))
}
/// One layer as a screen shows it, before rounding.
func codes(_ layer: any MTLTexture, _ tools: Kit) -> [Float] {
    let n = layer.width * layer.height, b = device.makeBuffer(length: n * 4, options: .storageModeShared)!, c = queue.makeCommandBuffer()!, e = c.makeComputeCommandEncoder()!
    e.setComputePipelineState(tools.kernel("check_codes")); e.setTexture(layer, index: 0); e.setBuffer(b, offset: 0, index: 0)
    e.dispatchThreads(MTLSize(width: layer.width, height: layer.height, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)); e.endEncoding(); c.go()
    return Array(UnsafeBufferPointer(start: b.contents().bindMemory(to: Float.self, capacity: n), count: n))
}
/// Bands: at least four steps in the same direction, one after the other, with nothing between them, where it's dark enough to see them.
func bands(_ v: [Float], _ w: Int, _ h: Int) -> (share: Float, place: String) {
    var marked = [Bool](repeating: false, count: w * h)
    func walk(_ start: Int, _ stride: Int, _ length: Int) {
        var steps = [Int](), flat = 0, sign: Float = 0, i = 0
        func close() { if steps.count >= 4 { for k in steps.first!...steps.last! { marked[start + k * stride] = true } }; steps = [] }
        while i + 2 < length {
            let a = v[start + i * stride], d = v[start + (i + 1) * stride] - a
            if abs(d) < 0.10 { flat += 1; i += 1; if flat > 60 { close() }; continue }
            // A step takes one or two pixels.
            let d2 = v[start + (i + 2) * stride] - a, big = abs(d) > abs(d2) ? d : d2
            if abs(big) >= 0.8, abs(big) < 10, a < 100, flat >= 4 { if steps.isEmpty || big.sign == sign.sign { steps.append(i) } else { close(); steps = [i] }; sign = big; i += 2 } else { close(); i += 1 }
            flat = 0
        }
        close()
    }
    for y in 0..<h { walk(y * w, 1, w) }; for x in 0..<w { walk(x, w, h) }
    var sx = 0, sy = 0, n = 0; for k in 0..<w * h where marked[k] { sx += k % w; sy += k / w; n += 1 }
    return (Float(n) / Float(w * h), n == 0 ? "" : place(Float(sx / n) / Float(w), Float(sy / n) / Float(h), Float(w) / Float(h)))
}
/// Black dots, one or two pixels large with light all around: what a broken number leaves behind.
func dots(_ v: [Float], _ w: Int, _ h: Int) -> (count: Int, place: String) {
    var n = 0, where_ = ""
    for y in 2..<h - 2 { for x in 2..<w - 2 {
        let c = v[y * w + x]; guard c < 2 else { continue }
        var least: Float = 999; for (dx, dy) in [(-2, 0), (2, 0), (0, -2), (0, 2), (-2, -2), (2, 2), (-2, 2), (2, -2)] { least = min(least, v[(y + dy) * w + x + dx]) }
        if least > 50 { if n == 0 { where_ = place(Float(x) / Float(w), Float(y) / Float(h), Float(w) / Float(h)) }; n += 1 }
    } }
    return (n, where_)
}
/// Dead straight edges along a row or column of pixels, longer than a quarter of the view. Nothing in space has one.
func straight(_ v: [Float], _ w: Int, _ h: Int) -> [(text: String, long: Float)] {
    var out = [(text: String, long: Float)](); let aspect = Float(w) / Float(h)
    for (upright, n, m) in [(true, w, h), (false, h, w)] {
        for i in 5..<n - 5 {
            var plus = 0, minus = 0
            for j in 0..<m {
                func at(_ k: Int) -> Float { upright ? v[j * w + k] : v[k * w + j] }
                let d = at(i + 1) - at(i), near = max(abs(at(i) - at(i - 1)), abs(at(i + 2) - at(i + 1)), abs(at(i - 1) - at(i - 3)) / 2, abs(at(i + 4) - at(i + 2)) / 2)
                if abs(d) > 2.5, abs(d) > 4 * near { if d > 0 { plus += 1 } else { minus += 1 } }
            }
            let long = Float(max(plus, minus)) / Float(m)
            if long > 0.25 { out.append((upright ? "upright, x \(two((Float(i + 1) / Float(w) - 0.5) * aspect))" : "level, y \(two(0.5 - Float(i + 1) / Float(h)))", long)) }
        }
    }
    return out.sorted { $0.long > $1.long }
}

// MARK: - Faces

struct Face { var bright: Float = 1, colour: Float = 0, detail: Float = 1, halo: Float = 0 }
func lab(_ c: SIMD3<Float>) -> SIMD3<Float> {
    let X = simd_dot(c, SIMD3(0.4124564, 0.3575761, 0.1804375)) / 0.95047, Y = simd_dot(c, SIMD3(0.2126729, 0.7151522, 0.0721750)), Z = simd_dot(c, SIMD3(0.0193339, 0.1191920, 0.9503041)) / 1.08883
    func f(_ t: Float) -> Float { t > 0.008856 ? pow(t, 1 / 3) : 7.787 * t + 16 / 116 }
    return SIMD3(116 * f(Y) - 16, 500 * (f(X) - f(Y)), 200 * (f(Y) - f(Z)))
}
/// Compares a face in space with the same face in its room. The skin is where two pictures with different skin differ.
func around(_ s: Studio, _ f: Frame) -> Patch {
    let cx = (f.head.x / s.aspect + 0.5) * Float(s.W), cy = (0.5 - f.head.y) * Float(s.H), r = f.head.z * Float(s.H)
    let x = min(s.W - 8, max(0, Int(cx - r * 2.4))), y = min(s.H - 8, max(0, Int(cy - r * 2.6)))
    return Patch(x: x, y: y, w: max(4, min(s.W, Int(cx + r * 2.4)) - x), h: max(4, min(s.H, Int(cy + r * 1.6)) - y))
}
func compare(_ now: [UInt8], _ room: [UInt8], skin: [Bool], _ patch: Patch, _ s: Studio, _ f: Frame) -> Face {
    func at(_ p: [UInt8], _ k: Int) -> SIMD3<Float> { SIMD3(linear(Float(p[k * 4 + 2]) / 255), linear(Float(p[k * 4 + 1]) / 255), linear(Float(p[k * 4]) / 255)) }
    var a = SIMD3<Float>.zero, b = a, n: Float = 0, a2: Float = 0, b2: Float = 0, ring: Float = 0, r: Float = 0
    let cx = (f.head.x / s.aspect + 0.5) * Float(s.W), cy = (0.5 - f.head.y) * Float(s.H), radius = f.head.z * Float(s.H)
    for y in patch.y..<patch.y + patch.h { for x in patch.x..<patch.x + patch.w {
        let k = (y - patch.y) * patch.w + x - patch.x
        if skin[k] { let p = at(now, k), q = at(room, k), l = simd_dot(p, luma), m = simd_dot(q, luma); a += p; b += q; a2 += l * l; b2 += m * m; n += 1 }
        else { let d = hypot(Float(x) - cx, Float(y) - cy) / radius; if d > 1.5, d < 2.4, Float(y) < cy + radius * 0.4 { ring += simd_dot(at(now, k), luma); r += 1 } }
    } }
    guard n > 20 else { return Face() }
    a /= n; b /= n; let la = simd_dot(a, luma), lb = simd_dot(b, luma)
    // Colour on its own, at the same brightness.
    let x = lab(a * (lb / max(1e-5, la))), y = lab(b), spread = { (m2: Float, m: Float) in max(0, m2 / n - m * m).squareRoot() / max(1e-5, m) }
    return Face(bright: la / lb, colour: hypot(x.y - y.y, x.z - y.z), detail: spread(a2, la) / max(1e-5, spread(b2, lb)), halo: ring / max(1, r) / max(0.004, la))
}
