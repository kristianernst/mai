import AVFoundation
import Foundation
import Speech

enum SpeechEvent: Sendable {
    /// The microphone is live. Anything said from here is heard.
    case ready
    case level(Float)
    case heard(String)
    /// The listener stopped talking.
    case ended
}

@MainActor
protocol SpeechInput: AnyObject {
    /// `endsOnSilence` is for a tap. While the listener holds Mai, only letting go ends the request.
    func start(hints: [String], endsOnSilence: Bool, onEvent: @escaping @MainActor (SpeechEvent) -> Void) async throws
    func finish() async -> String
    func cancel() async
}

/// Listens with the phone's microphone. The audio never leaves this device.
@MainActor
final class OnDeviceSpeechInput: SpeechInput {
    private let microphone = Microphone()
    private var transcription: SpeechTranscription?
    private var session: [Task<Void, Never>] = []
    private var turn = TurnDetector(at: 0)
    // A start that is still waiting on permission must not outlive a cancel.
    private var generation = 0
    private var previous: SpokenRequest.Correction?
    private var forget: Task<Void, Never>?

    func start(hints: [String], endsOnSilence: Bool,
               onEvent: @escaping @MainActor (SpeechEvent) -> Void) async throws {
        let current = generation + 1
        await cancel()
        guard generation == current else { throw CancellationError() }
        func check() throws { if Task.isCancelled || current != generation { throw CancellationError() } }

        guard await MicrophoneAccess.request() else {
            throw MaiError.speechUnavailable("Allow the microphone for Juju in Settings to talk.")
        }
        try check()
        let transcription = try await SpeechTranscription(hints: hints)
        guard current == generation, !Task.isCancelled else {
            await transcription.cancel()
            throw CancellationError()
        }
        self.transcription = transcription

        let (levels, level) = AsyncStream<Float>.makeStream(bufferingPolicy: .bufferingNewest(1))
        do {
            try await microphone.open(transcription: transcription, level: level, for: current)
            try check()
        } catch {
            // A newer request may already be using the microphone.
            if current == generation { await cancel() } else { await microphone.close(for: current) }
            throw error
        }

        turn = TurnDetector(at: ProcessInfo.processInfo.systemUptime, isHeld: !endsOnSilence)
        onEvent(.ready)
        let words = transcription.updates
        session = [
            Task { [weak self] in
                for await text in words {
                    guard let self, self.generation == current else { return }
                    turn.hear(text, at: ProcessInfo.processInfo.systemUptime)
                    onEvent(.heard(text))
                }
            },
            Task { [weak self] in
                for await value in levels {
                    guard let self, self.generation == current else { return }
                    turn.hear(level: value, at: ProcessInfo.processInfo.systemUptime)
                    onEvent(.level(value))
                }
            },
            Task { [weak self] in
                // Keep time apart from the audio. Connecting headphones can stop
                // the microphone without a word.
                while !Task.isCancelled {
                    guard let self, self.generation == current else { return }
                    if turn.isFinished(at: ProcessInfo.processInfo.systemUptime) { return onEvent(.ended) }
                    try? await Task.sleep(for: .milliseconds(40))
                }
            }
        ]
    }

    func finish() async -> String {
        generation += 1
        let current = generation
        let closing = transcription
        transcription = nil
        await stopMicrophone()
        guard let closing else { return "" }
        let prior = previous
        forget?.cancel()
        previous = nil
        let request = await closing.finish(previous: prior)
        guard generation == current, !Task.isCancelled else { return "" }
        if let change = request.correction { remember(change) }
        return request.text
    }

    /// The caller has already checked that the search still belongs to this voice turn.
    func confirm(_ text: String, query: String, results: [Track]) -> String? {
        guard previous == nil, transcription == nil else { return nil }
        let usable = results.prefix(5).filter { $0.provider.allowsLearning }
        guard let request = SpokenName.confirmed(text, query: query, artists: usable.map(\.leadArtist),
                                                 titles: usable.map(\.playerTitle)),
              let change = request.correction else { return nil }
        remember(change)
        return request.text
    }

    private func remember(_ change: SpokenRequest.Correction) {
        previous = change
        forget?.cancel()
        forget = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            if !Task.isCancelled { self?.previous = nil }
        }
    }

    func cancel() async {
        generation += 1
        let closing = transcription
        transcription = nil
        if closing != nil {
            forget?.cancel()
            previous = nil
        }
        await stopMicrophone()
        await closing?.cancel()
    }

    private func stopMicrophone() async {
        session.forEach { $0.cancel() }
        session = []
        await microphone.close()
    }
}

/// Starting and stopping audio hardware can take a quarter of a second. On the
/// main thread that would freeze Mai in the middle of stepping forward.
private actor Microphone {
    private var engine: AVAudioEngine?
    private var owner = 0

    func open(transcription: SpeechTranscription, level: AsyncStream<Float>.Continuation, for request: Int) throws {
        close()
        owner = request
        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            throw MaiError.speechUnavailable("Juju can’t find a microphone.")
        }
        MicrophoneTap.install(on: engine.inputNode, transcription: transcription, level: level)
        self.engine = engine
        engine.prepare()
        try engine.start()
    }

    func close(for request: Int) {
        if owner == request { close() }
    }

    func close() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }
}

/// Permission and audio callbacks run off the main actor.
private enum MicrophoneAccess {
    static func request() async -> Bool {
        let microphone = await withCheckedContinuation { done in
            AVAudioApplication.requestRecordPermission { done.resume(returning: $0) }
        }
        guard microphone else { return false }
        return await withCheckedContinuation { done in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
        }
    }
}

private enum MicrophoneTap {
    static func install(on node: AVAudioInputNode, transcription: SpeechTranscription,
                        level: AsyncStream<Float>.Continuation) {
        // Take whatever format the hardware uses. Naming one that no longer
        // matches, say after connecting AirPods, is a crash.
        node.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            transcription.append(buffer)
            level.yield(loudness(of: buffer))
        }
    }

    /// Map quiet speech through loud speech to 0–1 on a decibel scale. A linear
    /// scale barely moves for a normal voice at arm's length.
    static func loudness(of buffer: AVAudioPCMBuffer) -> Float {
        let count = Int(buffer.frameLength)
        guard count > 0 else { return 0 }
        var sum: Float = 0
        if let samples = buffer.floatChannelData?[0] {
            for i in 0..<count { sum += samples[i] * samples[i] }
        } else if let samples = buffer.int16ChannelData?[0] {
            for i in 0..<count { let value = Float(samples[i]) / 32768; sum += value * value }
        }
        let decibels = 10 * log10(max(sum / Float(count), 1e-9))
        return min(1, max(0, (decibels + 52) / 40))
    }
}
