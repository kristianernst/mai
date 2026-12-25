// Made-up pictures with known answers, so that the check itself can be trusted. check.sh runs it after every build.
import Foundation
import simd

func selfTest() throws {
    var wrong = 0
    func expect(_ ok: Bool, _ what: String) { if !ok { wrong += 1; print("The check is wrong about: \(what)") } }
    func film(_ frames: Int, fps: Double = 60, _ colour: (Int, Int, Int) -> SIMD3<Float>) -> Series {
        let s = Series(90, 160, frames, fps: fps, start: 0)
        for f in 0..<frames { for y in 0..<160 { for x in 0..<90 { let v = colour(f, x, y); s.cells[(f * 160 + y) * 90 + x] = SIMD4(Float16(v.x), Float16(v.y), Float16(v.z), 1) } } }
        return s
    }
    func grey(_ v: Float) -> SIMD3<Float> { SIMD3(repeating: v) }
    func on(_ f: Int, _ hertz: Double) -> Bool { (Double(f) / 60 * hertz).truncatingRemainder(dividingBy: 1) < 0.5 }
    // Flashes: how many, how strong, how bright, how large, and whether they happen together.
    let half: (Int, Int) -> Bool = { x, y in y < 80 }
    var f = flashes(film(180) { f, x, y in grey(half(x, y) && on(f, 4) ? 0.6 : 0.2) }, .light)
    expect(f.rate == 4 && f.tooMany && abs(f.share - 0.5) < 0.02, "four flashes a second over half the picture (\(f))")
    f = flashes(film(180) { f, x, y in grey(0.4 + 0.2 * sin(Float(f) / 60 * 4 * 2 * .pi)) }, .light); expect(f.rate == 4 && f.tooMany, "four soft waves a second (\(f))")
    f = flashes(film(180) { f, x, y in grey(on(f, 10) ? 0.6 : 0.2) }, .light); expect(f.rate >= 9 && f.tooMany, "ten flashes a second (\(f))")
    f = flashes(film(180) { f, x, y in grey(half(x, y) && on(f, 3) ? 0.6 : 0.2) }, .light); expect(f.rate == 3 && !f.tooMany, "exactly three flashes a second (\(f))")
    f = flashes(film(180) { f, x, y in grey(half(x, y) && on(f, 2) ? 0.6 : 0.2) }, .light); expect(f.rate == 2 && !f.tooMany, "two flashes a second (\(f))")
    f = flashes(film(180) { f, x, y in grey(on(f, 5) ? 0.28 : 0.2) }, .light); expect(f.rate == 0, "a flicker that's too weak to count (\(f))")
    f = flashes(film(180) { f, x, y in grey(on(f, 5) ? 1 : 0.85) }, .light); expect(f.rate == 0, "a flicker between two very bright pictures (\(f))")
    f = flashes(film(180) { f, x, y in grey(x < 20 && y < 24 && on(f, 5) ? 0.9 : 0.1) }, .light); expect(f.rate == 0, "a flicker over a sixth of 10° (\(f))")
    f = flashes(film(180) { f, x, y in grey(x < 30 && y < 30 && on(f, 5) ? 0.9 : 0.1) }, .light); expect(f.rate == 5 && f.tooMany, "a flicker over a third of 10° (\(f))")
    f = flashes(film(180) { f, x, y in grey(0.2 + 0.5 * Float(f) / 180) }, .light); expect(f.rate == 0 && f.share < 0.01 || f.rate == 0, "a slow rise (\(f))")
    f = flashes(film(180) { f, x, y in grey(on(f + (x * 7919 + y * 104729) % 60, 4) ? 0.6 : 0.2) }, .light); expect(f.rate == 0 && f.glitter > 0.95, "glitter, every place in its own time (\(f))")
    // The same at 30 pictures a second.
    f = flashes(film(90, fps: 30) { f, x, y in grey(half(x, y) && on(f * 2, 4) ? 0.6 : 0.2) }, .light); expect(f.rate == 4 && f.tooMany, "four flashes a second at 30 (\(f))")
    f = flashes(film(90, fps: 30) { f, x, y in grey(half(x, y) && on(f * 2, 3) ? 0.6 : 0.2) }, .light); expect(f.rate == 3 && !f.tooMany, "three flashes a second at 30 (\(f))")
    f = flashes(film(90, fps: 30) { f, x, y in grey(on(f * 2, 6) ? 0.6 : 0.2) }, .light); expect(f.tooMany, "six flashes a second at 30 (\(f))")
    f = flashes(film(90, fps: 30) { f, x, y in grey(on(f * 2 + (x * 7919 + y * 104729) % 60, 4) ? 0.6 : 0.2) }, .light); expect(f.rate == 0, "glitter at 30 (\(f))")
    // Red: from black, from a grey that's as bright, and blue, which isn't red.
    f = flashes(film(180) { f, x, y in on(f, 4) ? SIMD3(0.4, 0.02, 0.02) : grey(0) }, .red); expect(f.rate == 4 && f.tooMany, "red flashes from black (\(f))")
    f = flashes(film(180) { f, x, y in on(f, 4) ? SIMD3(0.6, 0.02, 0.02) : grey(0.14) }, .red); expect(f.rate == 4, "red flashes from grey (\(f))")
    f = flashes(film(180) { f, x, y in on(f, 4) ? SIMD3(0.02, 0.02, 0.9) : grey(0) }, .red); expect(f.rate == 0, "blue flashes (\(f))")
    f = flashes(film(180) { f, x, y in on(f, 4) ? SIMD3(0.5, 0.05, 0.05) : SIMD3(0.05, 0.05, 0.9) }, .colour); expect(f.rate == 4 && f.tooMany, "red against blue (\(f))")
    f = flashes(film(180) { f, x, y in on(f, 4) ? SIMD3(0.05, 0.6, 0.05) : SIMD3(0.6, 0.03, 0.6) }, .colour); expect(f.rate == 4 && f.tooMany, "green against magenta (\(f))")
    f = flashes(film(180) { f, x, y in on(f, 4) ? SIMD3(0.5, 0.3, 0.2) : SIMD3(0.5, 0.35, 0.3) }, .colour); expect(f.rate == 0, "neighbouring colours (\(f))")
    let w = swell(film(120) { f, x, y in grey(f < 60 ? 0.1 : 0.1 + 0.4 * exp(-Float(f - 60) / 12)) })
    expect(abs(w.size - 0.4) < 0.02 && w.up < 0.03 && w.down > 0.35 && w.down < 0.55, "a hit that takes 460 ms to fade (\(w))")
    // Jumps: soft hills that glide, with one cut; a hit; and a bright front that flies through.
    func hills(_ x: Float, _ y: Float) -> Float { 0.3 + 0.12 * sin(x * 0.21) + 0.12 * sin(y * 0.17 + x * 0.05) }
    var j = jumps(film(120) { f, x, y in grey(hills(Float(x) + Float(f) * 0.05 + (f >= 70 ? 14 : 0), Float(y))) }, except: []); expect(j.count == 1 && abs(j[0].time - 70.0 / 60) < 0.02, "one cut (\(j))")
    j = jumps(film(120) { f, x, y in grey(hills(Float(x) + Float(f) * 0.05, Float(y)) * (f < 70 ? 1 : 1.6)) }, except: []); expect(j.isEmpty, "a hit that only gets brighter (\(j))")
    j = jumps(film(120) { f, x, y in grey(hills(Float(x), Float(y)) + 0.8 * exp(-pow((Float(y) - Float(f - 40) * 5) / 4, 2))) }, except: []); expect(j.isEmpty, "a front that flies through (\(j))")
    // Loops: 10 s, and speeds that never meet.
    func waves(_ x: Int, _ y: Int, _ a: Float, _ b: Float) -> SIMD3<Float> { grey(0.3 + 0.15 * sin(Float(x) * 0.3 + a) + 0.13 * sin(Float(y) * 0.23 + Float(x) * 0.1 + b)) }
    let l = loop(film(200, fps: 4) { f, x, y in waves(x, y, Float(f) / 40 * 2 * .pi, Float(f) / 40 * 4 * .pi) }); expect(l.map { abs($0.seconds - 10) < 0.6 } ?? false, "a loop of ten seconds (\(String(describing: l)))")
    let never = loop(film(200, fps: 4) { f, x, y in waves(x, y, Float(f) * 0.031, Float(f) * 0.019) }); expect(never == nil, "a sky that doesn't loop (\(String(describing: never)))")
    // Fine flaws, in codes of 0…255 at half size.
    func codes(_ v: (Int, Int) -> Float) -> [Float] { (0..<540 * 960).map { v($0 % 540, $0 / 540) } }
    expect(bands(codes { x, y in 10 + Float(y / 14) * 1.2 }, 540, 960).share > 0.5, "bands"); expect(bands(codes { x, y in 10 + Float(y) * 0.05 }, 540, 960).share == 0, "a smooth gradient")
    let edge = straight(codes { x, y in x < 300 ? 20 : 45 }, 540, 960); expect(edge.first.map { $0.text.hasPrefix("upright") && $0.long > 0.99 } ?? false, "a straight edge (\(edge))")
    expect(straight(codes { x, y in Float(x + y / 9) < 300 ? 20 : 45 }, 540, 960).isEmpty, "an edge that leans"); expect(straight(codes { x, y in 20 + 25 / (1 + exp(Float(300 - x) / 5)) }, 540, 960).isEmpty, "a soft edge")
    let hole = dots(codes { x, y in x == 100 && y == 200 ? 0 : 120 }, 540, 960); expect(hole.count == 1, "one black dot (\(hole))")
    print(wrong == 0 ? "The check tested itself: all fine." : "\(wrong) wrong"); if wrong > 0 { exit(1) }
}
