import AVFoundation
import Photos
import SwiftUI

/// What becomes of a dance: a clip that plays at once, and in the background a file for sharing,
/// a loop and a card. All of it is gone when this closes.
@MainActor
@Observable
final class ClipStudio {
    enum Kind: String, CaseIterable, Identifiable {
        case clip, loop, card
        var id: Self { self }
        var name: LocalizedStringKey {
            switch self {
            case .clip: "Clip"
            case .loop: "Loop"
            case .card: "Card"
            }
        }
        /// The film itself is called “Danced with Juju.mp4”.
        var file: String { self == .card ? "Danced with Juju.jpg" : self == .loop ? "Danced with Juju, loop.mp4" : "Danced with Juju, short.mp4" }
    }
    enum Problem: Equatable { case notAllowed, failed }

    private(set) var players = [Kind: AVQueuePlayer]()
    private(set) var card: UIImage?
    private(set) var files = [Kind: URL]()
    private(set) var saved = Set<Kind>()
    /// Kinds this dance has nothing for, for example a loop when it was over too soon.
    private(set) var missing = Set<Kind>()
    private(set) var light = Color.clear
    private(set) var hints = [Kind: SongHint]()
    /// The film as wide and as tall as it is.
    private(set) var size = ClipSheet.size
    /// Nobody let the microphone hear it.
    private(set) var isSilent = true
    var isLoud = false { didSet { players.values.forEach { $0.isMuted = !isLoud } } }
    private(set) var isSaving = false
    var problem: Problem?
    var kinds: [Kind] { take.notes.isEmpty ? [.clip] : Kind.allCases }

    @ObservationIgnored private let take: DanceTake
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private var loopers = [Kind: AVPlayerLooper]()
    @ObservationIgnored private var plan: (review: DanceReview, cut: DanceReview.Cut)?
    @ObservationIgnored private var waiting = [Kind: [CheckedContinuation<URL?, Never>]]()
    @ObservationIgnored private var isClosed = false
    @ObservationIgnored private var isHandedOver = false
    @ObservationIgnored private var handover: Task<Void, Never>?
    /// Test hook: replaces background rendering for a kind when set.
    @ObservationIgnored var render: ((Kind, URL) async throws -> Void)?

    init(_ take: DanceTake) {
        self.take = take
        folder = take.film.deletingLastPathComponent()
    }

    // MARK: - Making

    /// Safe to call again, for example when the phone took the encoder away in the background.
    func open() async {
        if take.notes.isEmpty, files[.clip] == nil {
            let film = AVURLAsset(url: take.film)
            let shape = try? await film.loadTracks(withMediaType: .video).first?.load(.naturalSize), hasSound = try? await !film.loadTracks(withMediaType: .audio).isEmpty
            guard !isClosed, files[.clip] == nil else { return }
            (size, isSilent) = (shape ?? size, hasSound != true)
            files[.clip] = take.film
            play(AVPlayerItem(asset: film), as: .clip)
        }
        if plan == nil, !take.notes.isEmpty { await start() }
        guard let plan else { return }
        await make(.clip) { [take] file in
            if let render { try await render(.clip, file) }
            else { try await ClipPress.write(take.film, plan.cut, self.painter(plan.cut), to: file) }
        }
        await make(.card) { [take] file in
            if let render { try await render(.card, file) }
            else {
                guard let index = await AuraCard.pick(take.film, plan.review) else { throw ClipPress.Failure.noPicture }
                try AuraCard.save(await AuraCard.make(take.film, plan.review.take, at: index), to: file)
            }
        }
        await make(.loop) { [take] file in
            if let render { try await render(.loop, file) }
            else {
                guard let loop = await ClipSeam.pick(take.film, plan.review) else { throw ClipPress.Failure.noPicture }
                let round = DanceReview.Cut(loop, plan.review.take)
                self.hints[.loop] = SongHint(plan.review, round)
                try await ClipSeam.write(take.film, loop, plan.review.take, self.painter(round), to: file)
            }
        }
        tidy()
    }

    private func start() async {
        let take = take
        let (review, cut) = await Self.watch(take)
        let scene = review.take.notes[review.take.index(at: cut.film(cut.length * 0.7))].scene
        light = Color(cgColor: CGColor(srgbRed: scene.light.red, green: scene.light.green, blue: scene.light.blue, alpha: 1))
        hints[.clip] = SongHint(review, cut)
        guard let (asset, video) = try? await ClipPress.preview(take.film, cut, painter(review, cut)), !isClosed else { return }
        let item = AVPlayerItem(asset: asset)
        item.videoComposition = video
        play(item, as: .clip)
        plan = (review, cut)
    }

