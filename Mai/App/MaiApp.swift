import AppIntents
import BackgroundTasks
import SwiftData
import SwiftUI
import Synchronization

@main
struct MaiApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var orchestrator: MaiOrchestrator
    #if PERSONAL
    @State private var proposedBridge: BridgeLink?
    #endif
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // A film nobody saved doesn't outlive the app it was made in.
        DanceFilm.sweep()
        // Siri can start the app without a window, so share the session first.
        CompanionBody.prepare()
        if ProcessInfo.processInfo.environment["MAI_METER"] != nil { FrameMeter.start() }
        PlayerLibrary.shared.preload(PlayerLook(saved: UserDefaults.standard.data(forKey: "mai.player") ?? Data()).disc)
        let mai = MaiOrchestrator()
        AppDependencyManager.shared.add(dependency: mai)
        NightShift.register(mai.dreams)
        _orchestrator = State(initialValue: mai)
        MaiShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup {
            MainStageView(orchestrator: orchestrator)
                .onChange(of: scenePhase, initial: true) { _, newPhase in
                    orchestrator.send(.scenePhaseChanged(newPhase))
                    if newPhase == .background { NightShift.schedule() }
                }
                #if PERSONAL
                .onOpenURL { if let link = BridgeLink($0) { proposedBridge = link } }
                .alert(item: $proposedBridge) { link in
                    Alert(
                        title: Text("Use this music bridge?"),
                        message: Text("Juju will send searches, song choices and likes to \(link.address.absoluteString). Only connect to a server you trust."),
                        primaryButton: .default(Text("Connect")) { orchestrator.connectBridge(link) },
                        secondaryButton: .cancel()
                    )
                }
                #endif
        }
        .modelContainer(orchestrator.memory.container)
    }

}

/// Asks iOS for a quiet moment at night, while the phone charges. It may or may not come.
private enum NightShift {
    private static let id = "com.mai.agent.dream"

    @MainActor static func register(_ dreams: DreamKeeper) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { task in
            nonisolated(unsafe) let task = task
            MainActor.assumeIsolated {
                schedule()
                let work = Task {
                    await dreams.dream()
                    task.setTaskCompleted(success: !Task.isCancelled)
                }
                task.expirationHandler = { work.cancel() }
            }
        }
    }

    static func schedule() {
        let request = BGProcessingTaskRequest(identifier: id)
        request.requiresExternalPower = true
        request.earliestBeginDate = Calendar.current.nextDate(after: Date(), matching: DateComponents(hour: 1), matchingPolicy: .nextTime)
        try? BGTaskScheduler.shared.submit(request)
    }
}

/// Prints what drawing Mai costs on a real phone. Off unless asked for:
/// `DEVICECTL_CHILD_MAI_METER=1 xcrun devicectl device process launch --console …`
private enum FrameMeter {
    static func start() {
        let costs = Mutex((frames: [Double](), since: ContinuousClock.now))
        CompanionMeter.onFrame = { seconds in
            let line = costs.withLock { costs -> String? in
                costs.frames.append(seconds * 1000)
                let elapsed = costs.since.duration(to: .now) / .seconds(1)
                guard elapsed >= 1 else { return nil }
                let sorted = costs.frames.sorted()
                defer { costs = ([], .now) }
                return String(format: "MAI_METER fps=%.0f gpu_ms median=%.2f p95=%.2f heat=%d", Double(sorted.count) / elapsed,
                              sorted[sorted.count / 2], sorted[Int(Double(sorted.count - 1) * 0.95)], ProcessInfo.processInfo.thermalState.rawValue)
            }
            if let line { print(line) }
        }
    }
}
