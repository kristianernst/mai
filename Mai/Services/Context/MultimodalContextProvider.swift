import AVFoundation
import CoreMotion
import Foundation
import UIKit

/// CoreMotion calls back on a queue of its own, so none of this may belong to the main actor.
/// Only its owner calls it, one call at a time.
private final class MotionActivityBridge: @unchecked Sendable {
    private let queue = OperationQueue()
    private var manager: CMMotionActivityManager?

    func start(onUpdate: @escaping @Sendable (MotionActivityKind) -> Void) {
        // Playing a song must never bring up a permission sheet.
        guard CMMotionActivityManager.isActivityAvailable(),
              CMMotionActivityManager.authorizationStatus() == .authorized else { return }
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .utility
        let manager = manager ?? CMMotionActivityManager()
        self.manager = manager
        manager.startActivityUpdates(to: queue) { activity in
            guard let activity else { return }
            onUpdate(MultimodalContextProvider.classifyMotion(
                running: activity.running,
                cycling: activity.cycling,
                walking: activity.walking,
                automotive: activity.automotive,
                stationary: activity.stationary
            ))
        }
    }

    func stop() { manager?.stopActivityUpdates() }
}

/// Where and when somebody listens: speakers, movement, day and time. It's all read on this device.
@MainActor
final class MultimodalContextProvider {
    private let motionBridge = MotionActivityBridge()
    private var monitoringGeneration: UInt64 = 0
    private(set) var currentActivity: MotionActivityKind = .unknown
    private(set) var isMonitoring = false

    deinit {
        motionBridge.stop()
    }

    func startMonitoring() {
        guard !isMonitoring else { return }
        isMonitoring = true
        monitoringGeneration &+= 1
        beginMotionUpdates(expectedGeneration: monitoringGeneration)
    }

    /// Costs no battery while nothing plays, and nobody is still running after a pause.
    func stopMonitoring() {
        currentActivity = .unknown
        guard isMonitoring else { return }
        isMonitoring = false
        monitoringGeneration &+= 1
        motionBridge.stop()
    }

    func currentSnapshot(now: Date = Date()) -> MultimodalContext {
        let calendar = Calendar.current
        return MultimodalContext(
            activity: currentActivity,
            audioRoute: Self.classifyRoute(portTypes: AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType)),
            timeOfDayLabel: DJContext.currentTimeOfDayLabel(date: now),
            isWeekend: calendar.isDateInWeekend(now)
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
            Task { @MainActor [weak self] in
                self?.handleMotionUpdate(kind, generation: expectedGeneration)
            }
        }
    }
}
