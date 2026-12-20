import AVFoundation
import Foundation
import MediaPlayer
import UIKit
import os

// MARK: - Single-Use Background Task Guard

@MainActor
enum BackgroundTaskGuard {
    @MainActor
    final class Ticket {
        private var identifier: UIBackgroundTaskIdentifier = .invalid

        init(name: String, onExpiration: (@MainActor () -> Void)? = nil) {
            identifier = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
                Task { @MainActor [weak self] in
                    onExpiration?()
                    self?.end()
                }
            }
        }

        func end() {
            guard identifier != .invalid else { return }
            let id = identifier
            identifier = .invalid
            UIApplication.shared.endBackgroundTask(id)
        }

        deinit {
            let id = identifier
            if id != .invalid {
                Task { @MainActor in UIApplication.shared.endBackgroundTask(id) }
            }
        }
    }

    static func run<T>(
        named name: String,
        onExpiration: (@MainActor () -> Void)? = nil,
        operation: @MainActor () async throws -> T
    ) async rethrows -> T {
        let ticket = Ticket(name: name, onExpiration: onExpiration)
        defer { ticket.end() }
        return try await operation()
    }
}

struct QueuedStreamItem: Sendable {
    let trackID: String
    let url: URL
    let headers: [String: String]
}

#if DEBUG
private final class AmbientSynthParameters: Sendable {
    struct Values: Sendable {
        var targetGain: Float = 0.0
        var baseFreq: Float = 174.61
        var warmth: Float = 0.35
    }

    private let lock = OSAllocatedUnfairLock(initialState: Values())

    func update(targetGain: Float? = nil, baseFreq: Float? = nil, warmth: Float? = nil) {
        lock.withLock { values in
            if let targetGain { values.targetGain = targetGain }
            if let baseFreq { values.baseFreq = baseFreq }
            if let warmth { values.warmth = warmth }
        }
    }

    func read() -> Values {
        lock.withLock { $0 }
    }
}
#endif

/// Owns iOS background audio sessions, gapless `AVQueuePlayer` streaming, Spotify Connect
/// inaudible keep-alive, Lock Screen Now Playing artwork/scrubbing, remote commands,
/// and interruption / route-change / media-reset recovery.
@MainActor
final class AudioDirector: NSObject {
    // Gapless YouTube Music stream queue
    private var streamPlayer: AVQueuePlayer?
    private var localPlaybackToken: UInt64 = 0
    private var itemTrackIDs = NSMapTable<AVPlayerItem, NSString>.weakToStrongObjects()
    private var timeControlObserver: NSKeyValueObservation?
    private var currentItemObserver: NSKeyValueObservation?
    private var currentItemStatusObserver: NSKeyValueObservation?
    private var itemEndObserver: Any?
    private var itemFailObserver: Any?

    // Voice TTS audio playback
    private var voicePlayer: AVAudioPlayer?
    private var voiceDelegate: VoicePlayerDelegate?
    private var voiceContinuation: CheckedContinuation<Void, Error>?

    // Inaudible 8kHz keep-alive player (strictly active while Spotify DJ session is playing)
    private var keepAlivePlayer: AVAudioPlayer?
    private var externalKeepAliveDesired = false

    // Session & system observers
    private var interruptionObserver: Any?
    private var routeChangeObserver: Any?
    private var mediaResetObserver: Any?
    private var engineConfigObserver: Any?
    private var remoteCommandTargets: [(MPRemoteCommand, Any)] = []
    private var wasPlayingBeforeInterruption = false

    // Lock Screen artwork cache
    private var cachedArtwork: (trackID: String, url: URL?, artwork: MPMediaItemArtwork)?
    private var artworkFetchTask: Task<Void, Never>?

    #if DEBUG
    private var synthEngine: AVAudioEngine?
    private var synthSourceNode: AVAudioSourceNode?
    private let synthParams = AmbientSynthParameters()
    private var synthIsActive = false
    #endif

    private(set) var isDucking = false
    private(set) var isAppActive = true

