import AVFoundation
import Foundation
import Observation
import os
import Synchronization

/// Where Mai is in a spoken line, measured from the audio being heard.
struct SpeechProgress: Sendable {
    var level: Float = 0
    /// How much of the line has been spoken, from 0 to 1.
    var fraction: Double = 0
}

struct SpeechChunk: Sendable {
    let samples: [Float]
    let sampleRate: Double
}

// MARK: - Voices

/// A few voices from Phonon's catalogue. The names are Gradium's.
enum DJVoice: String, CaseIterable, Identifiable, Sendable {
    case juniper, easton, zoey, micah, maeve, hugh

    var id: String { rawValue }
    var name: String { rawValue.capitalized }
    var accent: String {
        switch self {
        case .juniper, .easton, .zoey, .micah: "American"
        case .maeve, .hugh: "British"
        }
    }
    var file: String {
        (accent == "British" ? "en_gb_" : "en_us_") + name
    }
}

/// Mai's natural voice, generated on this device.
@MainActor
@Observable
final class NeuralVoice {
    enum Status: Equatable { case idle, preparing, ready, unavailable }
    private(set) var status = Status.idle
    @ObservationIgnored private var engine: PhononEngine?
    @ObservationIgnored private var loading: Task<Void, Never>?
    private let pack: URL?

    init(pack: URL? = Bundle.main.url(forResource: "PhononVoice", withExtension: nil)) {
        self.pack = pack
    }

    /// Safe to call often. The first load after an install takes a while, so
    /// Mai speaks with the system voice until this one is ready.
    func prepare(_ voice: DJVoice) {
        guard loading == nil, status != .unavailable else { return }
        guard let pack else { status = .unavailable; return }
        if engine == nil { status = .preparing }
        loading = Task { [weak self, engine] in
            let ready = await Task.detached(priority: .utility) { () -> PhononEngine? in
                guard let engine = engine ?? (try? PhononEngine(pack: pack)) else { return nil }
                return (try? await engine.warmUp(voice: voice.file)) == nil ? nil : engine
            }.value
            guard let self else { return }
            self.engine = ready
            status = ready == nil ? .unavailable : .ready
            loading = nil
        }
    }

