import AVFoundation
import Foundation
import UIKit

// MARK: - On-Device Apple Neural Voice

@MainActor
final class OnDeviceSystemVoice: NSObject, VoiceOutputEngine, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var activeUtteranceID: ObjectIdentifier?
    private var continuation: CheckedContinuation<Void, Never>?
    private var watchdogTask: Task<Void, Never>?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(
        _ text: String,
        onAmplitude: @escaping @Sendable (Float) -> Void
    ) async throws {
        await stopSpeaking()

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = bestLocalVoice()
        utterance.rate = 0.50
        utterance.pitchMultiplier = 0.98
        utterance.postUtteranceDelay = 0.08
        let utteranceID = ObjectIdentifier(utterance)
        self.activeUtteranceID = utteranceID

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            self.continuation = cont
            synthesizer.speak(utterance)

            let maxSeconds = max(6.0, Double(text.count) * 0.18)
            watchdogTask = Task { @MainActor in
                let started = Date()
                var phase: Double = 0
                while !Task.isCancelled && Date().timeIntervalSince(started) < maxSeconds {
                    if !self.synthesizer.isSpeaking && Date().timeIntervalSince(started) > 0.7 {
                        break
                    }
                    if UIApplication.shared.applicationState == .active {
                        phase += 0.34
                        let env = Float(0.32 + 0.38 * abs(sin(phase)) + 0.14 * sin(phase * 2.3))
                        onAmplitude(min(0.95, max(0.08, env)))
                        try? await Task.sleep(for: .milliseconds(48))
                    } else {
                        // Zero UI wakeups while locked; pure completion watchdog
                        try? await Task.sleep(for: .milliseconds(500))
                    }
                }
                onAmplitude(0)
                if self.activeUtteranceID == utteranceID, let cont = self.continuation {
                    self.continuation = nil
                    self.activeUtteranceID = nil
                    self.synthesizer.stopSpeaking(at: .immediate)
                    cont.resume()
                }
            }
        }
    }

    func stopSpeaking() async {
        watchdogTask?.cancel()
        watchdogTask = nil
        activeUtteranceID = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        if let cont = continuation {
            continuation = nil
            cont.resume()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let finishedID = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard self.activeUtteranceID == finishedID else { return }
            self.watchdogTask?.cancel()
            self.watchdogTask = nil
            self.activeUtteranceID = nil
            if let cont = self.continuation {
                self.continuation = nil
                cont.resume()
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let cancelledID = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard self.activeUtteranceID == cancelledID else { return }
            self.watchdogTask?.cancel()
            self.watchdogTask = nil
            self.activeUtteranceID = nil
            if let cont = self.continuation {
                self.continuation = nil
                cont.resume()
            }
        }
    }

    private func bestLocalVoice() -> AVSpeechSynthesisVoice? {
        let englishVoices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
        if let premium = englishVoices.first(where: { $0.quality == .premium }) { return premium }
        if let enhanced = englishVoices.first(where: { $0.quality == .enhanced }) { return enhanced }
        return AVSpeechSynthesisVoice(language: "en-US")
    }
}

// MARK: - Optional Cloud OpenAI Neural Voice (Uses Single API Key)

final class CloudOpenAIVoice: VoiceOutputEngine, @unchecked Sendable {
    private let apiKeyProvider: @Sendable () async -> String
    private let audioDirector: AudioDirector

    init(apiKeyProvider: @escaping @Sendable () async -> String, audioDirector: AudioDirector) {
        self.apiKeyProvider = apiKeyProvider
        self.audioDirector = audioDirector
    }

    func speak(
        _ text: String,
        onAmplitude: @escaping @Sendable (Float) -> Void
    ) async throws {
        let apiKey = await apiKeyProvider()
        guard !apiKey.isEmpty else {
            throw MaiError.missingConfiguration("Add an API key in Settings for cloud voice.")
        }

        let audioData: Data = try await BackgroundTaskGuard.run(named: "mai.tts.fetch") {
            var req = URLRequest(url: URL(string: "https://api.openai.com/v1/audio/speech")!)
            req.httpMethod = "POST"
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let body: [String: Any] = [
                "model": "gpt-4o-mini-tts",
                "voice": "ash",
                "input": text,
                "instructions": "Speak naturally like a calm, warm, tasteful personal music DJ. Effortless and unhurried."
            ]
            req.httpBody = try JSONSerialization.data(withJSONObject: body)

            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw MaiError.networkFailure("OpenAI TTS request failed.")
            }
            return data
        }

        try await audioDirector.playVoiceAudioData(audioData, onAmplitude: onAmplitude)
    }

    func stopSpeaking() async {
        await MainActor.run { audioDirector.stopVoiceAudio() }
    }
}
