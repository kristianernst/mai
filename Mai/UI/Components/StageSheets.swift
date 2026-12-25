import AVKit
import SwiftUI

/// “Send this song to Anna”: the listener picks who, and sends it.
struct ShareSheet: UIViewControllerRepresentable {
    let song: Track

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [song.link as Any? ?? "\(song.playerTitle), \(song.artist)"], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// “Play it in the kitchen” opens the system's list of speakers. It only opens
/// from its own button, so this presses it.
struct SpeakerPicker: UIViewRepresentable {
    @Binding var isOpen: Bool

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = false
        // Only this code presses it. VoiceOver would find a button nobody can see.
        picker.accessibilityElementsHidden = true
        picker.isUserInteractionEnabled = false
        return picker
    }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {
        for view in picker.subviews { (view.isAccessibilityElement, view.accessibilityElementsHidden) = (false, true) }
        guard isOpen else { return }
        Task { @MainActor in
            isOpen = false
            picker.subviews.lazy.compactMap { $0 as? UIButton }.first?.sendActions(for: .touchUpInside)
        }
    }
}