    /// Nil until the voice is ready.
    func speech(for text: String, voice: DJVoice) -> AsyncThrowingStream<SpeechChunk, Error>? {
        guard let engine else { return nil }
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await samples in engine.speak(text, voice: voice.file) {
                        continuation.yield(SpeechChunk(samples: samples, sampleRate: PhononEngine.sampleRate))
                    }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// Speaks on this device, with Apple's voice standing in when needed.
@MainActor
final class OnDeviceVoice: VoiceOutputEngine {
    let neural: NeuralVoice
    private let choice: @MainActor () -> DJVoice
    private let player = SpeechPlayer()
    // Creating Apple's synthesizer is slow, and usually nobody needs it.
    private lazy var system = AVSpeechSynthesizer()
    private var systemLine: SystemLine?
    #if DEBUG
    private let log = Logger(subsystem: "com.mai.agent", category: "Voice")
    @MainActor private final class FirstSound {
        private var seen = false
        nonisolated init() {}
        func isNew() -> Bool { defer { seen = true }; return !seen }
    }
    #endif

    init(neural: NeuralVoice, choice: @escaping @MainActor () -> DJVoice) {
        self.neural = neural
        self.choice = choice
    }

    func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws {
        #if DEBUG
        let asked = ContinuousClock.now
        let natural = neural.status == .ready
        let onProgress: @MainActor @Sendable (SpeechProgress) -> Void = { [log, first = FirstSound()] progress in
            if progress.level > 0, first.isNew() {
                log.notice("First sound after \(asked.duration(to: .now), privacy: .public), natural voice \(natural, privacy: .public)")
            }
            onProgress(progress)
        }
        #endif
        if let speech = neural.speech(for: text, voice: choice()) {
            do {
                try await player.play(speech, expecting: text, onProgress: onProgress)
                return
            } catch SpeechPlayer.Failure.silent {
                // Nothing was heard yet, so the line can still be spoken.
            }
        } else {
            neural.prepare(choice())
        }
        let utterance = AVSpeechUtterance(string: SpokenText.prepare(text).joined(separator: " "))
        utterance.voice = Self.systemVoice
        utterance.rate = 0.5
        let line = SystemLine()
        systemLine = line
        defer { if systemLine === line { systemLine = nil } }
        system.delegate = line
        system.write(utterance, toBufferCallback: line.collect)
        try await player.play(line.speech, expecting: text, onProgress: onProgress)
    }

    func stopSpeaking() async {
        player.stop()
        if systemLine != nil { system.stopSpeaking(at: .immediate) }
    }

    private static var systemVoice: AVSpeechSynthesisVoice? {
        let language = Locale.current.language.languageCode == .english ? AVSpeechSynthesisVoice.currentLanguageCode() : "en-US"
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") && !$0.voiceTraits.contains(.isNoveltyVoice) }
        return voices.filter { $0.quality != .default }
            .max { ($0.quality.rawValue, $0.language == language ? 1 : 0) < ($1.quality.rawValue, $1.language == language ? 1 : 0) }
            ?? AVSpeechSynthesisVoice(language: language)
    }
}

/// One line of Apple's voice, rendered to memory instead of the speaker. Both
/// voices then share a player, and Mai's movement follows the real sound.
///
/// Apple doesn't say how rendering ends. An empty buffer usually marks it, but
/// one can also turn up early or never. Trust the delegate, and failing that,
/// silence.
final class SystemLine: NSObject, AVSpeechSynthesizerDelegate, Sendable {
    let speech: AsyncThrowingStream<SpeechChunk, Error>
    private let output: AsyncThrowingStream<SpeechChunk, Error>.Continuation
    private let deadline: Mutex<ContinuousClock.Instant>
    private let gap: Duration

    /// Loading a voice takes a second or so. After that, sound arrives far
    /// faster than it plays.
    init(patience: Duration = .seconds(6), gap: Duration = .seconds(1.5)) {
        self.gap = gap
        (speech, output) = AsyncThrowingStream.makeStream()
        deadline = Mutex(.now + patience)
        super.init()
        let watch = Task { [weak self] in
            while let left = self?.deadline.withLock({ ContinuousClock.now.duration(to: $0) }), left > .zero {
                do { try await Task.sleep(for: left) } catch { return }
            }
            self?.output.finish()
        }
        output.onTermination = { _ in watch.cancel() }
    }

    @Sendable func collect(_ buffer: AVAudioBuffer) {
        guard let buffer = buffer as? AVAudioPCMBuffer, buffer.frameLength > 0 else { return }
        let count = Int(buffer.frameLength)
        let samples: [Float]
        if let data = buffer.floatChannelData?[0] {
            samples = Array(UnsafeBufferPointer(start: data, count: count))
        } else if let data = buffer.int16ChannelData?[0] {
            samples = UnsafeBufferPointer(start: data, count: count).map { Float($0) / 32768 }
        } else { return }
        deadline.withLock { $0 = .now + gap }
        output.yield(SpeechChunk(samples: samples, sampleRate: buffer.format.sampleRate))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { output.finish() }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { output.finish() }
}

// MARK: - Playback

/// Plays speech while it is still being generated and reports the loudness at
/// the playhead, so the picture and the sound can't drift apart.
@MainActor
final class SpeechPlayer {
    enum Failure: Error { case silent }

    private var speaker: Speaker?
    private var line = 0
    private static let step = 0.02

    /// The sound handed to the player so far.
    @MainActor
    private final class Take {
        var levels: [Float] = []
        var seconds = 0.0
        var isComplete = false

        /// When the last word fades. Voices often add a second of silence.
        var end: Double {
            let last = levels.lastIndex { $0 > 0.12 } ?? levels.count
            return min(seconds, Double(last + 1) * SpeechPlayer.step + 0.12)
        }
    }

    /// Returns when the line ends or `stop()` is called.
    func play(_ speech: AsyncThrowingStream<SpeechChunk, Error>, expecting text: String,
              onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws {
        stop()
        line += 1
        let current = line
        let take = Take()
        var rate = 0.0
        // Until the whole line exists, judge its length from the text.
        let estimate = max(0.8, Double(text.count) * 0.066)
        var meter: Task<Void, Never>?
        defer { meter?.cancel(); onProgress(SpeechProgress(level: 0, fraction: 1)) }

        do {
            for try await chunk in speech {
                guard current == line else { return }
                if speaker == nil {
                    rate = chunk.sampleRate
                    let opened = await Speaker.open(rate: rate)
                    guard current == line else { opened?.close(); return }
                    guard let opened else { throw Failure.silent }
                    speaker = opened
                }
                guard chunk.sampleRate == rate, let speaker, let buffer = Self.buffer(chunk) else { continue }
                take.levels += Self.levels(chunk.samples, rate: rate)
                take.seconds += Double(chunk.samples.count) / rate
                queue(buffer, on: speaker.node)
                // Two frames of headroom hide small hitches in generation.
                if take.seconds >= 0.15 { speaker.play() }
                if meter == nil {
                    meter = Task { [weak self] in
                        while !Task.isCancelled, let self, current == self.line {
                            let position = self.position
                            let index = Int(position / Self.step)
                            let length = take.isComplete ? take.end : max(estimate, take.seconds)
                            onProgress(SpeechProgress(level: take.levels.indices.contains(index) ? take.levels[index] : 0,
                                                      fraction: min(1, position / max(length, 0.1))))
                            try? await Task.sleep(for: .milliseconds(16))
                        }
                    }
                }
            }
        } catch {
            guard current == line else { return }
            if take.seconds == 0 { stop(); throw Failure.silent }
        }
        guard current == line else { return }
        guard take.seconds > 0, let speaker else { stop(); throw Failure.silent }
        take.isComplete = true
        speaker.play()

        // Watch the clock as well as the player. A route change can stop the
        // engine without ever reaching the end.
        let deadline = ContinuousClock.now.advanced(by: .seconds(max(0, take.end - position) + 1.5))
        while current == line, !Task.isCancelled, position < take.end, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(16))
        }
        if current == line { stop() }
    }

    func stop() {
        line += 1
        speaker?.close()
        speaker = nil
    }

    private var position: Double {
        guard let speaker, speaker.node.isPlaying, let time = speaker.node.lastRenderTime, time.isSampleTimeValid,
              let played = speaker.node.playerTime(forNodeTime: time) else { return 0 }
        return max(0, Double(played.sampleTime) / played.sampleRate - speaker.latency)
    }

    /// Outside an async function, scheduling returns at once instead of waiting
    /// for the sound to finish.
    private func queue(_ buffer: AVAudioPCMBuffer, on node: AVAudioPlayerNode) {
        node.scheduleBuffer(buffer, completionHandler: nil)
    }

    /// Lift the voice over the music and round off peaks instead of clipping.
    private static func buffer(_ chunk: SpeechChunk) -> AVAudioPCMBuffer? {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: chunk.sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(chunk.samples.count)),
              let target = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(chunk.samples.count)
        for (i, sample) in chunk.samples.enumerated() { target[i] = tanh(sample * 1.9) * 0.95 }
        return buffer
    }

    private static func levels(_ samples: [Float], rate: Double) -> [Float] {
        let window = max(1, Int(rate * step))
        return stride(from: 0, to: samples.count, by: window).map { start in
            let part = samples[start..<min(samples.count, start + window)]
            let power = part.reduce(0) { $0 + $1 * $1 } / Float(part.count)
            return min(1, max(0, (10 * log10(max(power, 1e-9)) + 46) / 32))
        }
    }
}

/// One line's audio output. Opening and closing it can block, so both happen
/// away from the main thread.
private final class Speaker: @unchecked Sendable {
    let node = AVAudioPlayerNode()
    /// Bluetooth plays well after the engine renders. Mai's mouth waits too.
    let latency: Double
    private let engine = AVAudioEngine()

