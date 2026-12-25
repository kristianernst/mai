@preconcurrency import AVFoundation
import Foundation
import Speech

enum MaiError: Error { case speechUnavailable(String) }

@main struct Run {
    static func now() -> Double { ProcessInfo.processInfo.systemUptime }

    static func main() async throws {
        let args = CommandLine.arguments
        let split = args[1]
        let hints = try String(contentsOfFile: args[2], encoding: .utf8).split(separator: "\n").map(String.init)
        let paced = args.contains("paced")
        for i in Int(args[3])!..<Int(args[4])! {
            let id = String(format: "%@-%03d", split, i)
            let file = try AVAudioFile(forReading: URL(fileURLWithPath: "work/\(id).wav"))
            let length = Double(file.length) / file.processingFormat.sampleRate
            let start = now()
            let recognizer = try await SpeechTranscription(hints: hints)
            let ready = now()
            let updates = Task {
                var first: Double?
                for await text in recognizer.updates where !text.isEmpty && first == nil {
                    first = now() - ready
                }
                return first
            }
            while file.framePosition < file.length {
                let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 512)!
                try file.read(into: buffer)
                if paced {
                    let wait = ready + Double(file.framePosition) / file.processingFormat.sampleRate - now()
                    if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
                }
                recognizer.append(buffer)
            }
            let sent = now()
            #if CANDIDATE
            let text = await recognizer.finish().text
            #else
            let text = await recognizer.finish()
            #endif
            let end = now()
            let first = await updates.value ?? -1
            let stats = [length, ready-start, first, end-sent, end-ready-length+0.18].map { String(format: "%.4f", $0) }
            let record = ([id] + stats + [text]).joined(separator: "\t") + "\n"
            FileHandle.standardOutput.write(Data(record.utf8))
        }
    }
}
