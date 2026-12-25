// Films Mai answering a scripted dancer, with the app's own reader, logic, rig and renderer.
// With LABELS it says what both of them do. With POSES it uses the joints Vision found.
// film <shaders> <out size WxH> <character> <from> <to> <act:seconds,…|show|lead> <room folder|-> [genre] [bpm] | ffmpeg …
import AppKit
import Foundation
import ImageIO
import Metal
import simd
import SwiftUI

enum AgentState: Equatable, Sendable { case idle, playing, paused, listening, thinking, speaking }

final class Offscreen {
    let renderer: CompanionRenderer, pixels: Int
    private let color, depth, target: any MTLTexture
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
    func image(_ scene: CompanionScene) -> CGImage {
        let p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = color
        p.colorAttachments[0].resolveTexture = target
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].storeAction = .multisampleResolve
        p.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        p.depthAttachment.texture = depth
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.clearDepth = 1
        let commands = renderer.queue.makeCommandBuffer()!
        renderer.encode(scene, pixels: Float(pixels), into: p, commands: commands)
        commands.commit()
        commands.waitUntilCompleted()
        var all = Data(count: pixels * pixels * 4)
        all.withUnsafeMutableBytes { target.getBytes($0.baseAddress!, bytesPerRow: pixels * 4, from: MTLRegionMake2D(0, 0, pixels, pixels), mipmapLevel: 0) }
        return CGImage(width: pixels, height: pixels, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pixels * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: CGDataProvider(data: all as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}

let a = CommandLine.arguments, root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MAI"]!)
let size = a[2].split(separator: "x").map { Int($0)! }, from = Double(a[4])!, to = Double(a[5])!
let device = MTLCreateSystemDefaultDevice()!
let renderer = try CompanionRenderer(device: device, library: device.makeLibrary(URL: URL(fileURLWithPath: a[1])),
                                     stereoURL: root.appending(path: "Mai/Resources/Companion/stereo.pack"), chirpURL: root.appending(path: "Mai/Resources/Companion/chirp.pack"))
var dancer = ScriptedDancer.named(a[6])
if a[6].contains(":") { dancer.parts = a[6].split(separator: ",").map { let p = $0.split(separator: ":"); return .init(act: .init(rawValue: String(p[0]))!, seconds: Double(p[1])!) } }
let room = a[7] == "-" ? nil : URL(fileURLWithPath: a[7]), genre = a.count > 8 ? CompanionGenre(style: a[8]) : .pop
if a.count > 9 { dancer.beat = Double(a[9])! / 60 }
let width = size[0], height = size[1], view = Float(width) / Float(height)
var floor = DanceFloor(isGentle: ProcessInfo.processInfo.environment["GENTLE"] != nil, isBird: a[3] == "chirp")
floor.frame = DanceFrame(picture: 0.75, view: view)
floor.isOn = true
let look = CompanionLook(character: .init(rawValue: a[3])!), motion = CompanionMotion()
var rig = CompanionRig(), noise = SteadyNoise(7), screens = [Int: Offscreen](), seen = -1
let pose = CompanionMotion.Pose(state: .playing, energy: 0.6, tint: Color(hue: 0.58, saturation: 0.5, brightness: 0.94))
let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
/// Joints that Vision found in the footage, instead of the ones the script knows.
let found: [Int: [BodyPose]]? = ProcessInfo.processInfo.environment["POSES"].map { path in
    let rows = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path))) as! [[String: Any]]
    return Dictionary(uniqueKeysWithValues: rows.map { row in
        (row["i"] as! Int, (row["bodies"] as! [[[Double]]]).map { joints in
            var pose = BodyPose()
            for (joint, p) in zip(BodyPose.Joint.allCases, joints) { pose[joint] = SIMD3(Float(p[0]), Float(p[1]), Float(p[2])) }
            return pose
        })
    })
}
let names: [ScriptedDancer.Act: String] = [.lasso: "an arm around overhead", .slide: "gliding sideways", .robot: "right-angled arms", .scratch: "a hand on a record", .armWave: "a wave through your arms",
                                         .hips: "only your hips", .kicks: "low kicks", .highKicks: "high kicks", .bow: "a bow", .openTurn: "turning with open arms", .headbang: "headbanging",
                                         .point: "pointing up, side to side", .sprinkler: "hand at your ear, arm out", .chicken: "flapping elbows",
                                         .feet: "quick feet, quiet body", .dive: "arms up and dive", .lean: "leaning back, arms out", .twerk: "hands on your knees, hips going", .twerkFacing: "hands on your knees, hips going"]
