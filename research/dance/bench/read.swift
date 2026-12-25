// How quickly and how often DancerReader is right about a scripted dancer.
import Foundation
import simd

enum AgentState: Equatable, Sendable { case idle, playing, paused, listening, thinking, speaking }

func run(_ dancer: ScriptedDancer, fps: Double = 30, seed: UInt64 = 1) -> (cues: [DanceCue], log: [Dancer], effort: [Float]) {
    var effort = [Float]()
    var reader = DancerReader(), noise = SteadyNoise(seed), cues = [DanceCue](), log = [Dancer]()
    for i in 0..<Int(dancer.length * fps) {
        let t = Double(i) / fps
        cues += reader.read(MotionSample(time: t, bodies: dancer.pose(at: t, noise: &noise).map { [$0] } ?? [], aspect: dancer.aspect))
        log.append(reader.dancer)
        effort.append(reader.effort)
    }
    return (cues, log, effort)
}

if CommandLine.arguments.dropFirst().first == "energy" {
    for (name, height, distance, seated) in [("adult 2.6 m", Float(1.72), Float(2.6), false), ("child 2.6 m", 1.10, 2.6, false), ("tall 3.4 m", 1.95, 3.4, false), ("child 1.5 m", 1.1, 1.5, false), ("seated 1.4 m", 1.72, 1.4, true)] {
        var line = name.padding(toLength: 14, withPad: " ", startingAt: 0)
        for act in [ScriptedDancer.Act.stand, .nod, .groove, .party] {
            var d = ScriptedDancer(parts: [.init(act: act, seconds: 14)])
            (d.height, d.distance, d.isSeated) = (height, distance, seated)
            let result = run(d), log = result.log.dropFirst(150), effort = result.effort.dropFirst(150)
            let mean = log.map(\.energy).reduce(0, +) / Float(log.count)
            line += String(format: "  %@ %.2f…%.2f…%.2f (%.2f)", act.rawValue, log.map(\.energy).min()!, mean, log.map(\.energy).max()!, effort.reduce(0, +) / Float(effort.count))
        }
        print(line)
    }
} else if CommandLine.arguments.dropFirst().first == "alarms" {
    let parts: [(ScriptedDancer.Act, Double)] = [(.stand, 6), (.nod, 10), (.walk, 14), (.groove, 12), (.sitDown, 1.2), (.standUp, 1.2), (.party, 12), (.nod, 3.8)]
    for (height, distance) in [(Float(1.72), Float(2.6)), (1.1, 2.4), (1.95, 3.6)] {
        for seed in 1...4 {
            var d = ScriptedDancer(parts: parts.map { .init(act: $0.0, seconds: $0.1) }); (d.height, d.distance) = (height, distance)
            print(height, distance, run(d, seed: UInt64(seed * 31)).cues.map { c in
                var start = 0.0; let act = parts.first { start += $0.1; return c.time < start }!
                return String(format: "\(c.move) in \(act.0) +%.2f", c.time - (start - act.1)) }.joined(separator: ", "))
        }
    }
} else if CommandLine.arguments.dropFirst().first == "face" {
    // When exactly is a face covered, and what was Mai doing?
    let view = Float(CommandLine.arguments[2])!
    var d = ScriptedDancer(parts: [.init(act: .stand, seconds: 1.5), .init(act: .party, seconds: 4), .init(act: .walk, seconds: 8), .init(act: .squat, seconds: 1.6)]), noise = SteadyNoise(11), floor = DanceFloor(), seen = 0, last = 0
    (d.distance, d.height) = (2.0, 1.1)
    if CommandLine.arguments.count > 4 { (d.distance, d.height) = (Float(CommandLine.arguments[3])!, Float(CommandLine.arguments[4])!) } else if CommandLine.arguments.count > 3 { d = ScriptedDancer.show }
    floor.frame = DanceFrame(picture: 0.75, view: view); floor.isOn = true
    print("frame", floor.frame)
    for i in 0..<Int(d.length * 30) {
        let t = Double(i) / 30
        while Double(seen) / 30 <= t - 0.05 { let at = Double(seen) / 30; floor.see(MotionSample(time: at, bodies: d.pose(at: at, noise: &noise).map { [$0] } ?? [])); seen += 1 }
        floor.advance(to: t, levels: nil)
        if let cue = floor.partner.cue, cue.id != last { last = cue.id; let g = floor.spot, p = floor.dancer; print(String(format: "%5.2f", t), cue.reply, String(format: "to x %.2f floor %.2f size %.2f beside %@ covers %@ | head %.2f %.2f r %.2f centre %.2f width %.2f feet %@", g.x, g.floor, g.size, "\(g.isBeside(p))", "\(g.covers(p))", p.head.x, p.head.y, p.headSize, p.centre, p.width, "\(p.seesFeet)")) }
        let spot = floor.standing, p = floor.dancer, r = p.headSize * 0.7
        if t > 0.8, abs(spot.x - p.head.x) < spot.size * 0.56 + r, spot.floor + spot.size > p.head.y - r { print(String(format: "%5.2f covered: Mai x %.2f floor %.2f size %.2f top %.2f | head %.2f %.2f r %.2f centre %.2f feet %@ floor %.2f", t, spot.x, spot.floor, spot.size, spot.floor + spot.size, p.head.x, p.head.y, p.headSize, p.centre, "\(p.seesFeet)", p.floor)) }
    }
} else if CommandLine.arguments.dropFirst().first == "lag" {
    // How far Mai's body trails someone who sways, once the picture has reached the app after `pipe` seconds.
    for (act, name) in [(ScriptedDancer.Act.nod, "small sway"), (.groove, "step-touch"), (.party, "all out")] {
        var d = ScriptedDancer(parts: [.init(act: act, seconds: 16)]), noise = SteadyNoise(5), floor = DanceFloor(), rig = CompanionRig(), seen = 0
        d.beat = 1.9
        floor.frame = DanceFrame(picture: 0.75, view: 0.75); floor.isOn = true
        let pipe = 0.045
        var mine = [Float](), theirs = [Float]()
        for i in 0..<(16 * 120) {
            let t = Double(i) / 120
            while Double(seen) / 30 <= t - pipe { let at = Double(seen) / 30; floor.see(MotionSample(time: at, bodies: [d.pose(at: at, noise: &noise)!])); seen += 1 }
            floor.advance(to: t, levels: nil)
            var frame = CompanionFrame(); (frame.time, frame.isPlaying) = (t, true)
            var partner = floor.partner; (partner.energy, partner.cue) = (0, nil)  // Only what follows the person.
            frame.partner = partner
            mine.append(rig.step(frame, look: CompanionLook()).transform.columns.3.x); theirs.append(d.figure(at: t).x)
        }
        func match(_ lag: Int) -> Float { var a: Float = 0, b: Float = 0, c: Float = 0; for i in 600..<1900 { let x = mine[i], y = theirs[i - lag]; a += x * y; b += x * x; c += y * y }; return a / (b * c).squareRoot() }
        let best = (0..<60).max { match($0) < match($1) }!
        print(name, "Mai trails by \(Int(Double(best) / 0.12)) ms, of which \(Int(pipe * 1000)) ms camera and Vision. Likeness", match(best))
    }
} else if CommandLine.arguments.dropFirst().first == "pops" {
    let replies: [DancePartner.Reply] = [.jump, .spin, .clap, .wave, .low, .cheer, .dizzy, .greet, .invite, .hop, .step(.jump), .step(.somersault)]
    for character in CompanionLook.Character.allCases {
        var rig = CompanionRig(), partner = DancePartner(), last: CompanionScene?, found = [(Float, Float, Double, String)](), before = "", said = 0
        for i in 0..<(60 * 120) {
            var frame = CompanionFrame(); let time = Double(i) / 120
            (frame.time, frame.isPlaying, partner.beats, partner.tempo) = (time, true, time * 2, 2)
            (partner.energy, partner.sway, partner.crouch) = (0.5 + 0.5 * Float(sin(time * 0.7)), Float(sin(time * 3.1)), Float(max(0, sin(time * 1.3))))
            (partner.isFrozen, partner.isGone) = (Int(time) % 13 == 5, Int(time) % 29 == 17)
            let turn = Int(time / 0.37)
            if turn + 1 != said { before = "\(partner.cue?.reply as Any)"; said = turn + 1 }
            partner.cue = .init(id: turn + 1, reply: replies[(turn * 7 + turn / 12) % 12], side: turn.isMultiple(of: 2) ? 1 : -1)
            frame.partner = partner
            let scene = rig.step(frame, look: CompanionLook(character: character))
            if let last { found.append((1 - abs(simd_dot(simd_quatf(scene.transform).vector, simd_quatf(last.transform).vector)), simd_distance(scene.transform.columns.3, last.transform.columns.3), time, "\(before) -> \(partner.cue!.reply) +\(String(format: "%.3f", time - Double(turn) * 0.37)) frozen \(partner.isFrozen)")) }
            last = scene
        }
        for f in found.sorted(by: { $0.0 > $1.0 }).prefix(4) { print(character, "turn", f.0, f.2, f.3) }
        for f in found.sorted(by: { $0.1 > $1.1 }).prefix(4) { print(character, "shift", f.1, f.2, f.3) }
    }
} else if CommandLine.arguments.dropFirst().first == "sure" {
    // The same moves and the same minutes of ordinary dancing under twenty different patterns of noise.
    func parts(_ list: [(ScriptedDancer.Act, Double)]) -> [ScriptedDancer.Part] { list.map { ScriptedDancer.Part(act: $0.0, seconds: $0.1) } }
    let moves = parts([(.stand, 2), (.jump, 1.6), (.groove, 3), (.jump, 1.6), (.groove, 2), (.armsUp, 2.2), (.nod, 3), (.spin, 1.4), (.groove, 3),
                       (.squat, 2), (.nod, 3), (.claps, 3), (.stand, 1), (.wave, 2.6), (.stand, 1), (.hops, 3.6), (.party, 5), (.freeze, 1.5)])
    let ordinary = parts([(.stand, 6), (.nod, 10), (.walk, 14), (.groove, 12), (.sitDown, 1.2), (.standUp, 1.2), (.party, 12), (.nod, 3.8), (.squat, 1.6), (.nod, 3)])
    let people: [(Float, Float)] = [(1.72, 2.6), (1.15, 2.2), (1.92, 3.2), (1.6, 2.0)]
    var delays = [DanceMove: [Double]](), made = [DanceMove: Int](), alarms = [DanceMove: Int](), minutes = 0.0
    for seed in 1...20 {
        for (height, distance) in people {
            var d = ScriptedDancer(parts: moves)
            (d.height, d.distance) = (height, distance)
            let cues = run(d, seed: UInt64(seed * 97)).cues
            for t in d.truth {
                made[t.move, default: 0] += 1
                let match = cues.first { (c: DanceCue) -> Bool in c.move == t.move && c.time > t.time - 0.25 && c.time < t.time + 1.2 }
                if let match { delays[t.move, default: []].append((match.time - t.time) * 1000) }
            }
            d.parts = ordinary
            minutes += d.length / 60
            for c in run(d, seed: UInt64(seed * 31)).cues {
                let isLow = (42...43.6).contains(c.time) || (60.2...61.2).contains(c.time)
                if c.move != .squat || !isLow { alarms[c.move, default: 0] += 1 }
            }
        }
    }
    for move in DanceMove.allCases {
        let v = (delays[move] ?? []).sorted(), mean = v.reduce(0, +) / Double(v.count)
        print(move, "made", made[move] ?? 0, "found", v.count, String(format: "median %.0f, mean %.0f, 95 %% %.0f, worst %.0f ms", v[v.count / 2], mean, v[v.count * 95 / 100], v.last!))
    }
    print("false alarms", alarms, String(format: "in %.0f minutes", minutes))
} else if CommandLine.arguments.dropFirst().first == "leads" {
    // Everything somebody can lead with, by all kinds of people: how often it's found, how quickly, and as what.
    func watch(_ d: ScriptedDancer, seed: UInt64) -> [(time: Double, kind: DanceLead.Kind?, pace: Float)] {
        var reader = DancerReader(), noise = SteadyNoise(seed), all = [(time: Double, kind: DanceLead.Kind?, pace: Float)]()
        for i in 0..<Int(d.length * 30) {
            let t = Double(i) / 30
            _ = reader.read(MotionSample(time: t, bodies: d.pose(at: t, noise: &noise).map { [$0] } ?? [], aspect: d.aspect))
            all.append((t, reader.leads.lead?.kind, reader.leads.lead?.pace ?? 0))
        }
        return all
    }
    struct Person { var name: String, height: Float, distance: Float, seated = false, oneArm = false }
    let people = [Person(name: "adult", height: 1.72, distance: 2.6), Person(name: "child", height: 1.15, distance: 2.2), Person(name: "tall, far", height: 1.92, distance: 3.4),
                  Person(name: "close", height: 1.6, distance: 2.0), Person(name: "one arm", height: 1.7, distance: 2.5, oneArm: true), Person(name: "seated", height: 1.72, distance: 1.5, seated: true)]
    let only = CommandLine.arguments.dropFirst(2).first
    if only != "alarms" {
        for act in ScriptedDancer.Act.allCases where act.lead != nil && (only == nil || only == act.rawValue) {
            var line = act.rawValue.padding(toLength: 11, withPad: " ", startingAt: 0)
            for p in people {
                var found = 0, delay = 0.0, wrong = [String: Int](), kept: Float = 0, late = 0.0, pace: Float = 0
                for seed in 1...6 {
                    var d = ScriptedDancer(parts: [.init(act: .stand, seconds: 1), .init(act: .groove, seconds: 4), .init(act: act, seconds: 5), .init(act: .groove, seconds: 3)])
                    (d.height, d.distance, d.isSeated, d.hasOneArm) = (p.height, p.distance, p.seated, p.oneArm)
                    let log = watch(d, seed: UInt64(seed * 71)), during = log.filter { (5...10).contains($0.time) }
                    if let first = during.first(where: { $0.kind == act.lead }) {
                        found += 1; delay += first.time - 5
                        let rest = during.filter { $0.time > first.time }
                        kept += Float(rest.count { $0.kind == act.lead }) / Float(max(1, rest.count)); pace += rest.last?.pace ?? 0
                        late += (log.last { $0.kind == act.lead }?.time ?? 10) - 10
                    }
                    for k in Set(during.compactMap(\.kind)) where k != act.lead { wrong["\(k)", default: 0] += 1 }
                }
                let n = Double(max(1, found))
                line += String(format: " | %@ %d/6 %.1fs kept %.0f%% ends %+.1f pace %.1f%@", p.name, found, delay / n, kept / Float(n) * 100, late / n, pace / Float(n), wrong.isEmpty ? "" : " also " + wrong.map { "\($0.key) \($0.value)" }.joined(separator: " "))
            }
            print(line)
        }
    }
    // Ordinary dancing leads nothing, or hardly ever.
    let ordinary: [(ScriptedDancer.Act, Double)] = [(.stand, 6), (.nod, 10), (.walk, 14), (.groove, 12), (.sitDown, 1.2), (.standUp, 1.2), (.party, 12), (.nod, 3.8), (.squat, 1.6), (.nod, 3), (.jump, 1.6), (.groove, 3), (.wave, 2.4), (.stand, 1), (.claps, 4), (.armsUp, 2.4), (.party, 6), (.spin, 1.4), (.hops, 3.4), (.groove, 4), (.freeze, 2), (.leave, 1.5), (.away, 2), (.back, 1.5), (.groove, 3)]
    var alarms = [String: Int](), minutes = 0.0
    for seed in 1...20 { for p in people {
        var d = ScriptedDancer(parts: ordinary.map { .init(act: $0.0, seconds: $0.1) }); (d.height, d.distance, d.isSeated, d.hasOneArm) = (p.height, p.distance, p.seated, p.oneArm)
        d.beat = 1.6 + 0.08 * Double(seed % 11)
        minutes += d.length / 60
        var last: DanceLead.Kind?
        for entry in watch(d, seed: UInt64(seed * 31)) {
            if let k = entry.kind, k != last { var start = 0.0; let act = ordinary.first { start += $0.1; return entry.time < start }!; alarms["\(k) in \(act.0) (\(p.name))", default: 0] += 1 }
            last = entry.kind
        }
    } }
    print("false leads", alarms.values.reduce(0, +), String(format: "in %.0f minutes", minutes)); for a in alarms.sorted(by: { $0.value > $1.value }).prefix(24) { print("  ", a.value, a.key) }
    // What quick feet could be mistaken for, and only that.
    var mistaken = [String: Int](), tried = 0.0
    for act in [ScriptedDancer.Act.stepTouch, .starJumps, .march, .shuffle, .slide, .walk, .party, .hops, .claps, .kicks, .hips, .openTurn] { for seed in 1...10 { for p in people {
        var d = ScriptedDancer(parts: [.init(act: act, seconds: 10)]); (d.height, d.distance, d.isSeated, d.hasOneArm, d.beat) = (p.height, p.distance, p.seated, p.oneArm, 1.4 + 0.15 * Double(seed))
        tried += d.length / 60
        if watch(d, seed: UInt64(seed * 53)).contains(where: { $0.kind == .feet }) { mistaken["\(act) (\(p.name))", default: 0] += 1 }
    } } }
    print("taken for quick feet", mistaken.values.reduce(0, +), String(format: "times in %.0f minutes of things that look like it", tried), mistaken)
} else if CommandLine.arguments.dropFirst().first == "cost" {
    // What reading, deciding and dancing take on one core.
    let d = ScriptedDancer.leading, looks = Int(d.length * 30), frames = Int(d.length * 120)
    var noise = SteadyNoise(1)
    let samples = (0..<looks).map { MotionSample(time: Double($0) / 30, bodies: d.pose(at: Double($0) / 30, noise: &noise).map { [$0] } ?? []) }
    for bird in [false, true] {
        var floor = DanceFloor(isBird: bird), rig = CompanionRig(), seen = 0, looking = 0.0, dancing = [Double]()
        floor.isOn = true
        for i in 0..<frames {
            let t = Double(i) / 120
            while seen < looks, Double(seen) / 30 <= t { let a = CFAbsoluteTimeGetCurrent(); floor.see(samples[seen]); looking += CFAbsoluteTimeGetCurrent() - a; seen += 1 }
            let a = CFAbsoluteTimeGetCurrent()
            floor.advance(to: t, levels: SIMD3(0.5, 0.4, 0.3))
            var frame = CompanionFrame(); (frame.time, frame.isPlaying, frame.partner) = (t, true, floor.partner)
            _ = rig.step(frame, look: CompanionLook(character: bird ? .chirp : .stereo))
            dancing.append(CFAbsoluteTimeGetCurrent() - a)
        }
        dancing.sort()
        print(bird ? "chirp" : "stereo", String(format: "reading a picture %.0f µs, a frame of dancing %.0f µs, 99 %% under %.0f µs", looking / Double(looks) * 1e6, dancing[frames / 2] * 1e6, dancing[frames * 99 / 100] * 1e6))
    }
} else if CommandLine.arguments.dropFirst().first == "trace" {
    // What the reader sees while somebody does one thing. read trace <act>
    let d = ScriptedDancer(parts: [.init(act: .stand, seconds: 1), .init(act: .init(rawValue: CommandLine.arguments[2])!, seconds: 4)])
    var reader = DancerReader(), noise = SteadyNoise(1)
    for i in 0..<Int(d.length * 30) {
        let t = Double(i) / 30
        _ = reader.read(MotionSample(time: t, bodies: [d.pose(at: t, noise: &noise)!]))
        let b = reader.body, size = b.torso ?? 1
        func at(_ j: BodyPose.Joint) -> String { let p = (b.point(j) - b.point(.neck)) / size; return String(format: "%+.2f %+.2f", p.x, p.y) }
        if i % 3 == 0 { print(String(format: "%.2f twist %.2f crouch %.2f", t, reader.dancer.twist, reader.dancer.crouch), "head", at(.head), "root", at(.root), "wrist", at(.rightWrist), "elbow", at(.rightElbow), reader.leads.lead.map { "\($0.kind)" } ?? "-") }
    }
} else if CommandLine.arguments.dropFirst().first == "jumps" {
    for (height, distance) in [(Float(1.72), Float(2.6)), (1.15, 2.2), (1.92, 3.2), (1.6, 2.0)] {
        var d = ScriptedDancer(parts: [.init(act: .groove, seconds: 4), .init(act: .jump, seconds: 1.6), .init(act: .stand, seconds: 1), .init(act: .hops, seconds: 3.6), .init(act: .stand, seconds: 1)]); (d.height, d.distance) = (height, distance)
        let cues = run(d, seed: 3).cues.filter { $0.move == .jump }
        print(height, distance, d.truth.map { t in cues.first { abs($0.time - t.time) < 0.25 }.map { String(format: "%+.0f", ($0.time - t.time) * 1000) } ?? "missed" }.joined(separator: " "), "of", cues.count)
    }
} else if CommandLine.arguments.dropFirst().first == "export" {
    // Joints for the Blender mannequin, 30 a second. The first frame is a rest pose.
    func line(_ joints: [BodyPose.Joint: SIMD3<Float>], yaw: Float, nod: Float) -> String {
        let list = BodyPose.Joint.allCases.map { "\"\($0)\":[\(joints[$0]!.x),\(joints[$0]!.y),\(joints[$0]!.z)]" }
        return "{\"yaw\":\(yaw),\"nod\":\(nod)," + list.joined(separator: ",") + "}"
    }
    var d = ScriptedDancer.named(CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "show")
    if CommandLine.arguments.count > 2, CommandLine.arguments[2].contains(":") { d.parts = CommandLine.arguments[2].split(separator: ",").map { let p = $0.split(separator: ":"); return .init(act: .init(rawValue: String(p[0]))!, seconds: Double(p[1])!) } }
    let frames = (0..<Int(d.length * 30)).map { line(d.skeleton(at: Double($0) / 30), yaw: d.figure(at: Double($0) / 30).yaw, nod: d.figure(at: Double($0) / 30).nod) }
    print("{\"height\":\(d.height),\"distance\":\(d.distance),\"view\":\(d.view),\"frames\":[\n" + frames.joined(separator: ",\n") + "]}")
} else {
    let d = ScriptedDancer.show
    let cues = run(d).cues
    print("truth"); for t in d.truth { print(String(format: "  %6.2f", t.time), t.move) }
    print("cues"); for c in cues { print(String(format: "  %6.2f", c.time), c.move, String(format: "%.2f", c.strength)) }
}
