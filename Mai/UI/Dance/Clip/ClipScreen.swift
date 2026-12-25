import AVFoundation
import SwiftUI

/// What's left of a dance. It plays right away, and one tap keeps it. Gone when this closes, unless it was saved.
struct DanceFinish: View {
    let layout: StageLayout
    /// Why it has no sound, if it was never meant to.
    let silence: String?
    /// Asks the song to be quiet, or to go on.
    let hush: (Bool) -> Void
    let again: () -> Void
    let close: () -> Void
    @State private var studio: ClipStudio
    @State private var isPlaying = UIAccessibility.isVideoAutoplayEnabled
    @State private var isHere = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var type

    init(clip: URL, layout: StageLayout, silence: String? = nil, hush: @escaping (Bool) -> Void, again: @escaping () -> Void, close: @escaping () -> Void) {
        (self.layout, self.silence, self.hush, self.again, self.close) = (layout, silence, hush, again, close)
        _studio = State(initialValue: ClipStudio(clip))
    }

    var body: some View {
        let isWide = layout.split && !layout.stacked
        let stack = isWide ? AnyLayout(HStackLayout(spacing: layout.gap)) : AnyLayout(VStackLayout(spacing: layout.gap))
        stack {
            VStack(spacing: 12) {
                RoundAction(symbol: "xmark", label: "Close", action: close)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityHint("Deletes everything you haven’t saved")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                reel
            }
            .frame(width: isWide ? layout.primary.width : nil, height: layout.stacked ? layout.primary.height : nil)
            controls
                .frame(maxWidth: .infinity, maxHeight: isWide || layout.stacked ? .infinity : nil)
                .opacity(isHere ? 1 : 0)
                .offset(y: isHere || reduceMotion ? 0 : 16)
        }
        .foregroundStyle(.white)
        .background(.black)
        .environment(\.colorScheme, .dark)
        .task(id: phase == .active) { if phase == .active { await studio.open() } }
        .onChange(of: studio.player != nil, initial: true) { _, isReady in
            guard isReady, !isHere else { return }
            withAnimation(reduceMotion ? .easeOut(duration: 0.25) : .spring(duration: 0.55, bounce: 0.12)) { isHere = true }
        }
        .onChange(of: isPlaying && phase == .active && studio.player != nil, initial: true) { _, isRunning in
            if isRunning { studio.player?.play() } else { studio.player?.pause() }
        }
        .onChange(of: studio.isLoud) { _, isLoud in hush(isLoud) }
        .onDisappear { studio.close(); hush(false) }
        .alert(studio.problem == .notAllowed ? "Juju can’t add to Photos" : "That didn’t work", isPresented: Binding { studio.problem != nil } set: { if !$0 { studio.problem = nil } }) {
            if studio.problem == .notAllowed {
                Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(studio.problem == .notAllowed ? "Allow it in Settings, or share the video and save it from there." : "Is there room left on your iPhone? You can also try to share it.")
        }
        .sensoryFeedback(.success, trigger: studio.isSaved) { $1 }
    }

    private var reel: some View {
        GeometryReader { geo in
            let size = studio.size, high = min(geo.size.height, (geo.size.width - 40) * size.height / size.width), wide = high * size.width / size.height
            ScrollView(.horizontal) {
                HStack {
                    page
                        .frame(width: wide, height: high)
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.1)) }
                        .scrollTransition(.interactive, axis: .horizontal) { [reduceMotion] page, phase in
                            page.scaleEffect(phase.isIdentity || reduceMotion ? 1 : 0.94).opacity(phase.isIdentity ? 1 : 0.45)
                        }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, max(0, (geo.size.width - wide) / 2), for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .frame(height: high)
            .frame(maxHeight: .infinity)
        }
        .scaleEffect(isHere || reduceMotion ? 1 : 1.06)
        .opacity(isHere ? 1 : 0)
    }

