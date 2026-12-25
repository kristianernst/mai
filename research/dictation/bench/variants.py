"""Instrument a disposable copy of the old class for open-set trials only."""
from pathlib import Path
s = Path("work/SpeechTranscription.swift").read_text()
s = s.replace("let dictation = DictationTranscriber(\n", """let mode = ProcessInfo.processInfo.environment["TRIAL"] ?? "en"
        var options: Set<DictationTranscriber.ContentHint> = [.shortForm]
        if mode == "far" { options.insert(.farField) }
        if mode == "custom" {
            options.insert(.customizedLanguage(modelConfiguration: .init(
                languageModel: URL(fileURLWithPath: "work/lm.bin"),
                vocabulary: URL(fileURLWithPath: "work/vocab.bin"))))
        }
        let dictation = DictationTranscriber(
""", 1)
s = s.replace("locale: locale, contentHints: [.shortForm]", 'locale: mode == "da" ? Locale(identifier: "da_DK") : locale, contentHints: options')
s = s.replace(".frequentFinalization], attributeOptions: []", ".frequentFinalization, .alternativeTranscriptions], attributeOptions: [.transcriptionConfidence]")
s = s.replace("if result.isFinal { settled", r'''if result.isFinal {
                        let more = result.alternatives.prefix(5).map { String($0.characters) }
                        let confidence = result.text.runs.compactMap { $0.transcriptionConfidence }
                        let line = "\(text) | \(more) | \(confidence)\n"
                        FileHandle.standardError.write(Data(line.utf8))
                    }
                    if result.isFinal { settled''')
Path("work/Variant.swift").write_text(s)
