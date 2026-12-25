import Foundation
import Speech

@main struct Customize {
    static func main() async throws {
        let locale = Locale(identifier: "en_US")
        let data = SFCustomLanguageModelData(locale: locale, identifier: "local.music.test", version: "1")
        let hints = try String(contentsOfFile: "work/64.txt", encoding: .utf8).split(separator: "\n")
        for name in hints.dropFirst() {
            for frame in ["play", "something like", "a song by", "more by", "I said"] {
                data.insert(phraseCount: .init(phrase: "\(frame) \(name)", count: 8))
            }
        }
        let phones = SFCustomLanguageModelData.supportedPhonemes(locale: locale)
        for (word, pronunciation) in [("CHVRCHES", "tS @r tS I z"), ("Khruangbin", "k r u ng b I n"),
                                     ("Sade", "S A d e"), ("Kavinsky", "k @ v I n s k i")] {
            let unknown = pronunciation.split(separator: " ").filter { !phones.contains(String($0)) }
            guard unknown.isEmpty else { fatalError("Unsupported pronunciation") }
            data.insert(term: .init(grapheme: word, phonemes: [pronunciation]))
        }
        let training = URL(fileURLWithPath: "work/training.bin")
        try await data.export(to: training)
        let config = SFSpeechLanguageModel.Configuration(languageModel: URL(fileURLWithPath: "work/lm.bin"),
                                                          vocabulary: URL(fileURLWithPath: "work/vocab.bin"))
        do { try await SFSpeechLanguageModel.prepareCustomLanguageModel(for: training, configuration: config) } catch { print(error); exit(1) }
    }
}
