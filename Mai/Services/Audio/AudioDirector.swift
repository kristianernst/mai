import AVFoundation
import Foundation
import MediaPlayer
import Synchronization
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

/// Owns iOS background audio sessions, gapless `AVQueuePlayer` streaming, the inaudible
/// keep-alive beside another player, Lock Screen Now Playing artwork/scrubbing, remote commands,
/// and interruption / route-change / media-reset recovery.
@MainActor
final class AudioDirector: NSObject {
    // Gapless queue of the songs Juju plays itself
    private var streamPlayer: AVQueuePlayer?
    private var localPlaybackToken: UInt64 = 0
    private var itemTrackIDs = NSMapTable<AVPlayerItem, NSString>.weakToStrongObjects()
    private let meters = NSMapTable<AVPlayerItem, PlaybackMeter>.weakToStrongObjects()
    #if DEBUG
    private weak var loggedMeter: PlaybackMeter?
    #endif
    private var timeControlObserver: NSKeyValueObservation?
    private var currentItemObserver: NSKeyValueObservation?
    private var currentItemStatusObserver: NSKeyValueObservation?
    private var nextItemStatusObserver: NSKeyValueObservation?
    private var itemEndObserver: Any?
    private var itemFailObserver: Any?
    private weak var reportedFailure: AVPlayerItem?
    /// A song that is over while the player hasn't moved on to the next one yet.
    /// Held on to, because the player lets go of it as soon as it moves on.
    private var endedItem: AVPlayerItem?

    // Voice TTS audio playback
    private var voicePlayer: AVAudioPlayer?
    private var voiceDelegate: VoicePlayerDelegate?
    private var voiceContinuation: CheckedContinuation<Void, Error>?

    // Inaudible 8kHz keep-alive player (only while a service's own player plays)
    private nonisolated let keepAlivePlayer = Mutex<AVAudioPlayer?>(nil)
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

    /// Who plays the songs. It decides how to share the sound.
    var player = MusicService.Player.juju
    private(set) var isDucking = false
    private var fade: Task<Void, Never>?
    private(set) var isAppActive = true

    var onStreamItemAutoAdvanced: (@MainActor (_ finishedTrackID: String?, _ nowPlayingTrackID: String) -> Void)?
    var onStreamQueueExhausted: (@MainActor (_ finishedTrackID: String?) -> Void)?
    var onStreamTrackFailed: (@MainActor (_ trackID: String) -> Void)?
    var onPlaybackRateOrStallChanged: (@MainActor () -> Void)?
    var onArtworkImageLoaded: (@MainActor (_ trackID: String, _ image: UIImage) -> Void)?
    var shouldResumeAfterInterruption: (@MainActor () -> Bool)?
    /// A call or Siri is done, and the song was playing before it.
    var onInterruptionEnded: (@MainActor () -> Void)?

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

    // MARK: - Audio Session Lifecycle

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