    var onStreamItemAutoAdvanced: (@MainActor (_ finishedTrackID: String?, _ nowPlayingTrackID: String) -> Void)?
    var onStreamQueueExhausted: (@MainActor (_ finishedTrackID: String?) -> Void)?
    var onStreamTrackFailed: (@MainActor (String) -> Void)?
    var onPlaybackRateOrStallChanged: (@MainActor () -> Void)?
    var onArtworkImageLoaded: (@MainActor (_ trackID: String, _ image: UIImage) -> Void)?
    var shouldResumeAfterInterruption: (@MainActor () -> Bool)?

    var onRemotePlay: (@MainActor () -> Void)?
    var onRemotePause: (@MainActor () -> Void)?
    var onRemoteTogglePlayPause: (@MainActor () -> Void)?
    var onRemoteNext: (@MainActor () -> Void)?
    var onRemotePrevious: (@MainActor () -> Void)?
    var onRemoteSeek: (@MainActor (Double) -> Void)?

    override init() {
        super.init()
        configureRemoteCommands()
        observeSystemAudioEvents()
    }

    func setAppActive(_ active: Bool) {
        isAppActive = active
    }

    // MARK: - Audio Session Lifecycle (Off-Main-Thread Serial Queue — Zero UI Hang Risk)

    private nonisolated static let audioSessionQueue = DispatchQueue(label: "com.mai.audio.session", qos: .userInitiated)

    private nonisolated static func runSessionOp(
        _ work: @escaping @Sendable () -> Void,
        completion: (@MainActor () -> Void)? = nil
    ) {
        audioSessionQueue.async {
            work()
            if let completion {
                Task { @MainActor in completion() }
            }
        }
    }

    private nonisolated static func performSessionOp(_ work: @escaping @Sendable () -> Void) async {
        await withCheckedContinuation { cont in
            audioSessionQueue.async {
                work()
                cont.resume()
            }
        }
    }

    func configureSessionForPlayback(
        duckOthers: Bool = false,
        mixWithOthers: Bool = false,
        onReady: (@MainActor () -> Void)? = nil
    ) {
        Self.runSessionOp({
            let session = AVAudioSession.sharedInstance()
            var options: AVAudioSession.CategoryOptions = [.allowBluetoothA2DP, .allowAirPlay]
            if mixWithOthers || duckOthers {
                options.insert(.mixWithOthers)
            }
            if duckOthers {
                options.insert(.duckOthers)
            }
            do {
                try session.setCategory(.playback, mode: .default, options: options)
                try session.setActive(true)
            } catch {
                var fallback: AVAudioSession.CategoryOptions = []
                if mixWithOthers || duckOthers { fallback.insert(.mixWithOthers) }
                if duckOthers { fallback.insert(.duckOthers) }
                try? session.setCategory(.playback, mode: .default, options: fallback)
                try? session.setActive(true)
            }
        }, completion: onReady)
    }

