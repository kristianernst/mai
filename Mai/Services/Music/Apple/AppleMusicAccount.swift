import Foundation
import struct MusicKit.MusicAuthorization
import struct MusicKit.MusicSubscription
import Observation
import UIKit

/// The listener's Apple Music. iOS keeps the account and the permission. Juju only knows whether it may play.
@MainActor
@Observable
final class AppleMusicAccount: MusicAccount {
    enum Stage: Equatable {
        case unasked, asking, refused, restricted, offline, ready
        /// Apple can offer one.
        case noSubscription(canSubscribe: Bool)
        /// The Music app has something to show first.
        case needsVisit
    }

    /// What iOS says. Tests answer for it.
    struct Gate {
        var permission: () -> MusicAuthorization.Status = { MusicAuthorization.currentStatus }
        var ask: () async -> MusicAuthorization.Status = { await MusicAuthorization.request() }
        var subscription: () async throws -> (canPlay: Bool, canSubscribe: Bool) = {
            #if targetEnvironment(simulator) && DEBUG
            // Nobody can subscribe in the simulator, and its player makes no sound anyway.
            return (true, false)
            #else
            let subscription = try await MusicSubscription.current
            return (subscription.canPlayCatalogContent, subscription.canBecomeSubscriber)
            #endif
        }
    }

    private(set) var stage: Stage
    private let gate: Gate
    private let defaults: UserDefaults
    private let onLeave: @MainActor () -> Void
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var checkedSinceLaunch = false
    /// The connection somebody asked for. Whoever comes meanwhile waits for the same answer.
    @ObservationIgnored private var attempt: Task<Bool, Never>?

    // The old preference stored false for disconnected and true for ready.
    // Permission alone cannot promise a subscription on the next launch.
    private enum Connection: Int { case disconnected, ready, pending }
    private static let key = "mai.appleMusic"
    private var connection: Connection? {
        didSet { defaults.set(connection?.rawValue, forKey: Self.key) }
    }

    init(gate: Gate = Gate(), defaults: UserDefaults = .standard, onLeave: @escaping @MainActor () -> Void = {}) {
        (self.gate, self.defaults, self.onLeave) = (gate, defaults, onLeave)
        let saved = (defaults.object(forKey: Self.key) as? NSNumber).flatMap { Connection(rawValue: $0.intValue) }
        connection = saved
        stage = saved == .disconnected ? .unasked : Self.obstacle(gate.permission()) ?? (saved == .ready ? .ready : .unasked)
    }

    var status: AccountStatus {
        let connect = "Connect Apple Music"
        return switch stage {
        case .ready: AccountStatus(health: .ready, text: "Connected")
        case .unasked, .asking:
            AccountStatus(health: .open, text: stage == .asking ? "Connecting…" : connect, headline: connect, advice: "Use your Apple Music subscription to play a mix built around your favourites.",
                          step: .connect(stage == .asking ? "Connecting…" : connect), isBusy: stage == .asking)
        case .refused:
            AccountStatus(health: .trouble, text: "Juju isn’t allowed to use Apple Music", headline: "Apple Music is off", advice: "Switch on Media & Apple Music for Juju in Settings.",
                          step: .visit("Open Settings", URL(string: UIApplication.openSettingsURLString)!))
        case .restricted: AccountStatus(health: .trouble, text: "Apple Music isn’t allowed on this iPhone", headline: "Apple Music is off", advice: "This iPhone doesn’t let apps use it.")
        case .noSubscription(let canSubscribe):
            AccountStatus(health: .trouble, text: "No Apple Music subscription found", headline: "No subscription", advice: "We couldn’t find an Apple Music subscription for this Apple Account.",
                          step: canSubscribe ? .page("See Apple’s offer") : nil)
        case .needsVisit:
            AccountStatus(health: .trouble, text: "Open the Music app once first", headline: "Open Music once", advice: "It has something to show you before other apps may play from it.",
                          step: .visit("Open Music", URL(string: "music://")!, otherwise: URL(string: "https://apps.apple.com/app/id1108187390")))
        case .offline:
            AccountStatus(health: .trouble, text: "Can’t reach Apple Music", headline: "Can’t reach Apple Music", advice: "Check your connection and try again.",
                          step: .connect("Try again"))
        }
    }

    /// Only a request made on screen can bring up the permission sheet.
    func isReady(onScreen: Bool) async -> Bool {
        if stage == .ready, checkedSinceLaunch, gate.permission() == .authorized { return true }
        if attempt == nil {
            // Whoever disconnected has to connect again themselves.
            guard connection != .disconnected else { return false }
            if stage == .unasked, onScreen { return await connect() }
        }
        await refresh()
        // Somebody may be connecting, or have started to during the refresh.
        if let attempt { return await answer(of: attempt) }
        return stage == .ready
    }

    func connect() async -> Bool {
        if let attempt { return await answer(of: attempt) }
        let wasReady = stage == .ready
        revision &+= 1
        let request = revision
        stage = .asking
        let started = Task {
            let isReady = await ask(wasReady: wasReady, request: request)
            if request == revision { attempt = nil }
            return isReady
        }
        attempt = started
        return await answer(of: started)
    }

    /// Leaving still counts between Apple's answer and whoever waited for it.
    private func answer(of attempt: Task<Bool, Never>) async -> Bool {
        let connected = await attempt.value
        return connected && stage == .ready
    }

    private func ask(wasReady: Bool, request: Int) async -> Bool {
        guard request == revision else { return false }
        let current = gate.permission()
        let answer = current == .notDetermined ? await gate.ask() : current
        guard request == revision else { return false }
        return await check(answer, wasReady: wasReady, request: request)
    }

    func refresh() async {
        guard connection != .disconnected || attempt != nil else { return }
        let current = gate.permission()
        // The permission sheet itself makes Juju active again. Let connect finish.
        if stage == .asking, current != .denied && current != .restricted { return }
        if stage == .unasked, connection == nil, current == .authorized || current == .notDetermined { return }
        revision &+= 1
        attempt = nil
        _ = await check(current, wasReady: stage == .ready, request: revision)
    }

    func leave() {
        revision &+= 1
        attempt = nil
        connection = .disconnected
        stage = .unasked
        onLeave()
    }

    private static func obstacle(_ permission: MusicAuthorization.Status) -> Stage? {
        switch permission {
        case .authorized: nil
        case .denied: .refused
        case .restricted: .restricted
        default: .unasked
        }
    }

    private func check(_ permission: MusicAuthorization.Status, wasReady: Bool, request: Int) async -> Bool {
        let next: Stage
        if let obstacle = Self.obstacle(permission) {
            next = obstacle
        } else {
            do {
                let subscription = try await gate.subscription()
                next = subscription.canPlay ? .ready : .noSubscription(canSubscribe: subscription.canSubscribe)
            } catch MusicSubscription.Error.privacyAcknowledgementRequired {
                next = .needsVisit
            } catch MusicSubscription.Error.permissionDenied {
                next = .refused
            } catch {
                // A hiccup is no reason to stop what worked a minute ago.
                next = wasReady ? .ready : .offline
            }
        }
        guard request == revision else { return false }
        // Permission might have changed while MusicKit was checking the subscription.
        stage = permission == .authorized ? Self.obstacle(gate.permission()) ?? next : next
        checkedSinceLaunch = true
        connection = stage == .ready ? .ready : .pending
        return stage == .ready
    }
}
