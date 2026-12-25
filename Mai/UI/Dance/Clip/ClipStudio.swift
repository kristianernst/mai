import AVFoundation
import Photos
import SwiftUI

/// What becomes of a dance: a film that plays at once and can be saved or shared. It's gone when this closes.
@MainActor
@Observable
final class ClipStudio {
    enum Problem: Equatable { case notAllowed, failed }

    let film: URL
    private(set) var player: AVQueuePlayer?
    private(set) var isSaved = false
    /// The film as wide and as tall as it is.
    private(set) var size = CGSize(width: 1080, height: 1920)
    /// Nobody let the microphone hear it.
    private(set) var isSilent = true
    var isLoud = false { didSet { player?.isMuted = !isLoud } }
    private(set) var isSaving = false
    var problem: Problem?

    @ObservationIgnored private var looper: AVPlayerLooper?
    @ObservationIgnored private var isClosed = false

    init(_ film: URL) { self.film = film }

    /// Safe to call again.
    func open() async {
        guard player == nil else { return }
        let asset = AVURLAsset(url: film)
        let shape = try? await asset.loadTracks(withMediaType: .video).first?.load(.naturalSize), hasSound = try? await !asset.loadTracks(withMediaType: .audio).isEmpty
        guard !isClosed, player == nil else { return }
        (size, isSilent) = (shape ?? size, hasSound != true)
        let new = AVQueuePlayer()
        (new.isMuted, new.preventsDisplaySleepDuringVideoPlayback) = (!isLoud, false)
        looper = AVPlayerLooper(player: new, templateItem: AVPlayerItem(asset: asset))
        player = new
    }

    func save() async {
        guard !isSaved, !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else { problem = .notAllowed; return }
        do {
            try await Self.keep(film)
            isSaved = true
        } catch { problem = .failed }
    }

    /// Photos copies the file on a queue of its own.
    @concurrent private static func keep(_ film: URL) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: film, options: nil)
        }
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        player?.pause()
        (player, looper) = (nil, nil)
        try? FileManager.default.removeItem(at: film)
    }
}
