import AVFoundation
import Foundation

struct Item: Decodable {
    let voice: String
    let text: String
    let id: String
    let rate: Int
}

@main struct Synthesize {
    static func main() async throws {
        let synth = AVSpeechSynthesizer()
        let voices = AVSpeechSynthesisVoice.speechVoices()
        for split in CommandLine.arguments.dropFirst() {
            let url = URL(fileURLWithPath: "work/\(split).json")
            let items = try JSONDecoder().decode([Item].self, from: Data(contentsOf: url))
            for item in items.sorted(by: { $0.voice < $1.voice }) where !item.voice.hasPrefix("es-") {
                let speech = AVSpeechUtterance(string: item.text)
                speech.voice = voices.first { $0.name == item.voice }!
                speech.rate = AVSpeechUtteranceDefaultSpeechRate + Float(item.rate - 175) / 550
                let samples = Capture()
                await withCheckedContinuation { done in
                    synth.write(speech) { buffer in
                        guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                        if pcm.frameLength > 0 {
                            samples.append(pcm)
                        } else {
                            done.resume()
                        }
                    }
                }
                try samples.data.write(to: URL(fileURLWithPath: "work/\(item.id).raw"))
            }
        }
    }

    // Callbacks are serialized for each utterance.
    final class Capture: @unchecked Sendable {
        var data = Data()
        func append(_ pcm: AVAudioPCMBuffer) {
            let n = Int(pcm.frameLength)
            if data.isEmpty {
                var rate = pcm.format.sampleRate
                withUnsafeBytes(of: &rate) { data.append(contentsOf: $0) }
            }
            if let p = pcm.floatChannelData {
                data.append(Data(bytes: p[0], count: 4*n))
            } else {
                let floats = UnsafeBufferPointer(start: pcm.int16ChannelData![0], count: n).map(Float.init)
                floats.withUnsafeBytes { data.append(contentsOf: $0) }
            }
        }
    }
}
