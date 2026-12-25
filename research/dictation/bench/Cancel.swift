@preconcurrency import AVFoundation
import Foundation

enum MaiError: Error { case speechUnavailable(String) }

@main struct Cancel {
    static func main() async throws {
        for n in 0..<5 {
            let recognition = try await SpeechTranscription(hints: ["Juju", "Test"])
            let words = Task {
                var count = 0
                for await _ in recognition.updates { count += 1 }
                return count
            }
            if n > 0 {
                let file = try AVAudioFile(forReading: URL(fileURLWithPath: "work/open-000.wav"))
                let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024)!
                try file.read(into: buffer)
                recognition.append(buffer)
                if n == 4 { _ = await recognition.finish() } else { await recognition.cancel() }
                recognition.append(buffer)
            } else {
                let result = await recognition.finish()
                precondition(result.text.isEmpty)
            }
            print("Closed",n,"early events",await words.value)
        }
    }
}
