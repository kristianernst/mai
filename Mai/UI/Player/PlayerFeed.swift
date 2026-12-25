import Foundation
import QuartzCore
import Synchronization

/// Holds the newest scene until the GPU can take it. If frames come faster than
/// they can be drawn, older ones are dropped and the last one always arrives.
final class PlayerFeed: @unchecked Sendable {
    private struct State {
        var pending: PlayerScene?
        var inFlight = 0
        var isOpen = true
        var hasShown = false
    }

    private let layer: CAMetalLayer
    private let renderer: PlayerRenderer
    private let state = Mutex(State())
    private let onFirstFrame: @MainActor () -> Void

    init(layer: CAMetalLayer, renderer: PlayerRenderer, onFirstFrame: @escaping @MainActor () -> Void) {
        self.layer = layer
        self.renderer = renderer
        self.onFirstFrame = onFirstFrame
    }

    func post(_ scene: PlayerScene) {
        let starts = state.withLock { state in
            guard state.isOpen else { return false }
            state.pending = scene
            guard state.inFlight < 2 else { return false }
            state.inFlight += 1
            return true
        }
        if starts { renderer.queue.async { self.render() } }
    }

    func close() { state.withLock { $0.isOpen = false; $0.pending = nil } }

    private func render() {
        let scene = state.withLock { state in
            defer { state.pending = nil }
            if state.pending == nil { state.inFlight -= 1 }
            return state.pending
        }
        guard let scene else { return }
        autoreleasepool {
            guard let drawable = layer.nextDrawable() else {
                state.withLock { $0.inFlight -= 1 }
                return
            }
            renderer.draw(scene, into: drawable) { [weak self] timing in
                #if PLAYER_LAB
                PlayerProbe.shared.add(timing)
                #endif
                self?.finish()
            }
        }
    }

    private func finish() {
        let (again, isFirst) = state.withLock { state in
            let isFirst = !state.hasShown
            state.hasShown = true
            if state.pending != nil { return (true, isFirst) }
            state.inFlight -= 1
            return (false, isFirst)
        }
        if isFirst { Task { @MainActor in onFirstFrame() } }
        if again { renderer.queue.async { self.render() } }
    }
}

#if PLAYER_LAB
/// Real frame times for the lab. Not compiled into the app.
final class PlayerProbe: Sendable {
    static let shared = PlayerProbe()
    private let samples = Mutex<[PlayerRenderer.Timing]>([])
    func add(_ timing: PlayerRenderer.Timing) { samples.withLock { $0.append(timing) } }
    private let composed = Mutex<[Double]>([])
    func compose(_ seconds: Double) { composed.withLock { $0.append(seconds) } }
    func takeComposed() -> [Double] { composed.withLock { defer { $0 = [] }; return $0 } }
    func take() -> [PlayerRenderer.Timing] { samples.withLock { defer { $0 = [] }; return $0 } }
}
#endif