    @concurrent private static func watch(_ take: DanceTake) async -> (DanceReview, DanceReview.Cut) {
        let review = DanceReview(take)
        return (review, review.clip())
    }

    private func painter(_ cut: DanceReview.Cut) -> ClipPainter { painter(plan!.review, cut) }
    private func painter(_ review: DanceReview, _ cut: DanceReview.Cut) -> ClipPainter { ClipPainter.make(review, cut) }

    private func make(_ kind: Kind, _ work: (URL) async throws -> Void) async {
        guard files[kind] == nil, !missing.contains(kind), !isClosed, !Task.isCancelled else { return }
        let file = folder.appending(path: kind.file)
        do {
            try await work(file)
            guard !isClosed else { try? FileManager.default.removeItem(at: file); return }
            files[kind] = file
            answer(kind)
            switch kind {
            // On its own, or whoever wants to share would wait for the player.
            case .clip:
                handover?.cancel()
                handover = Task { await handOver(to: file); tidy() }
            case .loop: play(AVPlayerItem(url: file), as: .loop)
            case .card: card = UIImage(contentsOfFile: file.path)
            }
        } catch {
            // In the background the encoder is off limits. There's another chance later.
            guard !Task.isCancelled, !isClosed, UIApplication.shared.applicationState == .active else { return }
            missing.insert(kind)
            answer(kind)
        }
    }

    private func answer(_ kind: Kind) { waiting.removeValue(forKey: kind)?.forEach { $0.resume(returning: files[kind]) } }

    /// Once everything is made and nobody plays it any more, the rest of the dance goes.
    private func tidy() {
        guard !isClosed, !take.notes.isEmpty, Kind.allCases.allSatisfy({ files[$0] != nil || missing.contains($0) }), files[.clip] != nil, isHandedOver else { return }
        try? FileManager.default.removeItem(at: take.film)
    }

    // MARK: - Playing

    private func play(_ item: AVPlayerItem, as kind: Kind) {
        let player = AVQueuePlayer()
        (player.isMuted, player.preventsDisplaySleepDuringVideoPlayback) = (!isLoud, false)
        loopers[kind] = AVPlayerLooper(player: player, templateItem: item)
        players[kind] = player
    }

    /// The finished file takes over from the film between two rounds, where nobody can see it.
    private func handOver(to file: URL) async {
        guard let old = players[.clip], let looper = loopers[.clip] else { return }
        let new = AVQueuePlayer()
        (new.isMuted, new.preventsDisplaySleepDuringVideoPlayback) = (true, false)
        let next = AVPlayerLooper(player: new, templateItem: AVPlayerItem(url: file))
        for _ in 0..<100 where !isClosed && new.currentItem?.status != .readyToPlay {
            guard (try? await Task.sleep(for: .milliseconds(20))) != nil else { return }
        }
        let rounds = looper.loopCount
        while !isClosed, looper.loopCount == rounds, old.rate > 0 {
            guard (try? await Task.sleep(for: .milliseconds(8))) != nil else { return }
        }
        guard !isClosed else { return }
        if old.rate > 0 { new.play() } else { await new.seek(to: old.currentTime(), toleranceBefore: .zero, toleranceAfter: .zero) }
        guard !isClosed else { new.pause(); return }
        (loopers[.clip], players[.clip], isHandedOver) = (next, new, true)
        old.pause()
    }

    // MARK: - Keeping

    /// The file as soon as there is one.
    func file(_ kind: Kind) async -> URL? {
        if let file = files[kind] { return file }
        guard !missing.contains(kind), !isClosed else { return nil }
        return await withCheckedContinuation { waiting[kind, default: []].append($0) }
    }

    func save(_ kind: Kind) async {
        guard !saved.contains(kind), !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        guard let file = await file(kind) else { return }
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else { problem = .notAllowed; return }
        do {
            try await Self.keep(file, isVideo: kind != .card)
            saved.insert(kind)
        } catch { problem = .failed }
    }

    /// Photos copies the file on a queue of its own.
    @concurrent private static func keep(_ file: URL, isVideo: Bool) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: isVideo ? .video : .photo, fileURL: file, options: nil)
        }
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        handover?.cancel()
        handover = nil
        players.values.forEach { $0.pause() }
        (players, loopers) = ([:], [:])
        waiting.values.joined().forEach { $0.resume(returning: nil) }
        waiting = [:]
        for file in Array(files.values) + [take.film] { try? FileManager.default.removeItem(at: file) }
    }
}
