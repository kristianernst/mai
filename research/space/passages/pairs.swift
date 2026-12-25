// Every world into every other one, small. pairs.sh puts this into the bench, right before it films anything.
// Each world is drawn once per moment, then all pairs are put together from the same pictures.
if let folder = option("pairs") {
    let files = try! FileManager.default.contentsOfDirectory(atPath: folder).filter { $0.hasSuffix(".metal") && text(URL(fileURLWithPath: folder + "/" + $0)).contains("\nSPACE_WORLD(") }.sorted()
    let at = Double(option("at") ?? "6")!, dt = 1 / 15.0, start = at - length * 0.4 - 2 * dt, steps = Int((length + 4 * dt) / dt) + 1
    var found = [Int: World](); let lock = NSLock(), broken = NSMutableArray()
    DispatchQueue.concurrentPerform(iterations: files.count) { i in
        let source = text(URL(fileURLWithPath: folder + "/" + files[i]))
        // A world that doesn't compile right now is somebody's work in progress. Leave it out and say so.
        guard (try? compile(source.replacingOccurrences(of: "#include \"Space.h\"", with: ""))) != nil else { lock.withLock { broken.add(files[i]) }; return }
        let w = world(folder + "/" + files[i]); lock.withLock { found[i] = w }
    }
    if broken.count > 0 { print("left out, doesn't compile: \(broken.componentsJoined(by: ", "))") }
    let worlds = found.keys.sorted().map { found[$0]! }, count = worlds.count
    func small(_ w: World, _ layer: String) -> any MTLRenderPipelineState {
        let d = MTLRenderPipelineDescriptor(); d.vertexFunction = shader("quad"); d.fragmentFunction = w.library.makeFunction(name: w.name + "_" + layer)
        d.colorAttachments[0].pixelFormat = .rgba16Float; return try! device.makeRenderPipelineState(descriptor: d)
    }
    let sets = worlds.map { Set(back: small($0, "back"), aura: small($0, "aura"), front: small($0, "front")) }
    let layers = worlds.map { _ in (0..<3).map { _ in canvas(half.0, half.1) } }, floor = canvas(half.0, half.1)
    guard let change = extra("change") else { fail("Change.metal doesn't compile") }
    // The pairs, and every world on its own to compare with.
    var pairs = [(Int, Int)](); for a in 0..<count { pairs.append((a, a)) }; for a in 0..<count { for b in 0..<count where a != b { pairs.append((a, b)) } }
    let names = pairs.map { $0.0 == $0.1 ? worlds[$0.0].name : worlds[$0.0].name + " " + worlds[$0.1].name }
    if let wanted = option("pick")?.split(separator: ",").map(String.init) { pairs = wanted.compactMap { names.firstIndex(of: $0.replacingOccurrences(of: "-", with: " ")) }.map { pairs[$0] } }
    let pages = pairs.map { _ in canvas(W, H, .bgra8Unorm, shared: true) }
    let gx = 18, gy = 32, linear = (0..<256).map { v -> Float in let x = Float(v) / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    var grid = [Float](repeating: 0, count: steps * pairs.count * (gx * gy * 3 + 2)); let row = gx * gy * 3 + 2
    let sheetTimes = [0.12, 0.24, 0.32, 0.385, 0.44, 0.50, 0.58, 0.70, 0.85], cell = (W, H)
    let sheet = option("pick") == nil ? nil : CGContext(data: nil, width: cell.0 * sheetTimes.count, height: cell.1 * pairs.count, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    // A few moments before the first one, so that everything smooth has settled.
    for i in 0..<8 { let t = start - Double(8 - i) * dt; _ = frame(t, room: 0.75, body: joints(Int(((from + t) * 30).rounded()), 0.75)) }
    for step in 0..<(sheet == nil ? steps : sheetTimes.count) {
        let t = sheet == nil ? start + Double(step) * dt : at + (sheetTimes[step] - 0.4) * length, through = Float(min(1, max(0, (t - at + length * 0.4) / length)))
        let now = shot(t); var f = frame(t, room: now.wide, body: now.body); f.veil.x = 1; f.veil.y = through
        func dressed(_ w: World) -> SpaceFrame {
            var d = f; d.eye.w = Float(w.ground)
            (d.c0, d.c1, d.c2, d.c3, d.c4) = (SIMD4(w.colours[0], 1), SIMD4(w.colours[1], 1), SIMD4(w.colours[2], 1), SIMD4(w.colours[3], 1), SIMD4(w.colours[4], 1)); return d
        }
        let c = queue.makeCommandBuffer()!; outlines(c, f, now.room, now.matte, now.wide)
        for (i, w) in worlds.enumerated() {
            let d = dressed(w)
            paint(c, layers[i][0], sets[i].back, d, [noise]); paint(c, layers[i][1], sets[i].aura, d, [noise, outline]); paint(c, layers[i][2], sets[i].front, d, [noise])
            if let ground, w.ground > 0 { paint(c, floor, ground, d, [noise, now.room, mended, layers[i][0], outline]); paint(c, layers[i][0], lay, d, [floor], clears: false) }
        }
        c.commit()
        var last: (any MTLCommandBuffer)?
        for chunk in stride(from: 0, to: pairs.count, by: 24) {
            let c = queue.makeCommandBuffer()!
            for p in chunk..<min(pairs.count, chunk + 24) {
                let (a, b) = pairs[p], x = dressed(worlds[a]), y = dressed(worlds[b]), k = min(1, max(0, (through - 0.38) / 0.37)), s = k * k * (3 - 2 * k)
                var g = x; (g.c0, g.c1, g.c2, g.c3, g.c4) = (x.c0 + (y.c0 - x.c0) * s, x.c1 + (y.c1 - x.c1) * s, x.c2 + (y.c2 - x.c2) * s, x.c3 + (y.c3 - x.c3) * s, x.c4 + (y.c4 - x.c4) * s)
                var all = layers[a]
                if a != b { for n in 0..<3 { paint(c, mixed[n], change, g, [layers[a][n], layers[b][n], noise, outline], extra: SIMD4(through, Float(n), 0, 0)) }; all = mixed }
                light(c, g, all, now.room, mended, now.wide)
                paint(c, pages[p], finish, g, finishers(all, now.room, mended, clear), finish: grading(now.wide))
            }
            c.commit(); last = c
        }
        last?.waitUntilCompleted()
        grid.withUnsafeMutableBufferPointer { out in
            nonisolated(unsafe) let out = out
            DispatchQueue.concurrentPerform(iterations: pairs.count) { p in
                var px = [UInt8](repeating: 0, count: W * H * 4); pages[p].getBytes(&px, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
                if let sheet {
                    let i = CGImage(width: W, height: H, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: CGDataProvider(data: Data(px) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
                    lock.withLock { sheet.draw(i, in: CGRect(x: step * cell.0, y: (pairs.count - 1 - p) * cell.1, width: cell.0, height: cell.1)) }; return
                }
                let base = (step * pairs.count + p) * row; var n = [Float](repeating: 0, count: gx * gy), sum: Float = 0, square: Float = 0, face: Float = 0
                for j in 0..<H { for i in 0..<W {
                    let q = (j * W + i) * 4, r = linear[Int(px[q + 2])], g = linear[Int(px[q + 1])], b = linear[Int(px[q])], g_ = min(gy - 1, j * gy / H) * gx + min(gx - 1, i * gx / W)
                    out[base + g_ * 3] += r; out[base + g_ * 3 + 1] += g; out[base + g_ * 3 + 2] += b; n[g_] += 1
                    let u = ((Float(i) + 0.5) / Float(W) - 0.5) * aspect - f.head.x, v = 0.5 - (Float(j) + 0.5) / Float(H) - f.head.y
                    if u * u / 0.7 + v * v < f.head.z * f.head.z * 0.7 { let l = 0.2126 * r + 0.7152 * g + 0.0722 * b; sum += l; square += l * l; face += 1 }
                } }
                for k in 0..<gx * gy { for c in 0..<3 { out[base + k * 3 + c] /= max(1, n[k]) } }
                let mean = sum / max(1, face); out[base + row - 2] = mean; out[base + row - 1] = max(0, square / max(1, face) - mean * mean).squareRoot()
            }
        }
    }
    let place = option("out")!
    if let sheet {
        let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: place) as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(d, sheet.makeImage()!, nil); CGImageDestinationFinalize(d)
    } else {
        try! grid.withUnsafeBytes { Data($0) }.write(to: URL(fileURLWithPath: place))
        try! (["\(steps) \(gx) \(gy) \(count)"] + names).joined(separator: "\n").write(toFile: place + ".txt", atomically: true, encoding: .utf8)
    }
    exit(0)
}
