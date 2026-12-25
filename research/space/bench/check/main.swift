// check run NAME…      measures the speed, one world after the other, then checks everything else, three side by side: result and sheet in /tmp/space-check/NAME/
// check cost NAME…     only the speed, in detail
// check table NAME…    what was found, for tired people
// check notes NAME…    the same as blocks for CHECKS.md
import AppKit
import Metal
import simd

struct Verdict: Codable { var state = 0, short = "", notes = [String]() }  // 0 fine, 1 look at it, 2 must change, 3 not checked
struct Report: Codable { var name = "", key = "", at = Date(), parts = [String: Verdict](), worst = "", numbers = [String: Double]() }
let titles = ["Flashes", "Faces", "Speed", "Flaws", "Stillness"]
/// Milliseconds on this Mac at 1398x2034, from SHARED.md. The kit has no limits of its own there, so its parts only show their time.
let limits = ["back": 0.35, "aura": 0.12, "front": 0.08]

/// Which build of the check this is.
let program: String = { let a = try? FileManager.default.attributesOfItem(atPath: CommandLine.arguments[0]); return String(Int((a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0), radix: 36) }()
/// Changes when the world, the kit or this check changes.
func key(_ id: String) -> String {
    var h: UInt64 = 14695981039346656037
    func add(_ u: URL) { if let d = try? Data(contentsOf: u) { d.withUnsafeBytes { raw in for b in raw { h = (h ^ UInt64(b)) &* 1099511628211 } } } }
    add(worlds.appending(path: id + ".metal")); for n in ((try? FileManager.default.contentsOfDirectory(atPath: kit.path)) ?? []).filter({ $0.hasSuffix(".metal") || $0.hasSuffix(".h") }).sorted() { add(kit.appending(path: n)) }
    add(here.appending(path: "check.metal")); return String(h, radix: 36) + "-" + program
}
func folder(_ id: String) -> URL { let u = scratch.appending(path: id); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
func save(_ r: some Encodable, _ url: URL) { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; try? e.encode(r).write(to: url, options: .atomic) }
func load<T: Decodable>(_ url: URL) -> T? { (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
func ms(_ v: Double) -> String { String(format: "%.3f", v) }
let isBusy = CommandLine.arguments.contains("--quiet")  // somebody plays: stills only
let isAgain = CommandLine.arguments.contains("--again")  // also worlds that haven’t changed

// MARK: - Speed

/// What the engine allows itself for space in one picture: 8 ms on a phone, 16 with half the pictures (SpaceBudget.swift). At best a phone needs 10 times as long as this Mac.
let budget = 0.80
/// What the reference picture takes when nobody else uses this Mac, in ms. Still the quickest of some ten thousand on 23 December.
let quiet = 0.348
/// What something would take on this Mac on its own, and how far off that may be.
struct Fair: Codable { var ms = 0.0, off = 0.0 }
/// layers: “back usual 1 1.0” is the layer, the moment, how many people, and the quality.
struct Cost: Codable { var key = "", slower = 1.0, drop = 0.0, layers = [String: Fair](), whole = [String: Fair](); func of(_ l: String, _ when: String = "drop", _ people: Int = 1, _ q: String = "1.0") -> Fair { layers["\(l) \(when) \(people) \(q)"] ?? Fair() } }
struct KitCost: Codable { var parts = [String: Double](), missing = [String]() }

/// Draws all jobs in one go, again and again, every few of them right after the reference. Whatever slows the Mac down slows both, so only their ratio counts, and only the quickest turns, which nobody disturbed.
func inTurn(_ jobs: [(any MTLCommandBuffer) -> Void], every: Int = 3, turns: Int, _ reference: (any MTLCommandBuffer) -> Void) -> (costs: [Fair], slower: Double) {
    guard let mine = Clock(1024) else { print("This GPU can’t write down its times, so there are no costs."); return (jobs.map { _ in Fair() }, 1) }
    clock = mine; defer { clock = nil }
    var times = [[[Double]]](repeating: [], count: jobs.count), refs = [[Double]](repeating: [], count: (jobs.count + every - 1) / every)
    for turn in -1..<turns {
        mine.reset(); let c = queue.makeCommandBuffer()!; var spans = [Range<Int>]()
        for (j, job) in jobs.enumerated() { if j % every == 0 { let a = mine.passes; reference(c); spans.append(a..<mine.passes) }; let a = mine.passes; job(c); spans.append(a..<mine.passes) }
        c.go(); let all = mine.read(); guard turn >= 0, all.count == mine.passes else { continue }  // the first turn only wakes the GPU up
        func each(_ r: Range<Int>) -> [Double] { all[r].map { max(0, $0.to - $0.from) } }
        var n = 0; for j in jobs.indices { if j % every == 0 { refs[j / every].append(each(spans[n])[0]); n += 1 }; times[j].append(each(spans[n])); n += 1 }
    }
    func low(_ v: [Double], _ n: Int) -> Double { let clean = v.filter { $0 > 0 }; let s = (clean.isEmpty ? v : clean).sorted().prefix(n); return s.reduce(0, +) / Double(max(1, s.count)) }
    /// Every pass by its own quickest turns, because in a whole picture one of them is nearly always disturbed.
    func passes(_ v: [[Double]], _ n: Int) -> Double { guard let first = v.first, !first.isEmpty else { return 0 }; return first.indices.reduce(0) { sum, p in sum + low(v.map { $0[p] }, n) } }
    let costs = jobs.indices.map { j -> Fair in
        let t = times[j], r = refs[j / every]; guard t.count == turns else { return Fair(ms: 0, off: 9) }
        // Three measurements in one, to see how well they agree.
        let thirds = (0..<3).map { k in passes(stride(from: k, to: turns, by: 3).map { t[$0] }, 2) / low(stride(from: k, to: turns, by: 3).map { r[$0] }, 2) * quiet }
        let ms = passes(t, 3) / low(r, 3) * quiet; return Fair(ms: ms, off: max(0.03 * ms, (thirds.max()! - thirds.min()!) / 2))
    }
    let all = refs.flatMap { $0 }.sorted(); guard let quickest = all.first else { return (costs, 1) }
    // Quicker than ever means that it isn't the same picture any more, and every number would be wrong.
    if quickest < 0.95 * quiet { print("Careful: the reference picture took only \(ms(quickest)) ms instead of \(ms(quiet)). Don’t trust these numbers.") }
    return (costs, all[all.count / 2] / quiet)
}
func measure(_ ids: [String], _ cast: Cast) {
    let tools = cast.tools, s = Studio(1398, 2034, tools), thin = Studio(1398, 2034, tools, share: 0.72), yard = tools.brush("check_yard")!, target = canvas(699, 1017)
    var shape = Frame(); shape.view = SIMD4(s.aspect, 1 / 2034, 0, 1); let same = shape
    let reference = { (c: any MTLCommandBuffer) in paint(c, target, yard, same, [noise]) }
    var first = true
    for id in ids {
        guard let (world, b) = try? cast.role(id) else { continue }
        // An ordinary moment, and three of the two seconds after a drop, of which the slowest counts.
        var jobs = [(any MTLCommandBuffer) -> Void](), keys = [String](), moments = [Double: (frame: Frame, shot: Shot, walk: Walker)](); let calm = s.walker(Song(kind: "groove")), loud = s.walker(Song(kind: "drop"))
        for (when, walk, t) in [("usual", calm, 8.0), ("drop", loud, 6.05), ("drop", loud, 6.5), ("drop", loud, 7.2)] {
            s.skip(walk, to: t, world); let shot = film.small(walk.index(t), dark: false), c = queue.makeCommandBuffer()!, d = s.layers(c, t, walk, [(world, b)], shot)
            let outline = canvas(s.outline.width, s.outline.height), copy = c.makeBlitCommandEncoder()!; copy.copy(from: s.outline, to: outline); copy.endEncoding(); c.go()
            if when == "drop" { moments[t] = (d.frame, shot, walk) }
            for people in [1, 4] { for q in people == 1 ? [Float(1), 0.6, 0.4] : [1, 0.4] {
                var f = people == 4 ? d.frame.crowded() : d.frame; f.view.w = q; let still = f
                for (l, brush, tex) in [("back", b.back, [noise]), ("aura", b.aura, [noise, outline]), ("front", b.front, [noise])] { keys.append("\(l) \(when == "usual" ? when : "\(t)") \(people) \(q)"); jobs.append { paint($0, target, brush, still, tex) } }
            } }
        }
        let (costs, slower) = inTurn(jobs, turns: 36, reference); var cost = Cost(); cost.slower = slower
        let all = Dictionary(uniqueKeysWithValues: zip(keys, costs))
        func sum(_ t: Double) -> Double { limits.reduce(0) { $0 + (all["\($1.key) \(t) 1 1.0"]?.ms ?? 0) / $1.value } }
        let worst = moments.keys.max { sum($0) < sum($1) }!; cost.drop = worst
        for (k, v) in all { let p = k.components(separatedBy: " "); if p[1] == "usual" { cost.layers[k] = v } else {
            // Every layer in its own worst moment.
            let new = "\(p[0]) drop \(p[2]) \(p[3])"; if v.ms > cost.layers[new]?.ms ?? 0 { cost.layers[new] = v }
        } }
        // The whole picture in the worst second: everything on, and as the engine thins it out on a hot phone. Then the same while two worlds like this one run.
        let m = moments[worst]!; var pictures = [(any MTLCommandBuffer) -> Void]()
        for (studio, quality) in [(s, Float(1)), (thin, 0.4)] { for two in [false, true] {
            var song = Song(kind: "drop"); if two { song.change = worst - 0.26 }; let w = studio.walker(song); (w.kept, w.time) = (m.walk.kept, m.walk.time); var f = m.frame; f.view.w = quality; let still = f
            pictures.append { let d = studio.layers($0, worst, w, two ? [(world, b), (world, b)] : [(world, b)], m.shot, frame: still); studio.finish($0, d, m.shot) }
        } }
        cost.whole = Dictionary(uniqueKeysWithValues: zip(["full", "full change", "thin", "thin change"], inTurn(pictures, every: 1, turns: 27, reference).costs))
        cost.key = key(id); save(cost, folder(id).appending(path: "cost.json"))
        if first { first = false; kitParts(s, m.frame, m.shot, m.walk, reference) }
    }
}
/// What everybody pays: floors, echoes, the passage and the stage.
func kitParts(_ s: Studio, _ f: Frame, _ shot: Shot, _ walk: Walker, _ reference: @escaping (any MTLCommandBuffer) -> Void) {
    var names = [String](), jobs = [(any MTLCommandBuffer) -> Void](), out = KitCost(parts: [:], missing: s.tools.missing); let target = canvas(699, 1017); var calm = f; calm.mood = SIMD4(0.6, 0.55, 0, 0)
    if let g = s.ground { for (k, kind) in [(1, "glass"), (2, "water"), (3, "dust"), (4, "grid")] { for (word, base) in [("", calm), (" at the drop", f)] { var x = base; x.eye.w = Float(k); let still = x; names.append(kind + word); jobs.append { paint($0, target, g, still, [noise, shot.room, s.mended, s.backs[0], s.outline]) } } } } else { out.missing.append("Ground.metal isn’t there yet") }
    if let e = s.echo { names.append("echoes"); jobs.append { paint($0, target, e, f, [noise, s.outline, s.past], ages: walk.ages(1)) } } else { out.missing.append("Echo.metal isn’t there yet") }
    if let ch = s.change { names.append("passage"); jobs.append { c in for (n, l) in [s.backs, s.auras, s.fronts].enumerated() { paint(c, target, ch, f, [l[0], l[1], noise, s.outline], extra: SIMD4(0.5, Float(n), 0, 0)) } } } else { out.missing.append("Change.metal isn’t there yet") }
    let drawn = Studio.Drawn(layers: [s.backs[0], s.auras[0], s.fronts[0]], frame: f); names.append("stage"); jobs.append { s.trace($0, f, shot); s.finish($0, drawn, shot) }
    out.parts = Dictionary(uniqueKeysWithValues: zip(names, inTurn(jobs, turns: 30, reference).costs.map(\.ms))); save(out, scratch.appending(path: "kit.json"))
}
/// Over, only when that's certain. -1 fine, 0 can't be told, 1 over.
func over(_ f: Fair, _ limit: Double) -> Int { f.ms - f.off > limit ? 1 : f.ms + f.off > limit ? 0 : -1 }
/// What the phone does with a whole picture, by the engine's own rules.
func phone(_ c: Cost, _ key: String) -> (rank: Int, words: String) {
    let full = c.whole["full" + key]?.ms ?? 0, thin = c.whole["thin" + key]?.ms ?? 0
    return full <= budget ? (0, "full") : thin <= budget ? (1, "thinner") : thin <= budget * 2 ? (2, "half") : (3, "off")
}
func show(_ f: Fair) -> String { "\(ms(f.ms)) ± \(ms(f.off))" }
func verdict(_ c: Cost) -> Verdict {
    var v = Verdict(), top = 0.0
    for name in ["back", "aura", "front"] {
        let limit = limits[name]!, usual = c.of(name, "usual"), drop = c.of(name), four = c.of(name, "drop", 4), hot = c.of(name, "drop", 1, "0.4"); top = max(top, max(usual.ms, drop.ms) / limit)
        if over(usual, limit) == 1 { v.state = 2; v.notes.append("`\(name)` takes \(show(usual)) ms all the time, the limit is \(ms(limit)).") }
        else if over(drop, limit) == 1 { v.state = 2; v.notes.append("`\(name)` takes \(show(drop)) ms after the drop, the limit is \(ms(limit)). Usually it’s \(ms(usual.ms)).") }
        else if over(drop, limit) == 0 || over(usual, limit) == 0 { v.state = max(v.state, 1); v.notes.append("`\(name)` is right at its limit of \(ms(limit)): \(show(drop.ms > usual.ms ? drop : usual)) ms.") }
        if four.ms > 1.25 * drop.ms, over(four, limit) == 1 { v.state = max(v.state, 1); v.notes.append("With four people `\(name)` takes \(show(four)) ms instead of \(ms(drop.ms)). Leave the loop over `hands(f)` early where no hand is near.") }
        if hot.ms > 0.8 * drop.ms, drop.ms > 0.6 * limit { v.state = max(v.state, 1); v.notes.append("`\(name)` takes \(Int((hot.ms / max(1e-6, drop.ms) * 100).rounded()))% at quality 0.4. It should be about 70%: use `f.view.w` for fewer octaves and steps.") }
    }
    let alone = phone(c, ""), pair = phone(c, " change"), full = c.whole["full"]?.ms ?? 0
    v.short = "\(Int((top * 100).rounded()))% · \(String(format: "%.2f", full)) \(alone.words) · \(pair.words)"
    if alone.rank == 3 { v.state = 2 } else if alone.rank == 2 { v.state = max(v.state, 1) }
    if alone.rank >= 2 { v.notes.append("The whole picture takes \(ms(full)) ms in its worst second and still \(ms(c.whole["thin"]?.ms ?? 0)) thinned out. The engine has \(ms(budget)), so a phone \(alone.rank == 2 ? "would show half the pictures" : "would give up on space").") }
    return v
}
/// The fair cost of every world, for `cost.sh` and CHECKS.md.
func costs(_ ids: [String], markdown: Bool) -> String {
    var rows = [[String]](), slower = 1.0
    for id in ids {
        guard let c: Cost = load(folder(id).appending(path: "cost.json")) else { rows.append([id, "–", "–", "–", "–", "doesn’t compile, or wasn’t measured"]); continue }
        let stale = c.key.split(separator: "-").first != key(id).split(separator: "-").first
        slower = max(slower, c.slower); var words = [String]()
        if stale { words.append("changed since measured") }
        let cells = ["back", "aura", "front"].map { l -> String in
            let u = c.of(l, "usual"), d = c.of(l), limit = limits[l]!, most = max(u.ms, d.ms), state = max(over(u, limit), over(d, limit))
            if state == 1 { words.append("\(l) over by \(Int(((most / limit - 1) * 100).rounded()))%" + (over(u, limit) == 1 ? "" : " at the drop")) } else if state == 0 { words.append("\(l) at the limit") }
            if over(c.of(l, "drop", 4), limit) == 1, state < 1 { words.append("\(l) over with four people") }
            return "\(ms(u.ms)) \(ms(d.ms)) \(ms(c.of(l, "drop", 4).ms)) \(ms(c.of(l, "drop", 1, "0.4").ms)) \(String(format: "±%.0f%%", 100 * max(u.off / max(1e-6, u.ms), d.off / max(1e-6, d.ms))))"
        }
        let wf = c.whole["full"] ?? Fair(), wt = c.whole["thin"] ?? Fair()
        let wOff = 100 * max(wf.off / max(1e-6, wf.ms), wt.off / max(1e-6, wt.ms))
        let total = "\(ms(wf.ms)) \(ms(wt.ms)) \(String(format: "±%.0f%%", wOff))"
        rows.append([id] + cells + [total, words.isEmpty ? "fine" : words.joined(separator: ", ")])
    }
    let head = ["World", "back, up to 0.350", "aura, up to 0.120", "front, up to 0.080", "whole (full / thin)", "Really over?"], under = "usual drop  four  q 0.4"
    func pad(_ s: String, _ n: Int) -> String { s + String(repeating: " ", count: max(0, n - s.count)) }
    if markdown { return "| " + head.joined(separator: " | ") + " |\n| --- | --- | --- | --- | --- | --- |\n" + rows.map { "| " + $0.joined(separator: " | ") + " |" }.joined(separator: "\n") + "\n" }
    return "\n" + zip(head, [12, 32, 32, 32, 22, 20]).map(pad).joined() + "\n" + pad("", 12) + ([under, under, under].map { pad($0, 32) } + [pad("full  thin", 22)]).joined() + "\n" + rows.map { zip($0, [12, 32, 32, 32, 22, 20]).map(pad).joined() }.joined(separator: "\n")
        + "\n\nms on this Mac at 1398x2034 if nobody else used it. usual: an ordinary moment. drop: the worst moment of the two seconds after it. four: the same with four people. q 0.4: on a hot phone. whole: full picture vs thinned (q 0.4, 0.72x scale) at worst drop second.\nThe Mac is \(String(format: "%.2f", slower)) times slower than usual right now, which is taken out. “over” is only said when it’s certain, beyond the ±. A phone takes 10 to 20 times as long.\n"
}

// MARK: - One world

/// The stages of one thread, used again for the next world.
final class Stages {
    let tools: Kit, s: Studio, big: Studio, shapes: [(name: String, studio: Studio)]
    init(_ tools: Kit) { let s = Studio(540, 960, tools); (self.tools, self.s, big) = (tools, s, Studio(1080, 1920, tools)); shapes = [("9:16", s), ("3:4", Studio(720, 960, tools)), ("1:1", Studio(720, 720, tools)), ("4:3", Studio(960, 720, tools))] }
}
func check(_ id: String, _ roles: Cast, _ stages: Stages) -> Report {
    var out = Report(); let begun = Date(), tools = roles.tools, s = stages.s, big = stages.big
    let world: World, brushes: Brushes
    do { (world, brushes) = try roles.role(id) } catch {
        out.name = id; for t in titles { out.parts[t] = Verdict(state: 3, short: "–") }
        out.parts["Flaws"] = Verdict(state: 2, short: "doesn’t compile", notes: ["It doesn’t compile: \((error as? Oops)?.text ?? "\(error)")"]); return out
    }
    out.name = world.name
    let cast = [(world: world, brushes: brushes)], dir = folder(id)
    var bad = Bad(), sheet = [(String, CGImage)](), flash = Verdict(), face = Verdict(), flaws = Verdict(), still = Verdict()
    func log(_ what: String) { if CommandLine.arguments.contains("--time") { print(String(format: "%6.2f s  %@", -begun.timeIntervalSinceNow, what)) } }

    // Flashes: the drop from the first second on, the fastest song, the drop of the fastest song in a dark room, and both ways of a change.
    var over = [(Double, Float, Float)]()
    if !isBusy {
        var runs: [(name: String, song: Song, cast: [(world: World, brushes: Brushes)], from: Double, to: Double, fps: Double, how: String)] = [
            ("the start and the drop", Song(kind: "drop"), cast, 0, 10.5, 30, "--song drop --from 14"),
            ("the fastest song", Song(kind: "fast", bpm: 180, veil: 1, from: 28), cast, 1, 6, 30, "--song fast --bpm 180 --veil 1 --from 28"),
            ("the drop at 180 in the dark", Song(kind: "drop", bpm: 180, dark: true, veil: 1, from: 18), cast, 4.5, 9, 60, "--song drop --bpm 180 --dark --veil 1 --from 18")]
        // A calm partner, so that what flashes is this world or the passage.
        if s.change != nil, let (o, ob) = try? roles.role(id == "aurora" ? "velvet" : "aurora") {
            runs.append(("the change from \(o.name)", Song(kind: "drop", veil: 1, change: 6), [(o, ob), cast[0]], 4.7, 8, 30, "\(o.id).metal --to \(id).metal --at 6 --song drop --veil 1"))
            runs.append(("the change to \(o.name)", Song(kind: "fast", bpm: 180, dark: true, veil: 1, change: 3), [cast[0], (o, ob)], 1.5, 4.8, 30, "--to \(o.id).metal --at 3 --song fast --bpm 180 --dark --veil 1"))
        } else { flash.notes.append("Changes aren’t checked: there’s no `change` in the kit yet.") }
        var top = (rate: 0, share: Float(0), time: 0.0, name: "")
        for (i, r) in runs.enumerated() { autoreleasepool {
            let series = record(s, s.walker(r.song), r.cast, from: r.from, to: r.to, fps: r.fps, bad: &bad) { t, v in if i == 0 { over.append((t, v.x, v.y)) } }
            let light = flashes(series, .light), red = flashes(series, .red), hues = flashes(series, .colour), key = "flash \(i)"
            (out.numbers[key + " rate"], out.numbers[key + " share"], out.numbers[key + " red"], out.numbers[key + " glitter"]) = (Double(light.rate), Double(light.share), Double(red.rate), Double(light.glitter))
            if light.rate > top.rate || light.rate == top.rate && light.share > top.share { top = (light.rate, light.share, light.time, r.name) }
            if red.rate > top.rate { top = (red.rate, red.share, red.time, r.name) }
            out.numbers[key + " colour"] = Double(hues.rate); if hues.rate > top.rate { top = (hues.rate, hues.share, hues.time, r.name) }
            if light.tooMany || red.tooMany || hues.tooMany {
                // Is it the world, or the ground and the echoes?
                s.bare = true; let alone = record(s, s.walker(r.song), r.cast, from: r.from, to: r.to, fps: r.fps, bad: &bad); s.bare = false
                for (f, word, kind) in [(light, "flashes", Kind.light), (red, "red flashes", .red), (hues, "changes to the opposite colour", .colour)] where f.tooMany {
                    let own = flashes(alone, kind).tooMany; flash.state = max(flash.state, own ? 2 : 1)
                    flash.notes.append("\(f.rate) \(word) in one second in \(r.name), three are allowed. The second ends at \(clock(f.time)), \(f.place). At most \(percent(f.share)) of the picture at once. " + (own ? "" : "Without ground and echoes it’s fine, so it isn’t yours alone. ") + "`\(r.how)`")
                    if out.worst.isEmpty { out.worst = "\(clock(f.time)) in \(r.name)" }
                }
            }
            if red.rate > 0, !red.tooMany, red.share > 0.25 { flash.state = max(flash.state, 1); flash.notes.append("Saturated red flashes over \(percent(red.share)) of the picture in \(r.name), \(red.rate) a second (\(clock(red.time))). Take the red below 80% of all light, or let it glow steadily.") }
            if light.glitter > 0.6, i == 1 || i == 2 { flash.state = max(flash.state, 1); flash.notes.append("\(percent(light.glitter)) of the picture sparkles more than three times a second in \(r.name). Each spark in its own time, so it isn’t a flash, but it’s restless.") }
            let big = swell(series); out.numbers[key + " swell"] = Double(big.size)
            if big.size > 0.06, i != 0 || big.time > 3.2 {
                if big.down < 0.2 { flash.state = max(flash.state, 1); flash.notes.append("Big light goes out in \(Int(big.down * 1000)) ms after \(clock(big.time)) in \(r.name) (at least 250). `\(r.how)`") }
            }
            // The light of every cell over time, to look at with other tools: 90 x 160 half floats, rgb1, 60 a second.
            if let to = ProcessInfo.processInfo.environment["DUMP"] { try? Data(bytes: series.buffer.contents(), count: series.buffer.length).write(to: URL(fileURLWithPath: "\(to)-\(i).raw")) }
            log(r.name)
        } }
        flash.short = top.rate == 0 ? "none" : "\(top.rate) a second, \(percent(top.share)) at once"
        if top.rate == 3, flash.state < 2 { flash.state = 1; flash.notes.append("Three flashes a second in \(top.name) (\(clock(top.time)), \(percent(top.share)) of the picture at once). That’s the limit, and a song above 180 BPM breaks it. Let the beat change less than a tenth of full brightness, or a smaller place.") }
        if out.worst.isEmpty { out.worst = top.rate > 0 ? "\(clock(top.time)) in \(top.name)" : "" }
    } else { flash = Verdict(state: 3, short: "not now, game on") }

    // Faces, large, in three skins.
    do {
        var gloom: (Float, String) = (9, ""), low: (Float, String) = (9, ""), high: (Float, String) = (0, ""), tint: (Float, String) = (0, ""), haze: (Float, String) = (9, ""), halo: (Float, String) = (0, "")
        for (dark, times) in [(false, [2.4, 4, 5.6, 6.03, 6.2, 7, 8.5, 10]), (true, [6.03, 8.5])] {
            let walk = big.walker(Song(kind: "drop", dark: dark, veil: dark ? 1 : nil))
            for t in times {
                big.skip(walk, to: t, world); let index = walk.index(t), shot = film.large(index, dark: dark), c = queue.makeCommandBuffer()!, d = big.layers(c, t, walk, cast, shot); c.go()
                let patch = around(big, d.frame); var rooms = [Skin: [UInt8]](), skins = [Skin: any MTLTexture]()
                for k in Skin.allCases { let r = film.recoloured(index, k, dark: dark), c = queue.makeCommandBuffer()!; skins[k] = r; big.camera(c, d.frame, dark ? film.recoloured(index, k, dark: false) : r); c.go(); rooms[k] = big.pixels(patch) }
                let l = rooms[.light]!, m = rooms[.dark]!; let skin = (0..<patch.w * patch.h).map { Int(l[$0 * 4 + 1]) - Int(m[$0 * 4 + 1]) > 40 }
                for k in Skin.allCases {
                    let c = queue.makeCommandBuffer()!, own = Shot(room: skins[k]!, matte: shot.matte); big.trace(c, d.frame, own); big.finish(c, d, own, grain: false); c.go()
                    let now = big.pixels(patch), v = compare(now, rooms[k]!, skin: skin, patch, big, d.frame), at = "\(k.rawValue) skin, \(clock(t))\(dark ? " in the dark" : "")"
                    if dark { if v.bright < gloom.0 { gloom = (v.bright, at) } } else { if v.bright < low.0 { low = (v.bright, at) }; if v.bright > high.0 { high = (v.bright, at) } }
                    if !dark, v.colour > tint.0 { tint = (v.colour, at) }; if v.detail < haze.0 { haze = (v.detail, at) }; if v.halo > halo.0 { halo = (v.halo, at) }
                    if t == 6.2 || t == 8.5 {
                        let r = CGFloat(d.frame.head.z) * 1920 * 3.2, x = (CGFloat(d.frame.head.x) / CGFloat(big.aspect) + 0.5) * 1080, y = (0.5 - CGFloat(d.frame.head.y)) * 1920
                        let square = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
                        if t == 6.2 { let c = queue.makeCommandBuffer()!; big.camera(c, d.frame, skins[k]!); c.go(); if let i = big.image().cropping(to: square) { sheet.append(("\(k.rawValue), camera", i)) }; let again = queue.makeCommandBuffer()!; big.finish(again, d, own, grain: false); again.go() }
                        if let i = big.image().cropping(to: square) { sheet.append(("\(k.rawValue) \(t)\(dark ? ", dark room" : "") · \(Int(v.bright * 100))%", i)) }
                    }
                }
            }
        }
        out.numbers["face dark room"] = Double(gloom.0)
        (out.numbers["face low"], out.numbers["face high"], out.numbers["face tint"], out.numbers["face detail"], out.numbers["face halo"]) = (Double(low.0), Double(high.0), Double(tint.0), Double(haze.0), Double(halo.0))
        face.short = "\(Int((low.0 * 100).rounded()))–\(Int((high.0 * 100).rounded()))% light, colour \(Int(tint.0.rounded()))"
        func say(_ state: Int, _ t: String) { face.state = max(face.state, state); face.notes.append(t) }
        if low.0 < 0.5 { say(2, "The face keeps only \(Int(low.0 * 100))% of its light (\(low.1)).") } else if low.0 < 0.62 { say(1, "The face drops to \(Int(low.0 * 100))% of its light (\(low.1)).") }
        if gloom.0 < 0.2 { say(1, "In a dark room the face has \(Int(gloom.0 * 100))% of the light it has in a bright one (\(gloom.1)). Give it more light from `back` or `aura`.") }
        if high.0 > 2.2 { say(2, "The face gets \(two(high.0)) times as bright (\(high.1)).") } else if high.0 > 1.6 { say(1, "The face gets \(two(high.0)) times as bright (\(high.1)).") }
        if tint.0 > 20 { say(2, "The skin changes colour a lot: \(Int(tint.0)) steps (\(tint.1)); 10 is easy to see.") } else if tint.0 > 12 { say(1, "The skin takes on the world’s colour: \(Int(tint.0)) steps (\(tint.1)); 10 is easy to see.") }
        if haze.0 < 0.65 { say(haze.0 < 0.45 ? 2 : 1, "Haze over the face: only \(Int(haze.0 * 100))% of its light and shade is left (\(haze.1)). Bright light close to the head spills over it.") }
        if halo.0 > 14 { say(1, "The light around the head is \(Int(halo.0)) times as bright as the face (\(halo.1)), so the face looks like a hole. Dim the aura next to the head, or let it start further out.") }
        let covered = over.filter { $0.1 > 0.08 || $0.2 > 0.10 }
        if let w = covered.max(by: { $0.1 + $0.2 < $1.1 + $1.2 }) { say(1, "`front` flies across the face at \(clock(w.0)) (\(percent(w.1)) solid, \(percent(w.2)) bright). The stage clears it, which leaves a hole in the shape of a head. Lead it around `f.head`.") }
        log("faces")
    }

    // Flaws.
    var found = 0
    func flaw(_ state: Int, _ t: String) { flaws.state = max(flaws.state, state); flaws.notes.append(t); found += 1 }
    let walk = big.walker(Song(kind: "drop"))
    var groove = Frame()
    for t in [3.6, 5.6, 6.05, 7, 9.5] {
        big.skip(walk, to: t, world); let c = queue.makeCommandBuffer()!, d = big.layers(c, t, walk, cast, film.small(walk.index(t), dark: false)); c.go(); if t == 3.6 { groove = d.frame }
        for (n, layer) in ["back", "aura", "front"].enumerated() {
            let v = codes(d.layers[n], tools), w = big.W / 2, h = big.H / 2
            if n == 0 {
                let b = bands(v, w, h); out.numbers["bands"] = max(out.numbers["bands"] ?? 0, Double(b.share))
                if b.share > 0.01, !flaws.notes.contains(where: { $0.hasPrefix("Bands") }) { flaw(b.share > 0.04 ? 2 : 1, "Bands in the dark gradients of `back`, \(percent(b.share)) of the picture (\(b.place), \(clock(t))).") }
                let k = dots(v, w, h); if k.count > 0, !flaws.notes.contains(where: { $0.contains("black dots") }) { flaw(k.count > 8 ? 2 : 1, "\(k.count) black dots in `back` (\(k.place), \(clock(t))).") }
            }
            if let e = straight(v, w, h).first(where: { e in n != 0 || e.text.hasPrefix("upright") || world.ground == 0 && abs(e.long) > 0.6 }), !flaws.notes.contains(where: { $0.contains("dead straight edge in `\(layer)`") }) { flaw(1, "A dead straight edge in `\(layer)`, \(e.text), \(percent(e.long)) long (\(clock(t))).") }
        }
    }
    log("bands, dots, edges")
    for front in [false, true] {
        let r = shimmer(world, brushes, tools, groove, front: front); out.numbers["shimmer \(front ? "front" : "back")"] = Double(r.share)
        if r.share > 0.05 { flaw(r.share > 0.2 ? 2 : 1, "`\(front ? "front" : "back")` shimmers when the eye moves: \(percent(r.share)) of the lit places flicker by more than 12%, the worst by \(percent(r.much)) (\(r.place)). Lines and stars need a radius of at least 1.5 × `f.view.y`, because layers are drawn at half size.") }
    }
    log("shimmer")
    var tall = 0.0
    for (name, u) in stages.shapes {
        let w = u.W, h = u.H, k = u.walker(Song(kind: "drop"))
        for t in [4.0, 6.3] {
            u.skip(k, to: t, world); let shot = film.large(k.index(t), dark: false), c = queue.makeCommandBuffer()!, d = u.layers(c, t, k, cast, shot); u.finish(c, d, shot); c.go(); sheet.append(("\(name) \(t)", u.image()))
            let v = codes(d.layers[0], tools), hw = w / 2, hh = h / 2, side = max(6, hw / 8)
            func busy(_ xs: Range<Int>) -> Double { var sum: Float = 0, sq: Float = 0, n: Float = 0; for y in 0..<hh { for x in xs { let q = v[y * hw + x]; sum += q; sq += q * q; n += 1 } }; return Double((sq / n - sum * sum / n / n).squareRoot() + sum / n) }
            let sides = min(busy(0..<side), busy(hw - side..<hw)); if w == 540 { tall = max(tall, sides) } else if t == 4, sides < 5, tall > 15 { flaw(1, "The sides are empty in \(name): \(Int(sides)) of 255 where 9:16 has \(Int(tall)).") }
            if let e = straight(v, hw, hh).first(where: { $0.text.hasPrefix("upright") }), w != 540, !flaws.notes.contains(where: { $0.contains("dead straight edge") }) { flaw(1, "A dead straight edge in `back` in \(name), \(e.text), \(percent(e.long)) long.") }
            // The stage stops asking for the aura 0.6 away from the body.
            var o = [Float16](repeating: 0, count: u.ow * u.oh * 4), a = [Float16](repeating: 0, count: hw * hh * 4), cut: Float = 0
            u.outline.getBytes(&o, bytesPerRow: u.ow * 8, from: MTLRegionMake2D(0, 0, u.ow, u.oh), mipmapLevel: 0); d.layers[1].getBytes(&a, bytesPerRow: hw * 8, from: MTLRegionMake2D(0, 0, hw, hh), mipmapLevel: 0)
            for y in 0..<hh { for x in 0..<hw { let q = Float(o[(y * u.oh / hh * u.ow + x * u.ow / hw) * 4]); if q > 0.55, q < 0.59 { let i = (y * hw + x) * 4; cut = max(cut, Float(a[i + 3]), Float(max(a[i], a[i + 1], a[i + 2]))) } } }
            if cut > 0.012, !flaws.notes.contains(where: { $0.contains("0.6 away") }) { flaw(1, "`aura` is still \(two(cut)) bright 0.6 away from the body, where the stage cuts it off. Let it fade out before that.") }
        }
    }
    log("other shapes"); s.bare = true
    later(world, cast, s, &flaws, &found); log("a quarter of an hour later")
    if !isBusy {
        let calm = Song(kind: "groove", veil: 1, frozen: 3, steady: true)
        if let l = loop(record(s, s.walker(calm), cast, from: 5, to: 80, fps: 4, cell: 12, bad: &bad)) { flaw(l.seconds < 20 ? 2 : 1, "\(percent(l.share)) of the picture is back where it was after \(String(format: "%.1f", l.seconds)) s. People will see that loop."); out.numbers["loop"] = l.seconds }
        log("loops")
        let half = stride(from: 0.0, to: 12, by: 0.25).map { $0 } + [5.967, 5.983, 6.017, 5.9, 5.917]
        var cuts = jumps(record(s, s.walker(Song(kind: "drop", veil: 1, frozen: 3)), cast, from: 4, to: 9, bad: &bad), except: half)
        out.numbers["jumps"] = Double(cuts.count)
        // Things that click into place on sixteenth notes are meant to.
        let clicks = cuts.filter { abs(($0.time / 0.125).rounded() * 0.125 - $0.time) < 0.02 }.count; if clicks * 10 > cuts.count * 8 { cuts = [] }
        if !cuts.isEmpty { flaw(cuts.count > 3 ? 2 : 1, "The picture jumps between two frames \(cuts.count == 1 ? "once" : "\(cuts.count) times"), off the beat: \(cuts.prefix(3).map { "\(clock($0.time)) (\($0.place), \(percent($0.much)))" }.joined(separator: "; ")).") }
        log("jumps")
    }

    s.bare = false
    // Stillness: the same three seconds with Reduce Motion and with a silent song.
    func rest(_ song: Song, _ name: String) -> (light: Float, moves: Float, series: Series) {
        var song = song; (song.veil, song.frozen) = (1, 3)
        let r = record(s, s.walker(song), cast, from: 5, to: 7.2, fps: 30, bad: &bad); sheet.append((name, s.image())); var m: Float = 0, l: Float = 0
        for f in stride(from: 0, to: r.frames - 3, by: 3) { for c in 0..<r.size { m += abs(r.light(f + 3, c) - r.light(f, c)); l += r.light(f, c) } }
        return (l / Float(r.size * ((r.frames - 3 + 2) / 3)), m / max(1e-6, l), r)
    }
    let usual = rest(Song(kind: "groove"), "groove"), calm = rest(Song(kind: "groove", still: true), "Reduce Motion"), hush = rest(Song(kind: "groove", silent: true), "silent song")
    (out.numbers["still light"], out.numbers["still moves"], out.numbers["silent light"], out.numbers["silent moves"]) = (Double(calm.light / usual.light), Double(calm.moves / usual.moves), Double(hush.light / usual.light), Double(hush.moves / usual.moves))
    let k = flashes(calm.series, .light); if k.rate > 0 { still.state = 2; still.notes.append("It flashes with Reduce Motion, \(k.rate) a second.") }
    if calm.moves > 0.25 * usual.moves { still.state = max(still.state, 1); still.notes.append("With Reduce Motion it still moves \(Int(calm.moves / usual.moves * 100))% as much as usual. Something runs on another clock than `f.time.x` and `f.time.z`.") }
    if calm.light < 0.4 * usual.light { still.state = max(still.state, 1); still.notes.append("With Reduce Motion only \(Int(calm.light / usual.light * 100))% of the light is left, so it looks switched off.") }
    if hush.light < 0.25 * usual.light { still.state = max(still.state, 1); still.notes.append("With a silent song only \(Int(hush.light / usual.light * 100))% of the light is left. Keep a floor under everything that depends on `f.sound`.") }
    if hush.moves > 0.9 * usual.moves { still.state = max(still.state, 1); still.notes.append("A silent song moves \(Int(hush.moves / usual.moves * 100))% as much as a groove. It should calm down.") }
    still.short = "rest \(Int(calm.moves / usual.moves * 100))%, silent \(Int(hush.light / usual.light * 100))%"
    log("stillness")
    if bad.broken > 0 { flaws.state = 2; found += 1; flaws.notes.insert("Broken numbers (NaN or infinite) in \(bad.broken) places, first in `\(bad.place)`. Usually a division by zero, or `pow`, `sqrt` or `normalize` of something that isn’t positive.", at: 0) }
    if bad.below > 0 { flaws.state = max(flaws.state, 1); found += 1; flaws.notes.append("Light below zero in \(bad.below) places, first in `\(bad.belowPlace)`. It punches dark holes. End with `max(0, c)`.") }
    flaws.short = found == 0 ? "none" : "\(found) found"

    // Pictures of the song, first in the sheet.
    let show = s.walker(Song(kind: "drop")); var strip = [(String, CGImage)]()
    for t in [1.2, 2.4, 4, 5.6, 6.05, 6.4, 8, 10] { s.skip(show, to: t, world); let shot = film.large(show.index(t), dark: false), c = queue.makeCommandBuffer()!, d = s.layers(c, t, show, cast, shot); s.finish(c, d, shot); c.go(); strip.append((clock(t), s.image())) }
    paste([strip, sheet.filter { $0.0.contains(":") } + sheet.filter { ["groove", "Reduce Motion", "silent song"].contains($0.0) }, Skin.allCases.flatMap { k in sheet.filter { $0.0.hasPrefix(k.rawValue) } }], to: dir.appending(path: "sheet.jpg"), title: "\(world.name), checked \(Date().formatted(date: .omitted, time: .shortened))")
    (out.parts["Flashes"], out.parts["Faces"], out.parts["Flaws"], out.parts["Stillness"]) = (flash, face, flaws, still)
    log("done")
    return out
}
/// The same picture a quarter of an hour later. The clocks only start again in a new scene (DIRECTOR.md), so things can drift away for that long.
func later(_ world: World, _ cast: [(world: World, brushes: Brushes)], _ s: Studio, _ flaws: inout Verdict, _ found: inout Int) {
    let walk = s.walker(Song(kind: "groove", veil: 1, frozen: 3)); s.skip(walk, to: 4, world); let base = walk.frame(4, world), shot = film.small(walk.index(4), dark: false)
    func light(_ f: Frame) -> Float { let c = queue.makeCommandBuffer()!; _ = s.layers(c, 4, walk, cast, shot, frame: f); c.go(); let v = codes(s.backs[0], s.tools); return v.reduce(0, +) / Float(v.count) }
    let now = light(base); var least = Float.infinity, when: Float = 0
    for t in [Float(300), 600, 950] { var f = base; (f.time.x, f.time.y, f.time.z, f.beat.y) = (t, t, t * 0.8, t * 2); let l = light(f); if l < least { (least, when) = (l, t) } }
    if least < 0.4 * now { found += 1; flaws.state = max(flaws.state, 1); flaws.notes.append("After \(Int(when / 60)) minutes in this world only \(Int(least / now * 100))% of the light of `back` is left. Something drifts away with `f.time` and never comes back.") }
}
func paste(_ rows: [[(String, CGImage)]], to url: URL, title: String) {
    let wide: CGFloat = 1840, gap: CGFloat = 6, bar: CGFloat = 20
    let heights = rows.map { r in (wide - gap * CGFloat(r.count + 1)) / r.reduce(CGFloat(0)) { $0 + CGFloat($1.1.width) / CGFloat($1.1.height) } }, all = heights.reduce(bar + 8) { $0 + $1 + bar + gap }
    let c = CGContext(data: nil, width: Int(wide), height: Int(all), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
    c.setFillColor(CGColor(gray: 0.13, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: wide, height: all)); c.interpolationQuality = .high
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    func write(_ t: String, _ x: CGFloat, _ y: CGFloat) { (t as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor(white: 0.85, alpha: 1)]) }
    write(title, gap, all - bar - 3); var y = all - bar - 8
    for (r, h) in zip(rows, heights) { var x = gap; y -= h; for (name, i) in r { let w = h * CGFloat(i.width) / CGFloat(i.height); c.draw(i, in: CGRect(x: x, y: y, width: w, height: h)); write(name, x + 2, y - bar + 2); x += w + gap }; y -= bar + gap }
    let d = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil)!; CGImageDestinationAddImage(d, c.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary); CGImageDestinationFinalize(d)
}

// MARK: - The table

func gather(_ id: String) -> Report {
    var r: Report = load(folder(id).appending(path: "result.json")) ?? Report(name: id, parts: Dictionary(uniqueKeysWithValues: titles.map { ($0, Verdict(state: 3, short: "–")) }))
    if let c: Cost = load(folder(id).appending(path: "cost.json")), r.parts["Flaws"]?.short != "doesn’t compile" { r.parts["Speed"] = verdict(c) } else { r.parts["Speed"] = Verdict(state: 3, short: "–") }
    return r
}
func table(_ ids: [String]) {
    let color = isatty(1) == 1, words = ["ok  ", "LOOK", "STOP", " –  "], paint = ["\u{1B}[32m", "\u{1B}[33m", "\u{1B}[31m", "\u{1B}[90m"]
    func pad(_ s: String, _ n: Int) -> String { s.count >= n ? String(s.prefix(n)) : s + String(repeating: " ", count: n - s.count) }
    let widths = [31, 31, 36, 22, 26]
    print("\n" + pad("", 15) + zip(titles, widths).map { pad($0, $1) }.joined())
    let all = ids.map { ($0, gather($0)) }
    for (_, r) in all { print(pad(r.name, 15) + zip(titles, widths).map { t, w in let v = r.parts[t]!; return (color ? paint[v.state] : "") + words[v.state] + (color ? "\u{1B}[0m" : "") + " " + pad(v.state == 3 && v.short == "–" ? "" : v.short, w - 5) }.joined()) }
    if (try? text(step)) != fingerprint() { print("\nCareful: bench/space.swift draws differently since this check was last brought in line with it.") }
    if let k: KitCost = load(scratch.appending(path: "kit.json")) {
        func p(_ n: String) -> String { k.parts[n].map(ms) ?? "–" }
        print("\nThe kit, for every world, in ms (floors: usual, then the two seconds after a drop): " + ["glass", "water", "dust", "grid"].map { "\($0) \(p($0)) → \(p($0 + " at the drop"))" }.joined(separator: ", ") + ", echoes \(p("echoes")), passage \(p("passage")), stage \(p("stage")).")
        if !k.missing.isEmpty { print(k.missing.joined(separator: ". ") + ".") }
        print("A phone needs about 10 times as long at best and up to 20 when it’s warm, so expect one step worse there. This is a guess from a Mac. Only a phone can tell.")
    }
    for (id, r) in all { let n = titles.flatMap { t in (r.parts[t]!.state == 3 ? [] : r.parts[t]!.notes).map { (t, $0) } }; if !n.isEmpty { print("\n\(r.name)" + (r.worst.isEmpty ? "" : ", worst second: \(r.worst)")); for (t, x) in n { print("  \(pad(t, 10)) \(x)") } }; if ids.count == 1 { print("\n  Pictures: \(folder(id).path)/sheet.jpg") } }
    print("""

        ok: fine.  LOOK: see for yourself.  STOP: over a limit, must change.
        Flashes: the most in one second in any 10° of view, and how much of the picture flashes at once. More than 3 is too many.
        Faces: how much of its light a face keeps, over three skins, and how far its colour moves (10 is easy to see).
        Speed: the slowest layer as a share of its limit · the whole picture in ms in its worst second and what a phone does with it · the same while two worlds run.
               full: everything, 60 a second.  thinner: fewer details and pixels.  half: 30 a second.  off: space is switched off.
        Stillness: how much still moves with Reduce Motion, and how much light is left in a silent song.

        """)
}

// MARK: - CHECKS.md

/// How often an artist was told that a world is over a limit. A new version that's still over counts as told again.
struct Told: Codable { var times = 0, key = "" }
/// Writes CHECKS.md: top.md by hand, then a block for every world, with what somebody saw in seen.md (“supernova: …”, one line each).
func notes(_ ids: [String]) throws {
    let ledger = here.appending(path: "told.json"), pictures = here.appending(path: "pictures"); var told: [String: Told] = load(ledger) ?? [:]
    try FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
    let seen = Dictionary(((try? text(here.appending(path: "seen.md"))) ?? "").components(separatedBy: "\n").compactMap { l -> (String, String)? in guard let c = l.firstIndex(of: ":"), !l.hasPrefix("#") else { return nil }; return (String(l[..<c]), l[l.index(after: c)...].trimmingCharacters(in: .whitespaces)) }, uniquingKeysWith: { $0 + " " + $1 })
    let all = ids.map { ($0, gather($0)) }, icons = ["ok", "LOOK", "**STOP**", "–"], rank = { (r: Report) in titles.map { r.parts[$0]!.state }.filter { $0 < 3 }.max() ?? 0 }
    var out = try text(here.appending(path: "top.md")) + "\n## All worlds, \(Date().formatted(.dateTime.day().month(.wide).hour().minute().locale(Locale(identifier: "en_GB"))))\n\n| World | " + titles.joined(separator: " | ") + " |\n| --- | --- | --- | --- | --- | --- |\n"
    for (id, r) in all { out += "| [\(r.name)](#\(id)) | " + titles.map { let v = r.parts[$0]!; return icons[v.state] + (v.state == 3 ? "" : " " + v.short) }.joined(separator: " | ") + " |\n" }
    let clean = all.filter { rank($0.1) == 0 }.map(\.1.name), lookOnly = all.filter { rank($0.1) == 1 }.map(\.1.name), stopped = all.filter { rank($0.1) == 2 }
    out += "\n## Readiness & STOP failures\n\n"
    out += "- **Clean & ready (\(clean.count)):** " + (clean.isEmpty ? "none" : clean.joined(separator: ", ")) + "\n"
    out += "- **LOOK only — no STOPs (\(lookOnly.count)):** " + (lookOnly.isEmpty ? "none" : lookOnly.joined(separator: ", ")) + "\n"
    out += "- **STOP — must fix (\(stopped.count)):** " + (stopped.isEmpty ? "none" : stopped.map { id, r in
        let cats = titles.filter { r.parts[$0]?.state == 2 }
        return "\(r.name) (\(cats.joined(separator: ", ")))"
    }.joined(separator: "; ")) + "\n"
    let stopNote: [String: (String) -> Bool] = [
        "Flashes": { $0.contains("three are allowed") },
        "Faces": {
            $0.contains("keeps only") || $0.contains("changes colour a lot")
            || ($0.contains("Haze over the face") && (Int($0.components(separatedBy: "only ").last?.components(separatedBy: "%").first ?? "99") ?? 99) < 45)
            || ($0.contains("times as bright") && (Double($0.components(separatedBy: "gets ").last?.components(separatedBy: " ").first ?? "0") ?? 0) > 2.2)
        },
        "Speed": { $0.contains("the limit is") || $0.contains("give up on space") },
        "Flaws": { $0.contains("Broken numbers") || $0.contains("black dots") || $0.contains("shimmers") || $0.contains("back where it was") || $0.contains("jumps between two frames") },
        "Stillness": { $0.contains("flashes with Reduce Motion") }
    ]
    for cat in titles {
        let hits = stopped.filter { $0.1.parts[cat]?.state == 2 }
        if !hits.isEmpty {
            out += "\n### STOP: \(cat) (\(hits.count))\n\n"
            for (id, r) in hits {
                let allNotes = r.parts[cat]!.notes
                let picked = allNotes.filter { stopNote[cat]?($0) ?? true }
                let detail = (picked.isEmpty ? allNotes : picked).joined(separator: " ")
                out += "- **[\(r.name)](#\(id))**: \(r.parts[cat]!.short) — \(detail.isEmpty ? r.parts[cat]!.short : detail)\n"
            }
        }
    }
    out += "\n## The fair cost\n\n" + costs(ids, markdown: true)
    if let k: KitCost = load(scratch.appending(path: "kit.json")) {
        out += "\nThe kit in ms, for every world: " + k.parts.sorted { $0.key < $1.key }.map { "\($0.key) \(ms($0.value))" }.joined(separator: ", ") + ".\n"
    }
    for (id, r) in all {
        let stops = rank(r) == 2; var t = told[id] ?? Told()
        if stops, t.key != r.key { t.times += 1; t.key = r.key }; if stops { told[id] = t }
        out += "\n<a id=\"\(id)\"></a>\n### \(r.name): \(["fine", "have a look", "over a limit"][rank(r)])\n\n"
        if let old = NSImage(contentsOf: folder(id).appending(path: "sheet.jpg"))?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let d = CGImageDestinationCreateWithURL(pictures.appending(path: id + ".jpg") as CFURL, "public.jpeg" as CFString, 1, nil)!; CGImageDestinationAddImage(d, old, [kCGImageDestinationLossyCompressionQuality: 0.6] as CFDictionary); CGImageDestinationFinalize(d)
            out += "![](bench/check/pictures/\(id).jpg)\n\n"
        }
        out += "\(r.at.formatted(date: .omitted, time: .shortened))" + (r.worst.isEmpty ? "" : " · worst second: \(r.worst)") + (stops ? " · told \(t.times == 1 ? "once" : t.times == 2 ? "twice" : "\(t.times) times")" : "") + "\n\n"
        for n in titles { for x in r.parts[n]!.state == 3 ? [] : r.parts[n]!.notes { out += "- \(icons[r.parts[n]!.state]) \(n): \(x)\n" } }
        if let x = seen[id] { out += "- Seen: \(x)\n" }
        if rank(r) == 0, seen[id] == nil { out += "- Nothing to do.\n" }
    }
    try out.write(to: root.appending(path: "CHECKS.md"), atomically: true, encoding: .utf8); save(told, ledger)
}

// MARK: - Go

/// Works through a list on a few threads. Each sets itself up once.
func side(_ names: [String], _ threads: Int, _ setUp: @escaping (Int) -> (String) -> Void) {
    let left = Left(names), all = (0..<min(threads, names.count)).map { n in
        let done = DispatchSemaphore(value: 0), t = Thread { let work = autoreleasepool { setUp(n) }; while let id = left.next() { autoreleasepool { work(id) } }; done.signal() }
        t.stackSize = 8 << 20; t.start(); return done
    }
    for t in all { t.wait() }
}
final class Left: @unchecked Sendable { private var names: [String]; private let lock = NSLock(); init(_ n: [String]) { names = n }; func next() -> String? { lock.withLock { names.isEmpty ? nil : names.removeFirst() } } }

let arguments = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("--") }
guard let mode = arguments.first else { print("check run|cost|table NAME…"); exit(1) }
let names = Array(arguments.dropFirst())
do {
    switch mode {
    case "run":
        // Compile everything calmly, then measure speed alone, then check worlds sequentially (1 at a time) so the Mac stays calm.
        let cast = Cast(try Kit())
        func stale<T>(_ id: String, _ file: String, _ key_: (T) -> String) -> Bool where T: Decodable { isAgain || (load(folder(id).appending(path: file)) as T?).map(key_) != key(id) }
        let slow = names.filter { stale($0, "cost.json") { (c: Cost) in c.key } }, rest = names.filter { stale($0, "result.json") { (r: Report) in r.key } }
        side(Set(slow + rest).sorted() + (rest.isEmpty ? [] : ["aurora", "velvet"]), 2) { _ in { _ = try? cast.role($0) } }
        if !slow.isEmpty { measure(slow, cast) }
        side(rest, 1) { _ in
            let stages = Stages(cast.tools)
            return { id in let k = key(id); var r = check(id, cast, stages); r.key = k; save(r, folder(id).appending(path: "result.json")) }
        }
    case "cost":
        let cast = Cast(try Kit()), slow = names.filter { isAgain || (load(folder($0).appending(path: "cost.json")) as Cost?)?.key != key($0) }
        side(slow, 2) { _ in { _ = try? cast.role($0) } }; measure(slow, cast); print(costs(names, markdown: false))
    case "self": try selfTest()
    case "step": try fingerprint().write(to: step, atomically: true, encoding: .utf8)
    case "table": table(names)
    case "notes": try notes(names)
    default: print("no mode called \(mode)"); exit(1)
    }
} catch { print("The kit doesn’t compile, so nothing could be checked: \((error as? Oops)?.text ?? "\(error)")"); exit(1) }