    private nonisolated static func performSessionOp<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { cont in
            audioSessionQueue.async { cont.resume(returning: work()) }
        }
    }

    /// Somebody films a dance with sound, so the microphone stays on through every song and every word Juju says.
    private(set) var hearsRoom = false

    /// The music goes on, and the phone's own microphone hears it together with everybody in the room.
    func hearRoom(_ isOn: Bool) async {
        guard hearsRoom != isOn else { return }
        hearsRoom = isOn
        await withCheckedContinuation { done in configureSessionForPlayback(mixWithOthers: player != .juju) { done.resume() } }
    }

    func configureSessionForPlayback(
        duckOthers: Bool = false,
        mixWithOthers: Bool = false,
        onReady: (@MainActor () -> Void)? = nil
    ) {
        let hearsRoom = hearsRoom
        Self.runSessionOp({
            let session = AVAudioSession.sharedInstance()
            var options: AVAudioSession.CategoryOptions = [.allowBluetoothA2DP, .allowAirPlay]
            if hearsRoom { options.insert(.defaultToSpeaker) }
            if mixWithOthers || duckOthers {
                options.insert(.mixWithOthers)
            }
            if duckOthers {
                options.insert(.duckOthers)
            }
            do {
                try session.setCategory(hearsRoom ? .playAndRecord : .playback, mode: hearsRoom ? .videoRecording : .default, options: options)
                if hearsRoom {
                    // The music belongs in the film.
                    if session.isEchoCancelledInputAvailable { try? session.setPrefersEchoCancelledInput(false) }
                    try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
                }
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

    /// Until an app says otherwise, iOS silences it with the ringer switch. Mai
    /// can speak before any song has played.
    func prepareSessionForSpeech() async {
        guard await Self.performSessionOp({ AVAudioSession.sharedInstance().category != .playback }) else { return }
        await withCheckedContinuation { done in configureSessionForPlayback { done.resume() } }
    }

    /// Record with the phone's own microphone. A headset's would drop the music
    /// to call quality and take about a second to switch.
    func configureSessionForListening() async {
        let player = player
        // From the loudspeaker, lyrics would reach the microphone as well.
        let speaker = await Self.performSessionOp {
            let session = AVAudioSession.sharedInstance()
            var options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothA2DP, .allowAirPlay]
            switch player {
            case .juju: break
            case .beside: options.insert(.mixWithOthers)
            case .elsewhere: options.insert(.duckOthers)
            }
            do {
                try session.setCategory(.playAndRecord, mode: .default, options: options)
            } catch {
                try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            }
            if session.isEchoCancelledInputAvailable {
                try? session.setPrefersEchoCancelledInput(true)
            }
            // iOS silences haptics while recording unless an app asks to keep them.
            try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
            try? session.setActive(true)
            return session.currentRoute.outputs.contains { $0.portType == .builtInSpeaker }
        }
        if isDucking, player == .juju { fadeMusic(to: speaker ? 0.05 : 0.2, over: 0.2) }
    }

    /// Give the microphone back. The music stays low until Mai has answered.
    func restoreSessionAfterListening() {
        if player != .juju {
            isDucking = false
            endDucking()
        } else {
            configureSessionForPlayback(duckOthers: false, mixWithOthers: false)
            if isDucking { fadeMusic(to: 0.3, over: 0.5) }
        }
    }

    func setDucking(_ ducked: Bool) {
        isDucking = ducked
        if player != .juju {
            if ducked { configureSessionForPlayback(duckOthers: player == .elsewhere, mixWithOthers: true) } else { endDucking() }
        } else {
            // Get out of the way quickly, then let the song swell back in.
            fadeMusic(to: ducked ? 0.18 : 1, over: ducked ? 0.25 : 0.9)
            #if DEBUG
            if synthIsActive {
                synthParams.update(targetGain: ducked ? 0.07 : 0.24)
            }
            #endif
        }
    }

    /// How loud “normal” is, for people who ask instead of pressing a button.
    private var loudness: Float = 1

    /// False when it can't go any further.
    func changeVolume(up: Bool) -> Bool {
        let wanted = min(1, max(0.12, loudness * (up ? 1.6 : 0.6)))
        guard abs(wanted - loudness) > 0.01 else { return false }
        loudness = wanted
        fadeMusic(to: isDucking ? 0.18 : 1, over: 0.4)
        return true
    }

    /// “Volume at thirty percent.” Zero is nearly silent, because silence is what pause is for.
    func setVolume(_ level: Double) {
        loudness = Float(min(1, max(0.04, level)))
        fadeMusic(to: isDucking ? 0.18 : 1, over: 0.4)
    }

    var isTurnedDown: Bool { loudness < 0.5 }

    /// The song drifts off instead of stopping dead.
    func fadeOut(over seconds: Double) async {
        fadeMusic(to: 0.02, over: seconds)
        try? await Task.sleep(for: .seconds(seconds))
    }

    func restoreVolume() {
        fade?.cancel()
        streamPlayer?.volume = (isDucking ? 0.18 : 1) * loudness
    }

    /// Every fade starts from the volume being heard, so a change of mind
    /// halfway through never jumps.
    private func fadeMusic(to target: Float, over duration: Double) {
        fade?.cancel()
        guard let player = streamPlayer else { return }
        let target = target * loudness, from = max(player.volume, 0.02)
        guard player.timeControlStatus != .paused, abs(from - target) > 0.01 else {
            player.volume = target
            return
        }
        fade = Task { [weak player] in
            let start = ContinuousClock.now
            while !Task.isCancelled, let player {
                let progress = min(1, start.duration(to: .now) / .seconds(duration))
                // Equal steps in decibels sound even to the ear.
                player.volume = from * pow(target / from, Float(progress))
                if progress >= 1 { return }
                try? await Task.sleep(for: .milliseconds(12))
            }
        }
    }

    // MARK: - Staying Awake Beside Another Player

    func setExternalKeepAlive(active: Bool) {
        // A local handoff can still be waiting for setActive(true) to finish.
        // A redundant teardown must not deactivate that session.
        if !active && !externalKeepAliveDesired { return }
        externalKeepAliveDesired = active
        if active {
            stopAllLocalPlayback()
            startExternalKeepAlive()
        } else {
            let deactivate = !isLocalPlaying && voicePlayer == nil && !hearsRoom && player != .beside
            Self.runSessionOp { [weak self] in
                self?.keepAlivePlayer.withLock { player in
                    player?.stop()
                    player = nil
                }
                if deactivate {
                    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                }
            }
        }
    }

    private func startExternalKeepAlive() {
        // AVAudioPlayer can synchronously activate the session even on play().
        // Serialize it with activation, pause, stop and reset on the session queue.
        configureSessionForPlayback(duckOthers: isDucking && player == .elsewhere, mixWithOthers: true)
        Self.runSessionOp { [weak self] in
            self?.keepAlivePlayer.withLock { player in
                if player == nil {
                    player = try? AVAudioPlayer(data: Self.silentKeepAliveWAV)
                    player?.numberOfLoops = -1
                    player?.volume = 0.01
                }
                if let player, !player.isPlaying { player.play() }
            }
        }
    }

    private func endDucking() {
        // Switching the session off gives another app its volume back. It would take the microphone away
        // from a film, and the sound from a player inside this app.
        guard !hearsRoom, player == .elsewhere else { return configureSessionForPlayback(mixWithOthers: true) }
        Self.runSessionOp({ [weak self] in
            self?.keepAlivePlayer.withLock { $0?.pause() }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }, completion: { [weak self] in
            guard let self, self.externalKeepAliveDesired else { return }
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(45))
                guard let self, self.externalKeepAliveDesired, !self.isDucking else { return }
                self.startExternalKeepAlive()
            }
        })
    }

    private nonisolated static let silentKeepAliveWAV: Data = {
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

    // MARK: - Gapless AVQueuePlayer Streaming

    #if DEBUG
    private var requestStart: ContinuousClock.Instant?
    private var requestHandoff: ContinuousClock.Instant?
    private weak var measuredItem: AVPlayerItem?
    private var measurementKind = "request"
    private var sawPlaying = false
    private var stallObserver: NSObjectProtocol?
    private let startupLog = Logger(subsystem: "com.mai.agent", category: "Startup")

    var pendingSkipStart: ContinuousClock.Instant? {
        measurementKind == "next" || measurementKind == "next-recovery" ? requestStart : nil
    }

    func beginPlaybackMeasurement(kind: String = "request", start: ContinuousClock.Instant = .now) {
        guard requestStart == nil else { return }
        requestStart = start
        measurementKind = kind
        requestHandoff = nil
        sawPlaying = false
        measuredItem = nil
    }

    func cancelPlaybackMeasurement() {
        requestStart = nil
        measuredItem = nil
    }

    private func recordStreamStart(pcm: Bool = false) {
        guard let start = requestStart, let handoff = requestHandoff, let measuredItem,
              let player = streamPlayer, player.currentItem === measuredItem,
              measuredItem.status == .readyToPlay, player.timeControlStatus == .playing else { return }
        let now = ContinuousClock.now
        func milliseconds(_ since: ContinuousClock.Instant) -> Int {
            let parts = since.duration(to: now).components
            return Int(parts.seconds * 1000 + parts.attoseconds / 1_000_000_000_000_000)
        }
        let total = milliseconds(start), media = milliseconds(handoff)
        if !sawPlaying {
            sawPlaying = true
            startupLog.notice("Request to playing ms=\(total, privacy: .public) media ms=\(media, privacy: .public) action=\(self.measurementKind, privacy: .public)")
        }
        if pcm {
            startupLog.notice("Request to PCM ms=\(total, privacy: .public) media ms=\(media, privacy: .public) action=\(self.measurementKind, privacy: .public)")
            cancelPlaybackMeasurement()
        }
    }
    #endif

    func playStreamQueue(_ items: [QueuedStreamItem]) {
        guard !items.isEmpty else { return }
        #if DEBUG
        stopSynth()
        #endif
        setExternalKeepAlive(active: false)
        endedItem = nil
        localPlaybackToken &+= 1
        let token = localPlaybackToken

        let playerItems = items.map(makePlayerItem)
        #if DEBUG
        if requestStart != nil {
            requestHandoff = .now
            measuredItem = playerItems.first
        }
        #endif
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

        restoreVolume()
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
        observeNextItem()
    }

    /// Keep any buffering already done for the chosen track.
    func advanceToQueuedItemIfMatching(trackID: String) -> Bool {
        guard let player = streamPlayer,
              let nextItem = player.items().dropFirst().first,
              let nextID = itemTrackIDs.object(forKey: nextItem) as String?,
              nextID == trackID else {
            return false
        }
        #if DEBUG
        if requestStart != nil {
            requestHandoff = .now
            measuredItem = nextItem
            startupLog.notice("Advancing queued item ready=\(nextItem.status == .readyToPlay, privacy: .public)")
        }
        #endif
        let wasPaused = player.timeControlStatus == .paused
        endedItem = nil
        player.advanceToNextItem()
        if wasPaused { resumeStream() }
        else { player.play() }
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
        observeNextItem()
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
        endedItem = nil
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

    /// Whatever moves to the sound right now. With nobody watching, nothing is measured.
    enum SoundWatcher { case tabletop, companion, dance }
    private var soundWatchers: Set<SoundWatcher> = []
    private var visualizerEnabled: Bool { !soundWatchers.isEmpty }

    func watchSound(_ watcher: SoundWatcher, isOn: Bool) {
        let wasEnabled = visualizerEnabled
        if isOn { soundWatchers.insert(watcher) } else { soundWatchers.remove(watcher) }
        if wasEnabled != visualizerEnabled { updateVisualizer() }
    }

    private func updateVisualizer() {
        // Hooking into a song that is already sounding might be heard. A dancing
        // companion can wait for the next one.
        let isUnderway = streamPlayer?.timeControlStatus == .playing && streamCurrentTime > 0.3
        let canWait = isUnderway && soundWatchers == [.companion]
        for item in streamPlayer?.items().prefix(2) ?? [] {
            if let meter = meters.object(forKey: item) {
                meter.isEnabled = visualizerEnabled
                continue
            }
            // A ready progressive stream already exposes its tracks. Read those
            // on the main actor without fetching any of the upcoming assets.
            guard visualizerEnabled, item.status == .readyToPlay, !(canWait && item === streamPlayer?.currentItem),
                  let track = item.tracks.lazy.compactMap(\.assetTrack).first(where: { $0.mediaType == .audio }) else { continue }
            let meter = PlaybackMeter()
            meter.isEnabled = true
            if meter.attach(to: item, track: track) { meters.setObject(meter, forKey: item) }
        }
    }

    /// Get the next song ready to be measured before it starts, so its sound
    /// never changes hands while someone is listening.
    private func observeNextItem() {
        nextItemStatusObserver?.invalidate()
        nextItemStatusObserver = streamPlayer?.items().dropFirst().first?.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            guard item.status == .readyToPlay else { return }
            Task { @MainActor [weak self] in self?.updateVisualizer() }
        }
    }

    var visualizerLevels: SIMD3<Float>? {
        guard visualizerEnabled, let player = streamPlayer, player.timeControlStatus == .playing,
              let item = player.currentItem, let meter = meters.object(forKey: item),
              let levels = meter.levels(at: item.currentTime().seconds) else { return nil }
        #if DEBUG
        if loggedMeter !== meter, levels.max() > 0 {
            recordStreamStart(pcm: true)
            loggedMeter = meter
            Logger(subsystem: "com.mai.agent", category: "Visualizer")
                .notice("Matched live PCM levels to playback: \(levels.x), \(levels.y), \(levels.z)")
        }
        #endif
        return levels
    }

    var currentStreamID: String? {
        guard let item = streamPlayer?.currentItem else { return nil }
        return itemTrackIDs.object(forKey: item) as String?
    }

    var isWaitingForStream: Bool {
        streamPlayer?.currentItem != nil && streamPlayer?.timeControlStatus == .waitingToPlayAtSpecifiedRate
    }

    var currentStreamFailed: Bool {
        guard let item = streamPlayer?.currentItem else { return false }
        return item.status == .failed || item === reportedFailure
    }

    var isStreamActivelyRendering: Bool {
        if let player = streamPlayer, player.currentItem != nil {
            return player.currentItem?.status == .readyToPlay && player.timeControlStatus == .playing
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
                #if DEBUG
                self?.recordStreamStart()
                #endif
                self?.onPlaybackRateOrStallChanged?()
            }
        }

        currentItemObserver?.invalidate()
        currentItemObserver = player.observe(\.currentItem, options: [.initial, .new]) { [weak self] player, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.observeCurrentItemStatus(player.currentItem)
                self.observeNextItem()
                if player.currentItem !== self.endedItem { self.reportEnd(before: player.currentItem) }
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
                guard let self, let player = self.streamPlayer,
                      self.itemTrackIDs.object(forKey: finishedItem) != nil else { return }
                // The player says a song is over before it moves on, and on a busy
                // phone that takes a while. Calling the queue empty in between would
                // start the next song twice.
                if self.endedItem !== finishedItem { self.reportEnd(before: finishedItem) }
                self.endedItem = finishedItem
                if player.currentItem !== finishedItem || player.items().count < 2 { self.reportEnd(before: player.currentItem) }
            }
        }

        if let failObs = itemFailObserver { NotificationCenter.default.removeObserver(failObs) }
        itemFailObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let item = note.object as? AVPlayerItem else { return }
            Task { @MainActor [weak self] in
                self?.reportFailure(of: item)
            }
        }
    }

    private func reportEnd(before next: AVPlayerItem?) {
        guard let finished = endedItem, let finishedID = itemTrackIDs.object(forKey: finished) as String? else { return }
        endedItem = nil
        if let next, next !== finished, let nextID = itemTrackIDs.object(forKey: next) as String? {
            onStreamItemAutoAdvanced?(finishedID, nextID)
        } else {
            onStreamQueueExhausted?(finishedID)
        }
    }

    private func reportFailure(of item: AVPlayerItem) {
        guard item === streamPlayer?.currentItem, item !== reportedFailure, let id = currentStreamID else { return }
        reportedFailure = item
        onStreamTrackFailed?(id)
    }

    private func observeCurrentItemStatus(_ item: AVPlayerItem?) {
        #if DEBUG
        if let stallObserver { NotificationCenter.default.removeObserver(stallObserver) }
        stallObserver = nil
        if let item {
            recordStreamStart()
            stallObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemPlaybackStalled, object: item, queue: .main
            ) { [startupLog] _ in startupLog.notice("Current stream stalled") }
        }
        #endif
        currentItemStatusObserver?.invalidate()
        currentItemStatusObserver = nil
        guard let item else { return }
        currentItemStatusObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] observed, _ in
            if observed.status == .readyToPlay {
                Task { @MainActor [weak self] in
                    guard let self, self.streamPlayer?.currentItem === observed else { return }
                    #if DEBUG
                    self.recordStreamStart()
                    #endif
                    self.updateVisualizer()
                }
                return
            }
            guard observed.status == .failed else { return }
            Task { @MainActor [weak self] in
                self?.reportFailure(of: observed)
            }
        }
        updateVisualizer()
    }

    // MARK: - Voice Audio Playback (Cloud TTS)

    func playVoiceAudioData(
        _ data: Data,
        onProgress: @escaping @MainActor @Sendable (SpeechProgress) -> Void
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
                    self?.finishVoicePlayback(onProgress: onProgress)
                }
            }
            self.voiceDelegate = delegate
            player.delegate = delegate

            guard player.play() else {
                self.finishVoicePlayback(onProgress: onProgress)
                return
            }

            Task { @MainActor [weak self] in
                while let activePlayer = self?.voicePlayer, activePlayer === player, activePlayer.isPlaying {
                    if self?.isAppActive == true {
                        activePlayer.updateMeters()
                        let db = activePlayer.averagePower(forChannel: 0)
                        let linear = max(0, min(1, pow(10, db / 24)))
                        onProgress(SpeechProgress(level: linear, fraction: activePlayer.currentTime / max(0.1, activePlayer.duration)))
                        try? await Task.sleep(for: .milliseconds(16))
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

    private func finishVoicePlayback(onProgress: @MainActor @Sendable (SpeechProgress) -> Void) {
        voicePlayer = nil
        voiceDelegate = nil
        onProgress(SpeechProgress(level: 0, fraction: 1))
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
        if track.provider.service.hasOwnPlayer {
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

        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            info[MPNowPlayingInfoPropertyAppEntityIdentifiers] = NowPlayingEntity.identifiers(for: track)
        }
        #endif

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
                        self.onInterruptionEnded?()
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
        Self.runSessionOp { [weak self] in self?.keepAlivePlayer.withLock { $0 = nil } }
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