    private init?(rate: Double) {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return nil }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.prepare()
        guard (try? engine.start()) != nil else { return nil }
        latency = AVAudioSession.sharedInstance().outputLatency
    }

    /// Playing on a stopped engine is a crash Swift can't catch, and a change of
    /// headphones can stop the engine at any time.
    func play() {
        guard !node.isPlaying, engine.isRunning || (try? engine.start()) != nil else { return }
        node.play()
    }

    static func open(rate: Double) async -> Speaker? {
        await Task.detached(priority: .userInitiated) { Speaker(rate: rate) }.value
    }

    /// Fade for a moment so an interruption doesn't click.
    func close() {
        Task.detached(priority: .userInitiated) { [self] in
            for step in stride(from: Float(0.8), through: 0, by: -0.2) {
                engine.mainMixerNode.outputVolume = step
                try? await Task.sleep(for: .milliseconds(10))
            }
            node.stop()
            engine.stop()
        }
    }
}

// MARK: - Optional cloud voice

final class CloudOpenAIVoice: VoiceOutputEngine, @unchecked Sendable {
    private let apiKeyProvider: @Sendable () async -> String
    private let audioDirector: AudioDirector

    init(apiKeyProvider: @escaping @Sendable () async -> String, audioDirector: AudioDirector) {
        self.apiKeyProvider = apiKeyProvider
        self.audioDirector = audioDirector
    }

    func speak(_ text: String, onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void) async throws {
        let apiKey = await apiKeyProvider()
        guard !apiKey.isEmpty else {
            throw MaiError.missingConfiguration("Add an OpenAI key in Profile, under Privacy.")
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

        try await audioDirector.playVoiceAudioData(audioData, onProgress: onProgress)
    }

    func stopSpeaking() async {
        await MainActor.run { audioDirector.stopVoiceAudio() }
    }
}
