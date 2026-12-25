import Foundation
import FluidAudio

@main struct Probe {
    static func now() -> Double { ProcessInfo.processInfo.systemUptime }

    static func main() async throws {
        let start = now()
        let root = URL(filePath: "work/r2/models", directoryHint: .isDirectory)
        let model = try AsrModels.loadLocal(from: root.appending(path: "tdt"), version: .v3, encoderPrecision: .int8V2)
        let asr = AsrManager(models: model)
        let ctc = try await CtcModels.loadDirect(from: root.appending(path: "ctc"))
        let words = try String(contentsOfFile: "work/r2/vocab.txt", encoding: .utf8).split(separator: "\n")
        let boost = try await VocabularyBoostingSession(
            vocabulary: .init(terms: words.map { CustomVocabularyTerm(text: String($0)) }),
            ctcModels: ctc, thresholds: .init(cbw: 0, minSimilarity: 0.70))
        FileHandle.standardError.write(Data("Ready in \(now()-start)s, \(boost.vocabulary.terms.count) terms\n".utf8))
        for id in CommandLine.arguments.dropFirst() {
            do {
                let game = Process()
                game.executableURL = URL(filePath: "/usr/bin/pgrep")
                game.arguments = ["-x", "LeagueofLegends"]
                game.standardOutput = FileHandle.nullDevice
                try game.run()
                game.waitUntilExit()
                guard game.terminationStatus == 1 else { exit(2) }
            }
            let data = try Data(contentsOf: URL(filePath: "work/r2/\(id).f32"))
            let samples = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            let t = now()
            var state = try TdtDecoderState(decoderLayers: model.version.decoderLayers)
            let raw = try await asr.transcribe(samples, decoderState: &state)
            let plain = now()-t
            let result = await boost.rescore(text: raw.text, tokenTimings: raw.tokenTimings ?? [], audioSamples: samples)
            let elapsed = now()-t
            let row = [id, String(plain), String(elapsed), String(result != nil), raw.text, result?.text ?? raw.text]
            FileHandle.standardOutput.write(Data((row.joined(separator: "\t")+"\n").utf8))
        }
    }
}
