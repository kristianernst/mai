import AVFoundation
import CoreMotion
import Foundation
import UIKit

/// Isolated non-MainActor bridge for CoreMotion so `CMMotionActivityManager` callbacks
/// never inherit `@MainActor` isolation on a background `OperationQueue`.
private final class MotionActivityBridge: @unchecked Sendable {
    private let lock = NSLock()
    private let queue: OperationQueue
    private var manager: CMMotionActivityManager?
    private var isRunning = false
    private var monitoringGeneration: UInt64 = 0

    init() {
        let operationQueue = OperationQueue()
        operationQueue.name = "com.mai.multimodal.motion"
        operationQueue.maxConcurrentOperationCount = 1
        operationQueue.qualityOfService = .utility
        self.queue = operationQueue
    }

    func start(onUpdate: @escaping @Sendable (MotionActivityKind) -> Void) {
        // Only start CoreMotion when already authorized — never trigger an unexpected OS permission popup on Play.
        guard CMMotionActivityManager.isActivityAvailable(),
              CMMotionActivityManager.authorizationStatus() == .authorized else {
            return
        }

        let started: (CMMotionActivityManager, UInt64)? = lock.withLock {
            guard !isRunning else { return nil }
            isRunning = true
            monitoringGeneration &+= 1
            let generation = monitoringGeneration
            let resolved = manager ?? CMMotionActivityManager()
            manager = resolved
            return (resolved, generation)
        }

        guard let (managerToStart, sessionGeneration) = started else { return }

        managerToStart.startActivityUpdates(to: queue) { [weak self] activity in
            guard let self, let activity else { return }
            let isCurrent = self.lock.withLock {
                self.isRunning && self.monitoringGeneration == sessionGeneration
            }
            guard isCurrent else { return }
            let kind = Self.classifyActivity(activity)
            onUpdate(kind)
        }
    }

    func stop() {
        let managerToStop: CMMotionActivityManager? = lock.withLock {
            monitoringGeneration &+= 1
            guard isRunning else { return nil }
            isRunning = false
            return manager
        }
        managerToStop?.stopActivityUpdates()
    }

    private static func classifyActivity(_ activity: CMMotionActivity) -> MotionActivityKind {
        MultimodalContextProvider.classifyMotion(
            running: activity.running,
            cycling: activity.cycling,
            walking: activity.walking,
            automotive: activity.automotive,
            stationary: activity.stationary
        )
    }
}

/// 100% on-device multimodal listening context collector (audio route, CoreMotion activity,
/// calendar day/weekend, time of day, and screen ambient brightness).
@MainActor
final class MultimodalContextProvider {
    private let motionBridge = MotionActivityBridge()
    private var monitoringGeneration: UInt64 = 0
    private(set) var currentActivity: MotionActivityKind = .unknown
    private(set) var isMonitoring = false

    init() {}

    deinit {
        motionBridge.stop()
    }

    /// Starts CoreMotion updates when playback begins (no-op if already active, unavailable, or not authorized).
    func startMonitoring() {
        guard !isMonitoring else { return }
        isMonitoring = true
        monitoringGeneration &+= 1
        let sessionGeneration = monitoringGeneration
        beginMotionUpdates(expectedGeneration: sessionGeneration)
    }

    /// Stops CoreMotion updates when playback pauses/stops so idle battery impact stays 0%
    /// and clears stale activity so `.running`/`.walking` never lingers after pausing.
    func stopMonitoring() {
        currentActivity = .unknown
        guard isMonitoring else { return }
        isMonitoring = false
        monitoringGeneration &+= 1
        motionBridge.stop()
    }

    func currentSnapshot(now: Date = Date()) -> MultimodalContext {
        let outputPorts = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType)
        let audioRoute = Self.classifyRoute(portTypes: outputPorts)

        let calendar = Calendar.current
        let isWeekend = calendar.isDateInWeekend(now)
        let dayOfWeekLabel = Self.dayOfWeekLabel(for: now, calendar: calendar)
        let timeOfDayLabel = DJContext.currentTimeOfDayLabel(date: now)
        let ambientBrightness = currentAmbientBrightness()

        return MultimodalContext(
            activity: currentActivity,
            audioRoute: audioRoute,
            dayOfWeekLabel: dayOfWeekLabel,
            timeOfDayLabel: timeOfDayLabel,
            isWeekend: isWeekend,
            ambientBrightness: ambientBrightness
        )
    }

    nonisolated static func classifyRoute(portTypes: [AVAudioSession.Port]) -> AudioOutputRouteKind {
        if portTypes.contains(.carAudio) {
            return .carAudio
        }
        if portTypes.contains(.airPlay) {
            return .airPlay
        }
        let headphonePorts: Set<AVAudioSession.Port> = [
            .headphones,
            .bluetoothA2DP,
            .bluetoothHFP,
            .bluetoothLE
        ]
        if portTypes.contains(where: { headphonePorts.contains($0) }) {
            return .headphones
        }
        let externalSpeakerPorts: Set<AVAudioSession.Port> = [
            .lineOut,
            .HDMI,
            .usbAudio,
            .displayPort,
            .thunderbolt,
            .AVB
        ]
        if portTypes.contains(where: { externalSpeakerPorts.contains($0) }) {
            return .speaker
        }
        return .builtIn
    }

    nonisolated static func classifyMotion(
        running: Bool,
        cycling: Bool,
        walking: Bool,
        automotive: Bool,
        stationary: Bool
    ) -> MotionActivityKind {
        if running { return .running }
        if cycling { return .cycling }
        if walking { return .walking }
        if automotive { return .automotive }
        if stationary { return .stationary }
        return .unknown
    }

    func handleMotionUpdate(_ kind: MotionActivityKind, generation: UInt64? = nil) {
        guard isMonitoring, kind != .unknown else { return }
        if let generation, generation != monitoringGeneration { return }
        currentActivity = kind
    }

    nonisolated private func beginMotionUpdates(expectedGeneration: UInt64) {
        motionBridge.start { [weak self] kind in
            guard self != nil else { return }
            Task { @MainActor [weak self] in
                self?.handleMotionUpdate(kind, generation: expectedGeneration)
            }
        }
    }

    private func currentAmbientBrightness() -> Double {
        let windowScenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = windowScenes.first { $0.activationState == .foregroundActive } ?? windowScenes.first
        guard let brightness = activeScene?.screen.brightness else {
            return 0.5
        }
        return max(0.0, min(1.0, Double(brightness)))
    }

    private static func dayOfWeekLabel(for date: Date, calendar: Calendar) -> String {
        let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        let index = calendar.component(.weekday, from: date) - 1
        if names.indices.contains(index) {
            return names[index]
        }
        return calendar.isDateInWeekend(date) ? "weekend" : "weekday"
    }
}