    func configureSessionForListening() async {
        await Self.performSessionOp {
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(
                    .playAndRecord,
                    mode: .voiceChat,
                    options: [.defaultToSpeaker, .allowBluetoothHFP, .duckOthers]
                )
                try session.setActive(true)
            } catch {
                try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .duckOthers])
                try? session.setActive(true)
            }
        }
    }

    func restoreSessionAfterListening(forExternalApp: Bool) {
        isDucking = false
        if forExternalApp {
            unduckExternalAppAndRestoreKeepAlive()
        } else {
            configureSessionForPlayback(duckOthers: false, mixWithOthers: false)
            streamPlayer?.volume = 1.0
            #if DEBUG
            if synthIsActive {
                synthParams.update(targetGain: 0.24)
            }
            #endif
        }
    }

    func setDucking(_ ducked: Bool, forExternalApp: Bool) {
        isDucking = ducked
        if forExternalApp {
            if ducked {
                configureSessionForPlayback(duckOthers: true, mixWithOthers: true)
            } else {
                unduckExternalAppAndRestoreKeepAlive()
            }
        } else {
            streamPlayer?.volume = ducked ? 0.18 : 1.0
            #if DEBUG
            if synthIsActive {
                synthParams.update(targetGain: ducked ? 0.07 : 0.24)
            }
            #endif
        }
    }

    // MARK: - Spotify Connect Background Keep-Alive (0% Idle Drain When Paused)

    func setExternalKeepAlive(active: Bool) {
        externalKeepAliveDesired = active
        if active {
            stopAllLocalPlayback()
            if keepAlivePlayer == nil, let player = try? AVAudioPlayer(data: Self.silentKeepAliveWAV) {
                player.numberOfLoops = -1
                player.volume = 0.01 // -130 dBFS effective output; keeps session warm in mediaserverd
                player.prepareToPlay()
                keepAlivePlayer = player
            }
            configureSessionForPlayback(duckOthers: isDucking, mixWithOthers: true) { [weak self] in
                guard let self, self.externalKeepAliveDesired else { return }
                if self.keepAlivePlayer?.isPlaying == false {
                    self.keepAlivePlayer?.play()
                }
            }
        } else {
            keepAlivePlayer?.stop()
            keepAlivePlayer = nil
            if !isLocalPlaying && voicePlayer == nil {
                Self.runSessionOp {
                    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                }
            }
        }
    }

    private func unduckExternalAppAndRestoreKeepAlive() {
        keepAlivePlayer?.pause()
        Self.runSessionOp({
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }, completion: { [weak self] in
            guard let self, self.externalKeepAliveDesired else { return }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(45))
                guard let self, self.externalKeepAliveDesired, !self.isDucking else { return }
                if self.keepAlivePlayer == nil, let player = try? AVAudioPlayer(data: Self.silentKeepAliveWAV) {
                    player.numberOfLoops = -1
                    player.volume = 0.01
                    player.prepareToPlay()
                    self.keepAlivePlayer = player
                }
                self.configureSessionForPlayback(duckOthers: false, mixWithOthers: true) { [weak self] in
                    guard let self, self.externalKeepAliveDesired, !self.isDucking else { return }
                    self.keepAlivePlayer?.play()
                }
            }
        })
    }

    private static let silentKeepAliveWAV: Data = {
        let sampleRate: UInt32 = 8000
        let sampleCount: UInt32 = 16000 // 2.0s mono 16-bit PCM
        let dataBytes = sampleCount * 2
        var data = Data(capacity: Int(44 + dataBytes))
        func appendLE<T: FixedWidthInteger>(_ value: T) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        appendLE(UInt32(36 + dataBytes))
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        appendLE(UInt32(16))
        appendLE(UInt16(1))           // PCM
        appendLE(UInt16(1))           // Mono
        appendLE(sampleRate)
        appendLE(sampleRate * 2)      // Byte rate
        appendLE(UInt16(2))           // Block align
        appendLE(UInt16(16))          // Bits per sample
        data.append(contentsOf: "data".utf8)
        appendLE(dataBytes)
        for i in 0..<sampleCount {
            let sample: Int16 = (i & 1 == 0) ? 1 : -1 // -90.3 dBFS dither prevents zero-strip
            appendLE(sample)
        }
        return data
    }()

    // MARK: - Gapless AVQueuePlayer Streaming (YouTube Music)

    func playStreamQueue(_ items: [QueuedStreamItem]) {
        guard !items.isEmpty else { return }
        #if DEBUG
        stopSynth()
        #endif
        setExternalKeepAlive(active: false)
        localPlaybackToken &+= 1
        let token = localPlaybackToken

        let playerItems = items.map(makePlayerItem)
        if let existing = streamPlayer {
            existing.removeAllItems()
            for item in playerItems {
                if existing.canInsert(item, after: nil) {
                    existing.insert(item, after: nil)
                }
            }
        } else {
            let player = AVQueuePlayer(items: playerItems)
            player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
            player.automaticallyWaitsToMinimizeStalling = true
            self.streamPlayer = player
            attachStreamObservers(to: player)
        }

        streamPlayer?.volume = isDucking ? 0.18 : 1.0
        configureSessionForPlayback(duckOthers: false, mixWithOthers: false) { [weak self] in
            guard let self, self.localPlaybackToken == token else { return }
            self.streamPlayer?.play()
        }
    }

    func enqueueStreamItem(_ item: QueuedStreamItem) {
        guard let player = streamPlayer else { return }
        let avItem = makePlayerItem(item)
        if player.canInsert(avItem, after: nil) {
            player.insert(avItem, after: nil)
        }
    }

    /// Advances instantly to a pre-buffered next track in `AVQueuePlayer` if it matches `trackID`.
    func advanceToQueuedItemIfMatching(trackID: String) -> Bool {
        guard let player = streamPlayer,
              let nextItem = player.items().dropFirst().first,
              let nextID = itemTrackIDs.object(forKey: nextItem) as String?,
              nextID == trackID else {
            return false
        }
        player.advanceToNextItem()
        player.play()
        return true
    }

    /// Removes a specific upcoming track from `AVQueuePlayer` without disturbing the playing item.
    func removeQueuedItem(trackID: String) {
        guard let player = streamPlayer else { return }
        for item in player.items().dropFirst() {
            if let id = itemTrackIDs.object(forKey: item) as String?, id == trackID {
                player.remove(item)
            }
        }
    }

    /// Replaces all queued upcoming items behind the currently playing item without interrupting audio.
    func replaceUpcomingStreamItems(_ items: [QueuedStreamItem]) {
        guard let player = streamPlayer, player.currentItem != nil else { return }
        for stale in player.items().dropFirst() {
            player.remove(stale)
        }
        for queued in items {
            let avItem = makePlayerItem(queued)
            if player.canInsert(avItem, after: nil) {
                player.insert(avItem, after: nil)
            }
        }
    }

    func seekStream(to seconds: Double) {
        guard let player = streamPlayer, player.currentItem != nil else { return }
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func pauseStream() {
        localPlaybackToken &+= 1
        streamPlayer?.pause()
        #if DEBUG
        pauseSynth()
        #endif
    }

    func resumeStream() {
        localPlaybackToken &+= 1
        let token = localPlaybackToken
        configureSessionForPlayback(duckOthers: false, mixWithOthers: false) { [weak self] in
            guard let self, self.localPlaybackToken == token else { return }
            if self.streamPlayer?.currentItem != nil {
                self.streamPlayer?.play()
            }
            #if DEBUG
            if self.synthEngine != nil {
                self.startSynthIfActive(token: token)
            }
            #endif
        }
    }

    func stopAllLocalPlayback() {
        localPlaybackToken &+= 1
        streamPlayer?.pause()
        streamPlayer?.removeAllItems()
        #if DEBUG
        stopSynth()
        #endif
    }

    var streamCurrentTime: Double {
        guard let time = streamPlayer?.currentTime(), time.isNumeric else { return 0 }
        return max(0, CMTimeGetSeconds(time))
    }

    var streamDuration: Double {
        guard let duration = streamPlayer?.currentItem?.duration, duration.isNumeric else { return 0 }
        return max(0, CMTimeGetSeconds(duration))
    }

    var isStreamActivelyRendering: Bool {
        if let player = streamPlayer, player.currentItem != nil {
            return player.timeControlStatus == .playing
        }
        #if DEBUG
        if synthIsActive { return true }
        #endif
        return false
    }

    var isLocalPlaying: Bool {
        if let player = streamPlayer, player.rate > 0, player.currentItem != nil {
            return true
        }
        #if DEBUG
        if synthIsActive { return true }
        #endif
        return false
    }

    private func makePlayerItem(_ queued: QueuedStreamItem) -> AVPlayerItem {
        let asset: AVURLAsset = queued.headers.isEmpty
            ? AVURLAsset(url: queued.url)
            : AVURLAsset(url: queued.url, options: ["AVURLAssetHTTPHeaderFieldsKey": queued.headers])
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 30
        itemTrackIDs.setObject(queued.trackID as NSString, forKey: item)
        return item
    }

    private func attachStreamObservers(to player: AVQueuePlayer) {
        timeControlObserver?.invalidate()
        timeControlObserver = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.onPlaybackRateOrStallChanged?()
            }
        }

        currentItemObserver?.invalidate()
        currentItemObserver = player.observe(\.currentItem, options: [.initial, .new]) { [weak self] player, _ in
            Task { @MainActor [weak self] in
                self?.observeCurrentItemStatus(player.currentItem)
            }
        }

        if let endObs = itemEndObserver { NotificationCenter.default.removeObserver(endObs) }
        itemEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let finishedItem = note.object as? AVPlayerItem else { return }
            Task { @MainActor [weak self] in
                guard let self,
                      let finishedID = self.itemTrackIDs.object(forKey: finishedItem) as String? else {
                    return
                }
                // Let AVQueuePlayer finish its internal advance to the next pre-buffered item
                await Task.yield()
                if let nextItem = self.streamPlayer?.currentItem,
                   nextItem !== finishedItem,
                   let nextID = self.itemTrackIDs.object(forKey: nextItem) as String? {
                    self.onStreamItemAutoAdvanced?(finishedID, nextID)
                } else {
                    self.onStreamQueueExhausted?(finishedID)
                }
            }
        }

        if let failObs = itemFailObserver { NotificationCenter.default.removeObserver(failObs) }
        itemFailObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let msg = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
                ?? "Audio stream failed."
            Task { @MainActor [weak self] in
                self?.onStreamTrackFailed?(msg)
            }
        }
    }

    private func observeCurrentItemStatus(_ item: AVPlayerItem?) {
        currentItemStatusObserver?.invalidate()
        currentItemStatusObserver = nil
        guard let item else { return }
        currentItemStatusObserver = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            guard observed.status == .failed else { return }
            let message = observed.error?.localizedDescription ?? "Audio stream couldn't load."
            Task { @MainActor [weak self] in
                self?.onStreamTrackFailed?(message)
            }
        }
    }

    // MARK: - Voice Audio Playback (Cloud TTS)

    func playVoiceAudioData(
        _ data: Data,
        onAmplitude: @escaping @Sendable (Float) -> Void
    ) async throws {
        stopVoiceAudio()
        let player = try AVAudioPlayer(data: data)
        player.isMeteringEnabled = true
        player.prepareToPlay()
        self.voicePlayer = player

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.voiceContinuation = continuation
            let delegate = VoicePlayerDelegate { [weak self] in
                Task { @MainActor [weak self] in
                    self?.finishVoicePlayback(onAmplitude: onAmplitude)
                }
            }
            self.voiceDelegate = delegate
            player.delegate = delegate

            guard player.play() else {
                self.finishVoicePlayback(onAmplitude: onAmplitude)
                return
            }

            Task { @MainActor [weak self] in
                while let activePlayer = self?.voicePlayer, activePlayer === player, activePlayer.isPlaying {
                    if self?.isAppActive == true {
                        activePlayer.updateMeters()
                        let db = activePlayer.averagePower(forChannel: 0)
                        let linear = max(0, min(1, pow(10, db / 24)))
                        onAmplitude(linear)
                        try? await Task.sleep(for: .milliseconds(45))
                    } else {
                        try? await Task.sleep(for: .milliseconds(250))
                    }
                }
            }
        }
    }

    func stopVoiceAudio() {
        voicePlayer?.stop()
        voicePlayer = nil
        voiceDelegate = nil
        if let cont = voiceContinuation {
            voiceContinuation = nil
            cont.resume()
        }
    }

    private func finishVoicePlayback(onAmplitude: @escaping @Sendable (Float) -> Void) {
        voicePlayer = nil
        voiceDelegate = nil
        onAmplitude(0)
        if let cont = voiceContinuation {
            voiceContinuation = nil
            cont.resume()
        }
    }

    // MARK: - Debug Preview Synth (Simulator / Local Testing Only)

    #if DEBUG
    func playAmbientPad(vibe: VibePalette) {
        setExternalKeepAlive(active: false)
        streamPlayer?.pause()
        streamPlayer?.removeAllItems()
        localPlaybackToken &+= 1
        let token = localPlaybackToken

        let roots: [Float] = [130.81, 146.83, 164.81, 174.61, 196.00, 220.00]
        let idx = min(roots.count - 1, max(0, Int(vibe.primaryHue * Double(roots.count))))
        synthParams.update(
            targetGain: isDucking ? 0.07 : 0.22,
            baseFreq: roots[idx],
            warmth: Float(vibe.warmth)
        )
        synthIsActive = true

        configureSessionForPlayback(duckOthers: false, mixWithOthers: false) { [weak self] in
            self?.startSynthIfActive(token: token)
        }
    }

    func pauseSynth() {
        synthParams.update(targetGain: 0.0)
        synthIsActive = false
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            if self?.synthIsActive == false {
                self?.synthEngine?.pause()
            }
        }
    }

    func resumeSynth() {
        localPlaybackToken &+= 1
        let token = localPlaybackToken
        synthParams.update(targetGain: isDucking ? 0.07 : 0.22)
        synthIsActive = true
        configureSessionForPlayback(duckOthers: false, mixWithOthers: false) { [weak self] in
            self?.startSynthIfActive(token: token)
        }
    }

    private func startSynthIfActive(token: UInt64) {
        guard localPlaybackToken == token else { return }
        synthParams.update(targetGain: isDucking ? 0.07 : 0.22)
        if synthEngine == nil {
            setupSynthEngine()
        }
        if let engine = synthEngine, !engine.isRunning {
            do {
                try engine.start()
            } catch {
                setupSynthEngine()
                try? synthEngine?.start()
            }
        }
        synthIsActive = true
    }

    func stopSynth() {
        synthIsActive = false
        synthParams.update(targetGain: 0.0)
        synthEngine?.stop()
        synthEngine = nil
        synthSourceNode = nil
    }

    private func setupSynthEngine() {
        synthEngine?.stop()
        let engine = AVAudioEngine()
        let mainMixer = engine.mainMixerNode
        let format = mainMixer.outputFormat(forBus: 0)
        let sampleRate = Float(format.sampleRate > 0 ? format.sampleRate : 44100)

        let sourceNode = Self.makeNonisolatedSynthNode(sampleRate: sampleRate, params: synthParams)
        engine.attach(sourceNode)
        engine.connect(sourceNode, to: mainMixer, format: format)
        self.synthEngine = engine
        self.synthSourceNode = sourceNode
    }

    private nonisolated static func makeNonisolatedSynthNode(
        sampleRate: Float,
        params: AmbientSynthParameters
    ) -> AVAudioSourceNode {
        final class RenderState: @unchecked Sendable {
            var phase1: Float = 0
            var phase2: Float = 0
            var phase3: Float = 0
            var phase4: Float = 0
            var lfoPhase: Float = 0
            var currentGain: Float = 0
        }

        let state = RenderState()
        return AVAudioSourceNode { _, _, frameCount, audioBufferList -> OSStatus in
            let current = params.read()
            let ablPointer = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let twoPi: Float = .pi * 2

            for frame in 0..<Int(frameCount) {
                state.currentGain += (current.targetGain - state.currentGain) * 0.0008
                state.lfoPhase += (twoPi * 0.14) / sampleRate
                if state.lfoPhase >= twoPi { state.lfoPhase -= twoPi }

                let lfo = 0.5 + 0.5 * sin(state.lfoPhase)
                let f1 = current.baseFreq
                let f2 = current.baseFreq * 1.498
                let f3 = current.baseFreq * (current.warmth > 0.5 ? 1.2599 : 1.1892)
                let f4 = current.baseFreq * 2.2449

                state.phase1 += (twoPi * f1) / sampleRate
                state.phase2 += (twoPi * f2) / sampleRate
                state.phase3 += (twoPi * f3) / sampleRate
                state.phase4 += (twoPi * f4) / sampleRate
                if state.phase1 >= twoPi { state.phase1 -= twoPi }
                if state.phase2 >= twoPi { state.phase2 -= twoPi }
                if state.phase3 >= twoPi { state.phase3 -= twoPi }
                if state.phase4 >= twoPi { state.phase4 -= twoPi }

                let s1 = sin(state.phase1) * 0.42
                let s2 = sin(state.phase2) * 0.28
                let s3 = sin(state.phase3) * (0.18 + 0.08 * lfo)
                let s4 = sin(state.phase4) * (0.08 + 0.06 * (1 - lfo))
                let sample = (s1 + s2 + s3 + s4) * state.currentGain

                for buffer in ablPointer {
                    guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                    data[frame] = sample
                }
            }
            return noErr
        }
    }
    #endif

    // MARK: - Lock Screen Now Playing & CPU-Safe Artwork

    func updateNowPlaying(track: Track?, vibe: VibePalette, elapsed: Double, duration: Double, isPlaying: Bool) {
        let center = MPNowPlayingInfoCenter.default()
        guard let track else {
            artworkFetchTask?.cancel()
            cachedArtwork = nil
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }

        // Report rate 1.0 only when audio is actively rendering (prevents Lock Screen drift while buffering)
        let effectiveRate: Double
        if track.provider == .spotify {
            effectiveRate = isPlaying ? 1.0 : 0.0
        } else {
            effectiveRate = (isPlaying && isStreamActivelyRendering) ? 1.0 : 0.0
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyPlaybackRate: effectiveRate,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        if let album = track.album {
            info[MPMediaItemPropertyAlbumTitle] = album
        }

        // Attach cached artwork or instant CPU-rendered sleeve fallback (zero Metal background crash risk)
        if let cached = cachedArtwork, cached.trackID == track.id {
            info[MPMediaItemPropertyArtwork] = cached.artwork
        } else if let artURL = track.artworkURL, let memImage = ArtworkCache.shared.cachedImage(for: artURL) {
            artworkFetchTask?.cancel()
            let artwork = Self.makeNonisolatedArtwork(image: memImage)
            cachedArtwork = (track.id, artURL, artwork)
            info[MPMediaItemPropertyArtwork] = artwork
            onArtworkImageLoaded?(track.id, memImage)
        } else {
            artworkFetchTask?.cancel()
            let fallbackArtwork = makeProceduralArtwork(vibe: vibe)
            cachedArtwork = (track.id, nil, fallbackArtwork)
            info[MPMediaItemPropertyArtwork] = fallbackArtwork
            if let artURL = track.artworkURL {
                fetchRemoteArtwork(trackID: track.id, url: artURL)
            }
        }

        center.nowPlayingInfo = info
        center.playbackState = isPlaying ? .playing : .paused
    }

    private func fetchRemoteArtwork(trackID: String, url: URL) {
        artworkFetchTask?.cancel()
        artworkFetchTask = Task { @MainActor [weak self] in
            guard let image = await ArtworkCache.shared.image(for: url),
                  !Task.isCancelled,
                  let self,
                  self.cachedArtwork?.trackID == trackID else {
                return
            }
            let artwork = Self.makeNonisolatedArtwork(image: image)
            self.cachedArtwork = (trackID, url, artwork)
            if var currentInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo {
                currentInfo[MPMediaItemPropertyArtwork] = artwork
                MPNowPlayingInfoCenter.default().nowPlayingInfo = currentInfo
            }
            self.onArtworkImageLoaded?(trackID, image)
        }
    }

    private func makeProceduralArtwork(vibe: VibePalette) -> MPMediaItemArtwork {
        let size = CGSize(width: 512, height: 512)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { ctx in
            let rect = CGRect(origin: .zero, size: size)
            let c1 = UIColor(hue: vibe.primaryHue, saturation: 0.42, brightness: 0.34, alpha: 1).cgColor
            let c2 = UIColor(hue: vibe.secondaryHue, saturation: 0.50, brightness: 0.16, alpha: 1).cgColor
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [c1, c2] as CFArray, locations: [0, 1]) {
                ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }
            ctx.cgContext.setStrokeColor(UIColor.white.withAlphaComponent(0.22).cgColor)
            ctx.cgContext.setLineWidth(3)
            ctx.cgContext.strokeEllipse(in: rect.insetBy(dx: 105, dy: 105))
            ctx.cgContext.strokeEllipse(in: rect.insetBy(dx: 170, dy: 170))
            ctx.cgContext.setFillColor(UIColor.white.withAlphaComponent(0.45).cgColor)
            ctx.cgContext.fillEllipse(in: rect.insetBy(dx: 236, dy: 236))
        }
        return Self.makeNonisolatedArtwork(image: image)
    }

    /// Created outside `@MainActor` so MediaRemote's XPC background thread can invoke
    /// the artwork request handler safely under Swift 6.
    private nonisolated static func makeNonisolatedArtwork(image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    // MARK: - System Audio Event Observers

    private func observeSystemAudioEvents() {
        let nc = NotificationCenter.default

        interruptionObserver = nc.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            guard let rawType = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
            let rawOpts = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            let shouldResumeOpt = rawOpts.map { AVAudioSession.InterruptionOptions(rawValue: $0).contains(.shouldResume) } ?? false

            Task { @MainActor [weak self] in
                guard let self else { return }
                switch type {
                case .began:
                    self.wasPlayingBeforeInterruption = self.shouldResumeAfterInterruption?() ?? self.isLocalPlaying
                    self.onRemotePause?()
                case .ended:
                    let shouldResume = self.wasPlayingBeforeInterruption && shouldResumeOpt
                    self.wasPlayingBeforeInterruption = false
                    if shouldResume {
                        self.onRemotePlay?()
                    }
                @unknown default:
                    break
                }
            }
        }

        routeChangeObserver = nc.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: raw),
                  reason == .oldDeviceUnavailable else {
                return
            }
            Task { @MainActor [weak self] in
                self?.onRemotePause?()
            }
        }

        mediaResetObserver = nc.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleMediaServicesReset()
            }
        }

        #if DEBUG
        engineConfigObserver = nc.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.synthIsActive else { return }
                self.setupSynthEngine()
                try? self.synthEngine?.start()
            }
        }
        #endif
    }

    private func handleMediaServicesReset() {
        stopVoiceAudio()
        keepAlivePlayer = nil
        configureRemoteCommands()

        #if DEBUG
        if synthIsActive {
            configureSessionForPlayback(duckOthers: false, mixWithOthers: false)
            setupSynthEngine()
            try? synthEngine?.start()
        }
        #endif

        if externalKeepAliveDesired {
            setExternalKeepAlive(active: true)
        }

        if streamPlayer?.currentItem != nil {
            onRemotePause?()
        }
    }

    // MARK: - Lock Screen & AirPods Remote Commands (Deduplicated Tokens)

    private func configureRemoteCommands() {
        for (command, token) in remoteCommandTargets {
            command.removeTarget(token)
        }
        remoteCommandTargets = Self.registerNonisolatedRemoteCommands(for: self)
    }

    private nonisolated static func registerNonisolatedRemoteCommands(
        for director: AudioDirector
    ) -> [(MPRemoteCommand, Any)] {
        let center = MPRemoteCommandCenter.shared()
        var targets: [(MPRemoteCommand, Any)] = []

        func register(
            _ command: MPRemoteCommand,
            _ handler: @escaping (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus
        ) {
            command.isEnabled = true
            targets.append((command, command.addTarget(handler: handler)))
        }

        register(center.togglePlayPauseCommand) { [weak director] _ in
            Task { @MainActor [weak director] in director?.onRemoteTogglePlayPause?() }
            return .success
        }
        register(center.playCommand) { [weak director] _ in
            Task { @MainActor [weak director] in director?.onRemotePlay?() }
            return .success
        }
        register(center.pauseCommand) { [weak director] _ in
            Task { @MainActor [weak director] in director?.onRemotePause?() }
            return .success
        }
        register(center.nextTrackCommand) { [weak director] _ in
            Task { @MainActor [weak director] in director?.onRemoteNext?() }
            return .success
        }
        register(center.previousTrackCommand) { [weak director] _ in
            Task { @MainActor [weak director] in director?.onRemotePrevious?() }
            return .success
        }
        register(center.changePlaybackPositionCommand) { [weak director] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let target = posEvent.positionTime
            Task { @MainActor [weak director] in director?.onRemoteSeek?(target) }
            return .success
        }

        return targets
    }
}

private final class VoicePlayerDelegate: NSObject, AVAudioPlayerDelegate {
    private let onFinish: () -> Void
    init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        onFinish()
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        onFinish()
    }
}
