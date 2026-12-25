"""Probe the alternative English engine only when it is already installed."""
from pathlib import Path
src = Path("work/SpeechTranscription.swift").read_text()
a=src.index("        let dictation =")
b=src.index("        guard let format", a)
src=src[:a]+'''        guard await SpeechTranscriber.installedLocales.contains(where: { $0.identifier == locale.identifier }) else {
            throw MaiError.speechUnavailable("Missing asset")
        }
        let dictation = SpeechTranscriber(locale: locale, transcriptionOptions: [],
            reportingOptions: [.volatileResults, .fastResults, .alternativeTranscriptions],
            attributeOptions: [.transcriptionConfidence])
'''+src[b:]
src=src.replace("try await analyzer.setContext(context)", "try? await analyzer.setContext(context)")
Path("work/General.swift").write_text(src)