    private var page: some View {
        ZStack {
            Color.white.opacity(0.06)
            if let player = studio.player {
                ClipPlayer(player: player)
                    .overlay {
                        if !isPlaying {
                            Image(systemName: "play.fill").font(.system(size: 30, weight: .semibold))
                                .frame(width: 76, height: 76)
                                .glassEffect(.regular, in: .circle)
                                .transition(.opacity)
                        }
                    }
                    .contentShape(.rect)
                    .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { isPlaying.toggle() } }
                    .overlay(alignment: .bottomTrailing) { if !studio.isSilent { speaker.padding(14) } }
                    .transition(.opacity)
            } else {
                ProgressView().tint(.white)
            }
        }
        .animation(.easeOut(duration: 0.3), value: studio.player != nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your video, you and Juju dancing")
        .accessibilityAddTraits([.isImage, .startsMediaSession])
        .accessibilityAction(named: isPlaying ? "Pause" : "Play") { isPlaying.toggle() }
        .accessibilityAction(named: studio.isLoud ? "Sound off" : "Sound on") { if !studio.isSilent { studio.isLoud.toggle() } }
    }

    // MARK: - What to do with it

    private var controls: some View {
        VStack(spacing: 12) {
            hint
            Button { Task { await studio.save() } } label: {
                ZStack {
                    Label(studio.isSaved ? "Saved to Photos" : "Save video", systemImage: studio.isSaved ? "checkmark" : "square.and.arrow.down")
                        .contentTransition(.symbolEffect(.replace))
                        .opacity(studio.isSaving ? 0 : 1)
                    if studio.isSaving { ProgressView().tint(.black) }
                }
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(.white.opacity(studio.isSaved ? 0.7 : 1), in: Capsule())
            }
            .buttonStyle(PressStyle(depth: 0.97))
            .disabled(studio.isSaved || studio.isSaving)
            .accessibilityValue(studio.isSaving ? "Saving" : "")
            let row = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            row {
                Button { ClipShare.show(studio.film) } label: { Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 34) }
                Button(action: again) { Label("Dance again", systemImage: "figure.dance").frame(maxWidth: .infinity, minHeight: 34) }
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .font(.system(.subheadline, design: .rounded, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .frame(maxWidth: 440)
    }

    private var hint: some View {
        VStack(spacing: 2) {
            Text(studio.isSilent ? silence ?? "It has no sound. Juju needs the microphone for that, in Settings." : "Your whole dance, with the sound in the room.").foregroundStyle(.white)
            Text("Nothing is kept unless you save it.").foregroundStyle(.white.opacity(0.66))
        }
        .font(.footnote)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var speaker: some View {
        Button { studio.isLoud.toggle() } label: {
            Image(systemName: studio.isLoud ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.system(size: 16, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(studio.isLoud ? "Sound off" : "Sound on")
    }
}

/// The system's sheet, with the file itself, so every app that takes videos is in it.
@MainActor
private enum ClipShare {
    static func show(_ file: URL) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }),
              var top = scene.keyWindow?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        guard !(top is UIActivityViewController) else { return }
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        // An open phone may show it as a popover, which needs to know where from.
        sheet.popoverPresentationController?.sourceView = top.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 120, width: 1, height: 1)
        top.present(sheet, animated: true)
    }
}

/// Plays without controls. A new player only shows once it has a picture, so there's never a black one.
private struct ClipPlayer: UIViewRepresentable {
    let player: AVQueuePlayer

    func makeUIView(context: Context) -> Screen { Screen() }
    func updateUIView(_ view: Screen, context: Context) { view.show(player) }

    final class Screen: UIView {
        private var current: AVPlayerLayer?, ready: NSKeyValueObservation?

        func show(_ player: AVPlayer) {
            guard current?.player !== player else { return }
            let new = AVPlayerLayer(player: player)
            (new.videoGravity, new.frame) = (.resizeAspectFill, bounds)
            layer.insertSublayer(new, at: 0)
            current = new
            ready = new.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
                guard layer.isReadyForDisplay else { return }
                Task { @MainActor in self?.keepOnlyNewest() }
            }
        }

        private func keepOnlyNewest() {
            layer.sublayers?.filter { $0 !== current }.forEach { $0.removeFromSuperlayer() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.sublayers?.forEach { $0.frame = bounds }
            CATransaction.commit()
        }
    }
}