var trail = (move: "", time: -10.0)
/// Camera, Vision and one display frame, measured in HANDOVER.md.
let delay = 0.065
var last = 0
for i in 0..<Int(min(to, dancer.length) * 60) {
    let now = Double(i) / 60, sample = Int(((now - delay) * 30).rounded(.down))
    while seen < sample {
        seen += 1
        let t = Double(seen) / 30
        floor.see(MotionSample(time: t, bodies: found.map { $0[seen] ?? [] } ?? dancer.pose(at: t, noise: &noise).map { [$0] } ?? [], aspect: 0.75))
    }
    var bands: SIMD3<Float>?
    if a.count > 9 { let b = now * dancer.beat, x = Float(exp(-(b - b.rounded(.down)) * 6)); bands = SIMD3(0.25 + 0.6 * x, 0.4 + 0.2 * x, 0.35) }
    floor.advance(to: now, levels: bands)
    motion.advance(to: Date(timeIntervalSinceReferenceDate: now), pose: pose, sound: 0)
    var frame = CompanionFrame(motion, isDark: false, pose: pose)
    frame.genre = genre
    frame.partner = floor.partner
    let scene = rig.step(frame, look: look)
    if let cue = floor.partner.cue, cue.id != last { last = cue.id; trail = ("\(cue.reply)", now); FileHandle.standardError.write(Data(String(format: "%6.2f %@ %.2f\n", now, "\(cue.reply)", cue.strength).utf8)) }
    guard now >= from else { continue }
    let scale = CGFloat(height) / CGFloat(floor.frame.height), origin = CGPoint(x: CGFloat(-floor.frame.left) * scale, y: CGFloat(-floor.frame.bottom) * scale)
    context.setFillColor(CGColor(red: 0.9, green: 0.88, blue: 0.86, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    if let room, let source = CGImageSourceCreateWithURL(room.appending(path: String(format: "%05d.jpg", max(0, sample))) as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
        context.saveGState()
        context.translateBy(x: origin.x + 0.75 * scale, y: origin.y)
        context.scaleBy(x: -1, y: 1)
        context.draw(image, in: CGRect(x: 0, y: 0, width: 0.75 * scale, height: scale))
        context.restoreGState()
    } else {
        var quiet = dancer, none = SteadyNoise(1)
        (quiet.jitter, quiet.dropouts) = (0, 0)
        if let p = quiet.pose(at: max(0, now - 0.03), noise: &none) {
            context.setStrokeColor(CGColor(red: 0.2, green: 0.25, blue: 0.4, alpha: 1)); context.setLineWidth(scale * 0.02); context.setLineCap(.round)
            for (m, n) in [(BodyPose.Joint.neck, BodyPose.Joint.root), (.leftShoulder, .rightShoulder), (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist), (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist), (.leftHip, .rightHip), (.leftHip, .leftKnee), (.leftKnee, .leftAnkle), (.rightHip, .rightKnee), (.rightKnee, .rightAnkle)] {
                context.move(to: CGPoint(x: origin.x + CGFloat(p[m].x) * scale, y: origin.y + CGFloat(p[m].y) * scale))
                context.addLine(to: CGPoint(x: origin.x + CGFloat(p[n].x) * scale, y: origin.y + CGFloat(p[n].y) * scale)); context.strokePath()
            }
            context.setFillColor(CGColor(red: 0.2, green: 0.25, blue: 0.4, alpha: 1))
            context.fillEllipse(in: CGRect(x: origin.x + CGFloat(p[.head].x - 0.03) * scale, y: origin.y + CGFloat(p[.head].y - 0.03) * scale, width: 0.06 * scale, height: 0.07 * scale))
        }
    }
    if found != nil, ProcessInfo.processInfo.environment["LABELS"] == nil {
        for body in found?[sample] ?? [] {
            func spot(_ j: BodyPose.Joint) -> CGPoint { CGPoint(x: origin.x + CGFloat(body[j].x) * scale, y: origin.y + CGFloat(body[j].y) * scale) }
            context.setStrokeColor(CGColor(red: 0.35, green: 1, blue: 0.75, alpha: 0.95)); context.setLineWidth(scale * 0.006); context.setLineCap(.round)
            for (m, n) in [(BodyPose.Joint.head, BodyPose.Joint.neck), (.neck, .root), (.leftShoulder, .rightShoulder), (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist), (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist), (.leftHip, .rightHip), (.leftHip, .leftKnee), (.leftKnee, .leftAnkle), (.rightHip, .rightKnee), (.rightKnee, .rightAnkle)] where body.sees(m) && body.sees(n) {
                context.move(to: spot(m)); context.addLine(to: spot(n)); context.strokePath()
            }
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            for j in BodyPose.Joint.allCases where body.sees(j) { context.fillEllipse(in: CGRect(origin: spot(j), size: .zero).insetBy(dx: -scale * 0.007, dy: -scale * 0.007)) }
        }
        let bar = CGRect(x: 24, y: CGFloat(height) - 40, width: CGFloat(width) - 48, height: 12)
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.35)); context.addPath(CGPath(roundedRect: bar, cornerWidth: 6, cornerHeight: 6, transform: nil)); context.fillPath()
        context.setFillColor(CGColor(red: 0.35, green: 1, blue: 0.75, alpha: 1)); context.addPath(CGPath(roundedRect: CGRect(x: bar.minX, y: bar.minY, width: max(12, bar.width * CGFloat(floor.dancer.energy)), height: 12), cornerWidth: 6, cornerHeight: 6, transform: nil)); context.fillPath()
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        func write(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat) { (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: NSColor.white]) }
        write("your energy", 24, CGFloat(height) - 66, 17)
        let line = floor.partner.isGone ? "Juju is looking for you" : floor.partner.isFrozen ? "Juju: freeze" : now - trail.time < 1.1 ? "Juju: \(trail.move)" : ""
        write(line, 24, 22, 26)
        NSGraphicsContext.restoreGraphicsState()
    }
    if ProcessInfo.processInfo.environment["LABELS"] != nil {
        // What the person does on top, what Mai makes of it below.
        var past = 0.0
        let act = dancer.parts.first { past += $0.seconds; return now < past }?.act
        let doing = floor.partner.cue?.reply.step.map { $0.suited(bird: look.character == .chirp).name } ?? ""
        let isShowing = rig.moment != nil || now - trail.time < 4.2
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        func write(_ text: String, _ y: CGFloat) {
            let line = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: CGFloat(width) / 20, weight: .bold), .foregroundColor: NSColor.white])
            line.draw(at: CGPoint(x: (CGFloat(width) - line.size().width) / 2, y: y))
        }
        write(act.map { $0.lead == nil ? "You: dancing" : "You: \(names[$0] ?? $0.rawValue)" } ?? "", CGFloat(height) * 0.93)
        if isShowing, !doing.isEmpty { write(floor.partner.lead != nil ? "Juju follows: \(doing)" : "Juju: \(doing)", CGFloat(height) * 0.03) }
        NSGraphicsContext.restoreGraphicsState()
    }
    let spot = floor.standing, side = CGFloat(spot.size / DanceSpot.share) * scale
    let pixels = max(64, Int(side / 16) * 16)
    if screens[pixels] == nil { if screens.count > 6 { screens = [:] }; screens[pixels] = Offscreen(renderer, pixels: pixels) }
    let mai = screens[pixels]!.image(scene)
    context.draw(mai, in: CGRect(x: origin.x + CGFloat(spot.x) * scale - side / 2, y: origin.y + CGFloat(spot.floor) * scale - side * CGFloat(DanceSpot.feet), width: side, height: side))
    FileHandle.standardOutput.write(Data(bytes: context.data!, count: width * height * 4))
}
