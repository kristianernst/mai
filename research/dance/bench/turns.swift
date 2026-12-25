// Plays whole routines through the reader and the floor and lists what Mai does and when.
// turns [show|lead|seated|child|<act>] [stereo|chirp] [seconds] [frames a second]
import Foundation
import simd

enum AgentState: Equatable, Sendable { case idle, playing, paused, listening, thinking, speaking }

let a = CommandLine.arguments, name = a.count > 1 ? a[1] : "groove", bird = a.count > 2 && a[2] == "chirp", seconds = a.count > 3 ? Double(a[3])! : 90, fps = a.count > 4 ? Double(a[4])! : 60
var dancer = ScriptedDancer.named(name)
if dancer.parts.count == 2 { dancer.parts[1].seconds = seconds }
var floor = DanceFloor(isBird: bird), noise = SteadyNoise(3), seen = 0, last = 0, rig = CompanionRig(), moving = 0.0, frames = 0
floor.frame = DanceFrame(picture: 0.75, view: 0.5)
floor.isOn = true
var list = [(time: Double, what: String, act: String)](), before = CompanionStep?.none, repeats = 0, start = [Double]()
var clock = 0.0, led: DanceLead.Kind?
while clock < dancer.length {
    // A busy phone skips frames now and then.
    clock += 1 / fps * (Double.random(in: 0...1, using: &noise) < 0.05 ? 4 : 1)
    while Double(seen) / 30 <= clock - 0.05 {
        let at = Double(seen) / 30
        floor.see(MotionSample(time: at, bodies: dancer.pose(at: at, noise: &noise).map { [$0] } ?? []))
        seen += 1
    }
    floor.advance(to: clock, levels: nil)
    if ProcessInfo.processInfo.environment["LEADS"] != nil, floor.lead?.kind != led { led = floor.lead?.kind; print(String(format: "%6.1f s       lead", clock), led.map { "\($0)" } ?? "-", "frozen", floor.partner.isFrozen) }
    guard let cue = floor.partner.cue, cue.id != last else { continue }
    last = cue.id
    var past = 0.0
    let act = dancer.parts.first { past += $0.seconds; return clock < past }?.act.rawValue ?? ""
    if case .clap = cue.reply { continue }
    if let step = cue.reply.step {
        if step == before { repeats += 1 }
        before = step
        start.append(clock)
    }
    list.append((clock, cue.reply.isFollowing ? "FOLLOWS \(cue.reply.step!.rawValue)" : cue.reply.step?.rawValue ?? "(\(cue.reply))", act))
}
for item in list { print(String(format: "%6.1f s  ", item.time) + item.what.padding(toLength: 22, withPad: " ", startingAt: 0) + item.act) }
let gaps = zip(start, start.dropFirst()).map { $0.1 - $0.0 }
print(String(format: "%d moves, first after %.1f s, then every %.1f s (longest %.1f), %d repeats", start.count, start.first ?? 0, gaps.reduce(0, +) / Double(max(1, gaps.count)), gaps.max() ?? 0, repeats))
