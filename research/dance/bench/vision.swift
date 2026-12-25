// Runs the app's PoseEstimator and DancerReader over rendered frames on the Mac.
// Usage: vision <folder of jpgs> <poses.json> [fps] [routine]
import AppKit
import CoreVideo
import Foundation
import ImageIO
import simd

func picture(_ url: URL) -> CVPixelBuffer {
    let image = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil)!
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(nil, image.width, image.height, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
    CVPixelBufferLockBaseAddress(buffer!, [])
    let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer!), width: image.width, height: image.height, bitsPerComponent: 8,
                            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer!), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    CVPixelBufferUnlockBaseAddress(buffer!, [])
    return buffer!
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1]), fps = CommandLine.arguments.count > 3 ? Double(CommandLine.arguments[3])! : 30
let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "jpg" }.sorted { $0.path < $1.path }
// Pictures don't depend on each other, so look at three at a time. Movement does, so read it in order.
struct Look: Sendable { var index: Int, bodies: [BodyPose], aspect: Float, cost: Double }
/// With REPLAY it takes the joints from the last run, which only takes a second.
let old: [Look]? = ProcessInfo.processInfo.environment["REPLAY"] == nil ? nil : (try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))) as! [[String: Any]]).map { row in
    Look(index: row["i"] as! Int, bodies: (row["bodies"] as! [[[Double]]]).map { joints in
        var pose = BodyPose()
        for (joint, p) in zip(BodyPose.Joint.allCases, joints) { pose[joint] = SIMD3(Float(p[0]), Float(p[1]), Float(p[2])) }
        return pose
    }, aspect: 0.75, cost: 0)
}
let looks = if let old { old } else { try await withThrowingTaskGroup(of: [Look].self) { group in
    for worker in 0..<3 {
        group.addTask {
            let estimator = PoseEstimator()
            var mine = [Look]()
            for file in files[...].enumerated().filter({ $0.offset % 3 == worker }).map(\.element) {
                let frame = picture(file), began = CFAbsoluteTimeGetCurrent()
                let bodies = try await estimator.bodies(in: frame)
                mine.append(Look(index: Int(file.deletingPathExtension().lastPathComponent)!, bodies: bodies,
                                 aspect: Float(CVPixelBufferGetWidth(frame)) / Float(CVPixelBufferGetHeight(frame)), cost: CFAbsoluteTimeGetCurrent() - began))
            }
            return mine
        }
    }
    var all = [Look]()
    for try await part in group { all += part }
    return all.sorted { $0.index < $1.index }
} }
var led = [(time: Double, kind: DanceLead.Kind?)]()
var reader = DancerReader(), lines = [String](), cues = [DanceCue]()
var off = [BodyPose.Joint: [Float]](), shake = [Float](), before: BodyPose?
let routine = ScriptedDancer.named(CommandLine.arguments.count > 4 ? CommandLine.arguments[4] : "show")
var exact = routine, none = SteadyNoise(1)
(exact.jitter, exact.dropouts) = (0, 0)
for look in looks {
    let time = Double(look.index) / fps
    cues += reader.read(MotionSample(time: time, bodies: look.bodies, aspect: look.aspect))
    led.append((time, reader.leads.lead?.kind))
    if let seen = look.bodies.first, let real = exact.pose(at: time, noise: &none) {
        for joint in BodyPose.Joint.allCases where seen.sees(joint) && real.sees(joint) { off[joint, default: []].append(simd_distance(seen.point(joint), real.point(joint))) }
        if time < 4.8, let before { shake += BodyPose.Joint.allCases.filter { seen.sees($0) && before.sees($0) }.map { simd_distance(seen.point($0), before.point($0)) } }
        before = seen
    }
    let list = look.bodies.map { body in "[" + BodyPose.Joint.allCases.map { "[\(body[$0].x),\(body[$0].y),\(body[$0].z)]" }.joined(separator: ",") + "]" }, d = reader.dancer
    lines.append("{\"i\":\(look.index),\"energy\":\(d.energy),\"here\":\(d.isHere),\"sway\":\(d.sway),\"crouch\":\(d.crouch),\"bodies\":[\(list.joined(separator: ","))]}")
}
try ("[" + lines.joined(separator: ",\n") + "]").write(toFile: CommandLine.arguments[2], atomically: true, encoding: .utf8)
print(looks.count, "frames,", looks.filter(\.bodies.isEmpty).count, "without anybody")
print("off by, median in % of the picture's height:", BodyPose.Joint.allCases.compactMap { j in off[j].map { String(format: "\(j) %.1f", $0.sorted()[$0.count / 2] * 100) } }.joined(separator: ", "))
print(String(format: "shaking while standing still: %.2f %% per frame", shake.reduce(0, +) / Float(max(1, shake.count)) * 100))
let truth = routine.truth
for t in truth { let near = cues.filter { $0.move == t.move && abs($0.time - t.time) < 0.9 }.min { abs($0.time - t.time) < abs($1.time - t.time) }
    print(String(format: "%6.2f %@ %@", t.time, "\(t.move)".padding(toLength: 8, withPad: " ", startingAt: 0), near.map { String(format: "%+4.0f ms", ($0.time - t.time) * 1000) } ?? "missed")) }
let extra = cues.filter { c in !truth.contains { $0.move == c.move && abs($0.time - c.time) < 0.9 } }
print("extra:", extra.map { String(format: "%@ %.2f", "\($0.move)", $0.time) }.joined(separator: ", "))

// What somebody leads: found when, kept for how long, and what else it was taken for.
var began = 0.0
for part in routine.parts {
    let during = led.filter { $0.time >= began && $0.time < began + part.seconds }
    let first = during.first { $0.kind != nil && $0.kind == part.act.lead }, wrong = Set(during.compactMap(\.kind)).filter { $0 != part.act.lead }
    if part.act.lead != nil || !wrong.isEmpty {
        let kept = first.map { f in during.filter { $0.time >= f.time }.reduce(0) { $0 + ($1.kind == part.act.lead ? 1 : 0) } * 100 / during.count { $0.time >= f.time } }
        print(String(format: "%6.1f s ", began) + part.act.rawValue.padding(toLength: 11, withPad: " ", startingAt: 0), first.map { String(format: "after %.1f s, kept %d %%", $0.time - began, kept!) } ?? (part.act.lead == nil ? "" : "NOT FOUND"), wrong.isEmpty ? "" : "also \(wrong.map(\.rawValue))")
    }
    began += part.seconds
}
