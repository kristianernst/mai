// What BeatClock makes of a real song, heard through the app's own PlaybackMeter.
// ffmpeg … -ac 2 -ar 48000 -f f32le - | beat <name> <known BPM>
import AVFoundation
import Foundation
import simd

let name = CommandLine.arguments[1], known = Double(CommandLine.arguments[2])!
let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: true)!
let meter = PlaybackMeter()
meter.prepare(format.streamDescription.pointee)
meter.isEnabled = true
let sound = FileHandle.standardInput.readDataToEndOfFile(), frames = sound.count / 8, chunk = 1024
guard frames > 48_000 * 20 else { exit(3) }  // No sound came through.
var dump = [String]()
var clock = BeatClock(), found: Double?, right = 0, total = 0, tempos = [Double]()
for i in 0..<(frames / chunk) {
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(chunk))!
    buffer.frameLength = AVAudioFrameCount(chunk)
    sound.withUnsafeBytes { buffer.floatChannelData![0].update(from: $0.bindMemory(to: Float.self).baseAddress! + i * chunk * 2, count: chunk * 2) }
    let at = Double(i * chunk) / 48_000
    meter.measure(UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList), frames: chunk, at: at)
    if let levels = meter.levels(at: at + 0.02) { clock.hear(levels, at: at); dump.append("\(at) \(levels.x) \(levels.y) \(levels.z)") }
    clock.advance(to: at)
    guard clock.leader == .song else { if at > 12 { total += 1 }; continue }
    found = found ?? at
    guard at > 12 else { continue }
    total += 1
    let ratio = clock.tempo * 60 / known
    tempos.append(clock.tempo * 60)
    if [0.5, 1, 2].contains(where: { abs(ratio - $0) < 0.025 * $0 }) { right += 1 }
}
let middle = tempos.sorted().dropFirst(tempos.count / 2).first ?? 0
print(String(format: "%@ known %.0f, heard %.1f, right %.0f %% of the time after 12 s, first sure after %.1f s", name.padding(toLength: 28, withPad: " ", startingAt: 0), known, middle, Double(right) / Double(max(1, total)) * 100, found ?? -1))
if let folder = ProcessInfo.processInfo.environment["LEVELS"] { try! (["\(known)"] + dump).joined(separator: "\n").write(toFile: folder + "/" + name.replacingOccurrences(of: " ", with: "-") + ".txt", atomically: true, encoding: .utf8) }
