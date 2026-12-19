import AVFoundation
import Foundation
import Speech

/// Nonisolated helpers so CoreAudio tap and TCC permission callbacks never inherit
/// `@MainActor` queue assertions under Swift 6.
private enum SpeechCallbackBridge {
    static func requestMicrophonePermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    static func requestSpeechPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    static func installAnalyzerTap(
        on inputNode: AVAudioInputNode,
        format: AVAudioFormat,
        continuation: AsyncStream<AnalyzerInput>.Continuation,
        onLevel: @escaping @Sendable (Float) -> Void
    ) {
        var frameCounter = 0
        inputNode.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in
            continuation.yield(AnalyzerInput(buffer: buffer))
            frameCounter &+= 1
            // Throttle UI amplitude hops (~12 Hz instead of 47 Hz)
            if frameCounter % 2 == 0 {
                onLevel(computeRMS(buffer: buffer))
            }
        }
    }

    static func computeRMS(buffer: AVAudioPCMBuffer) -> Float {
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return 0 }

        if let floatData = buffer.floatChannelData?[0] {
            var sum: Float = 0
            for i in 0..<frameCount {
                let s = floatData[i]
                sum += s * s
            }
            return min(1.0, max(0.0, sqrt(sum / Float(frameCount)) * 6.5))
        }

        // Int16 fallback (common on Bluetooth HFP voice routes)
        if let int16Data = buffer.int16ChannelData?[0] {
            var sum: Float = 0
            let scale: Float = 1.0 / Float(Int16.max)
            for i in 0..<frameCount {
                let s = Float(int16Data[i]) * scale
                sum += s * s
            }
            return min(1.0, max(0.0, sqrt(sum / Float(frameCount)) * 6.5))
        }

        return 0
    }
}

/// 100% On-Device Speech Input using Apple's iOS 26/27 `SpeechAnalyzer` + `SpeechTranscriber`.
/// Raw user voice audio never leaves the iPhone.
@MainActor
final class OnDeviceSpeechInput {
    private var audioEngine: AVAudioEngine?
    private var speechAnalyzer: SpeechAnalyzer?
    private var inputContinuation: AsyncStream<AnalyzerInput>.Continuation?
    private var transcriptTask: Task<Void, Never>?
    private var latestTranscript = ""

    func startListening(
        onLevel: @escaping @Sendable (Float) -> Void,
        onFinalUtterance: @escaping @MainActor (String) -> Void
    ) async throws {
        await cancelListening()
        latestTranscript = ""

        guard await SpeechCallbackBridge.requestMicrophonePermission() else {
            throw MaiError.speechUnavailable("Microphone permission is needed to talk to Mai.")
        }
        guard await SpeechCallbackBridge.requestSpeechPermission() else {
            throw MaiError.speechUnavailable("Speech recognition permission is needed.")
        }
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current) else {
            throw MaiError.speechUnavailable("On-device speech isn't available for this locale.")
        }

        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)

        // Ensure on-device model assets are installed if needed
        let installed = await SpeechTranscriber.installedLocales
        if !installed.contains(locale),
           let request = try? await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.speechAnalyzer = analyzer

        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        self.inputContinuation = continuation

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            throw MaiError.speechUnavailable("No active microphone input.")
        }

        SpeechCallbackBridge.installAnalyzerTap(
            on: inputNode,
            format: format,
            continuation: continuation,
            onLevel: onLevel
        )

        engine.prepare()
        try engine.start()
        self.audioEngine = engine

        try await analyzer.start(inputSequence: stream)

        transcriptTask = Task { @MainActor [weak self] in
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { continue }
                    self?.latestTranscript = text
                    if result.isFinal {
                        onFinalUtterance(text)
                    }
                }
            } catch {
                // Cancelled or finished
            }
        }
    }

    func stopListening() async -> String {
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil

        if let analyzer = speechAnalyzer {
            inputContinuation?.finish()
            try? await analyzer.finalizeAndFinishThroughEndOfInput()
            try? await Task.sleep(for: .milliseconds(120))
            transcriptTask?.cancel()
            transcriptTask = nil
            speechAnalyzer = nil
            inputContinuation = nil
        }

        return latestTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func cancelListening() async {
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil
        inputContinuation?.finish()
        inputContinuation = nil
        transcriptTask?.cancel()
        transcriptTask = nil
        speechAnalyzer = nil
        latestTranscript = ""
    }
}
