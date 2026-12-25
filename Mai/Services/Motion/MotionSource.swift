import AVFoundation
import UIKit

/// Where movement comes from: the front camera, or a made-up dancer where there is none.
@MainActor
protocol MotionSource: AnyObject {
    /// Shows what the dancer sees of themselves, mirrored.
    var picture: UIView { get }
    /// Joints as they become known. Ends when the source stops for good.
    func start() async throws -> AsyncStream<MotionSample>
    /// Lets go of the camera at once.
    func stop()
    /// Full pictures for a film, only while somebody asked for one.
    var film: FrameTap? { get set }
    /// The microphone, only for a film. The audio session has to allow it by then.
    var hears: Bool { get set }
    /// The dancer cut out of every picture, only while a stage wants it. Nil costs nothing and changes nothing.
    var space: SpaceFeed? { get set }
}

extension MotionSource {
    /// Deaf unless a source knows how to listen.
    var hears: Bool {
        get { false }
        set {}
    }
    /// Without a cut-out unless a source knows how to make one.
    var space: SpaceFeed? {
        get { nil }
        set {}
    }
}

/// Receives camera pictures on the camera's own queue. It has to be done with each before the next.
protocol FrameTap: AnyObject, Sendable {
    func take(_ picture: CVPixelBuffer, at time: Double)
    /// What the microphone heard, on a queue of its own. `time` is on the same clock as that of the pictures.
    func hear(_ sound: CMSampleBuffer, at time: CMTime)
}

enum CameraAccess: Equatable, Sendable {
    case unasked, allowed, denied
    /// Screen Time or a work profile forbids it. There's nothing to switch on in Settings.
    case restricted
    case missing

    init(_ status: AVAuthorizationStatus, hasCamera: Bool) {
        guard hasCamera else { self = .missing; return }
        switch status {
        case .authorized: self = .allowed
        case .notDetermined: self = .unasked
        case .restricted: self = .restricted
        default: self = .denied
        }
    }
}

/// Asks for the microphone, and only when somebody wants a film.
struct MicrophonePermission: Sendable {
    var ask: @Sendable () async -> Bool

    static let live = MicrophonePermission { await AVCaptureDevice.requestAccess(for: .audio) }
}

/// Asks for the camera, and only when someone is about to dance.
struct CameraPermission: Sendable {
    var current: @Sendable () -> CameraAccess
    var ask: @Sendable () async -> Bool

    static let live = CameraPermission(
        current: { CameraAccess(AVCaptureDevice.authorizationStatus(for: .video), hasCamera: CameraMotionSource.device() != nil) },
        ask: { await AVCaptureDevice.requestAccess(for: .video) }
    )
}
