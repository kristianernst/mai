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
    @State private var kind: ClipStudio.Kind? = .clip
    @State private var isPlaying = UIAccessibility.isVideoAutoplayEnabled
    @State private var isHere = false
    @State private var isSharing = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var type

    init(clip: DanceTake, layout: StageLayout, silence: String? = nil, hush: @escaping (Bool) -> Void, again: @escaping () -> Void, close: @escaping () -> Void) {
        (self.layout, self.silence, self.hush, self.again, self.close) = (layout, silence, hush, again, close)
        _studio = State(initialValue: ClipStudio(clip))
    }

    /// A film without notes. It plays and can be shared the way it is.
    init(clip: URL, layout: StageLayout, silence: String? = nil, hush: @escaping (Bool) -> Void, again: @escaping () -> Void, close: @escaping () -> Void) {
        self.init(clip: DanceTake(film: clip, size: .zero), layout: layout, silence: silence, hush: hush, again: again, close: close)
    }

    private var shown: ClipStudio.Kind { kind ?? .clip }

    var body: some View {
        let isWide = layout.split && !layout.stacked
        let stack = isWide ? AnyLayout(HStackLayout(spacing: layout.gap)) : AnyLayout(VStackLayout(spacing: layout.gap))
        stack {
            VStack(spacing: 12) {
                bar
                reel
            }
            .frame(width: isWide ? layout.primary.width : nil, height: layout.stacked ? layout.primary.height : nil)
            controls
                .frame(maxWidth: .infinity, maxHeight: isWide || layout.stacked ? .infinity : nil)
                .opacity(isHere ? 1 : 0)
                .offset(y: isHere || reduceMotion ? 0 : 16)
        }
        .foregroundStyle(.white)
        .background { glow }
        .environment(\.colorScheme, .dark)
        .task(id: phase == .active) { if phase == .active { await studio.open() } }
        .onChange(of: studio.players[.clip] != nil, initial: true) { _, isReady in
            guard isReady, !isHere else { return }
            withAnimation(reduceMotion ? .easeOut(duration: 0.25) : .spring(duration: 0.55, bounce: 0.12)) { isHere = true }
        }
        .onChange(of: running, initial: true) { _, running in
            for (kind, player) in studio.players { if kind == running { player.play() } else { player.pause() } }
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
        .sensoryFeedback(.success, trigger: studio.saved) { $1.count > $0.count }
        .sensoryFeedback(.selection, trigger: kind)
    }

    /// Which one moves right now. Watches for new players as well.
    private var running: ClipStudio.Kind? { isPlaying && phase == .active && studio.players[shown] != nil ? shown : nil }

    // MARK: - Pictures

    private var bar: some View {
        ZStack {
            if studio.kinds.count > 1 {
                Picker("Format", selection: Binding { shown } set: { new in withAnimation(reduceMotion ? nil : MaiTaste.Motion.stage) { kind = new } }) {
                    ForEach(studio.kinds) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 216)
            }
            RoundAction(symbol: "xmark", label: "Close", action: close)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityHint("Deletes everything you haven’t saved")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
    }

    private var reel: some View {
        GeometryReader { geo in
            let size = studio.size, high = min(geo.size.height, (geo.size.width - 40) * size.height / size.width), wide = high * size.width / size.height
            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    ForEach(studio.kinds) { kind in
                        page(kind)
                            .frame(width: wide, height: high)
                            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                            .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.1)) }
                            .scrollTransition(.interactive, axis: .horizontal) { [reduceMotion] page, phase in
                                page.scaleEffect(phase.isIdentity || reduceMotion ? 1 : 0.94).opacity(phase.isIdentity ? 1 : 0.45)
                            }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, max(0, (geo.size.width - wide) / 2), for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
            .scrollPosition(id: $kind)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .frame(height: high)
            .frame(maxHeight: .infinity)
        }
        .scaleEffect(isHere || reduceMotion ? 1 : 1.06)
        .opacity(isHere ? 1 : 0)
    }

    @ViewBuilder
    private func page(_ kind: ClipStudio.Kind) -> some View {
        ZStack {
            Color.white.opacity(0.06)
            if kind == .card, let card = studio.card {
                Image(uiImage: card).resizable().transition(.opacity)
            } else if let player = studio.players[kind] {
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
            } else if studio.missing.contains(kind) {
                Text(kind == .loop ? "Dance a little longer for a loop." : "This one didn’t work out.")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding(28)
            } else {
                ProgressView().tint(.white)
            }
        }
        .animation(.easeOut(duration: 0.3), value: studio.files[kind])
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(describe(kind))
        .accessibilityAddTraits(kind == .card ? .isImage : [.isImage, .startsMediaSession])
        .accessibilityAction(named: isPlaying ? "Pause" : "Play") { if kind != .card { isPlaying.toggle() } }
        .accessibilityAction(named: studio.isLoud ? "Sound off" : "Sound on") { if !studio.isSilent { studio.isLoud.toggle() } }
        .accessibilityHidden(kind != shown)
    }

    private func describe(_ kind: ClipStudio.Kind) -> Text {
        if studio.missing.contains(kind) { return Text(kind == .loop ? "No loop. Dance a little longer for one." : "This one didn’t work out") }
        switch kind {
        case .clip: return Text("Your video, you and Juju dancing")
        case .loop: return Text("Your loop, it goes round without an end")
        case .card: return Text("Your card, a poster of the best moment")
        }
    }

    /// The light of the world they danced in spills onto the wall behind the clip.
    private var glow: some View {
        ZStack {
            Color.black
            EllipticalGradient(colors: [studio.light.opacity(0.34), studio.light.opacity(0.1), .clear], center: UnitPoint(x: 0.5, y: 0.42), startRadiusFraction: 0, endRadiusFraction: 0.62)
                .opacity(isHere ? 1 : 0)
        }
        .ignoresSafeArea()
    }

    // MARK: - What to do with it

    private var controls: some View {
        VStack(spacing: 12) {
            hint
            let isSaved = studio.saved.contains(shown)
            Button { Task { await studio.save(shown) } } label: {
                ZStack {
                    Label(isSaved ? "Saved to Photos" : shown == .card ? "Save picture" : "Save video", systemImage: isSaved ? "checkmark" : "square.and.arrow.down")
                        .contentTransition(.symbolEffect(.replace))
                        .opacity(studio.isSaving ? 0 : 1)
                    if studio.isSaving { ProgressView().tint(.black) }
                }
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(.white.opacity(isSaved ? 0.7 : 1), in: Capsule())
            }
            .buttonStyle(PressStyle(depth: 0.97))
            .disabled(isSaved || studio.isSaving || studio.missing.contains(shown))
            .accessibilityValue(studio.isSaving ? "Saving" : "")
            let row = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            row {
                Button(action: share) {
                    ZStack {
                        Label("Share", systemImage: "square.and.arrow.up").opacity(isSharing ? 0 : 1)
                        if isSharing { ProgressView().tint(.white) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 34)
                }
                .disabled(studio.missing.contains(shown))
                .accessibilityValue(isSharing ? "Getting it ready" : "")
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
            if shown != .card {
                if let hint = studio.hints[shown] {
                    Text("It’s silent. Add “\(hint.song)”\(hint.from.map { " from \($0)" } ?? "") where you post it.").foregroundStyle(.white)
                } else if studio.kinds.count > 1 {
                    Text("It’s silent. Add a song where you post it.").foregroundStyle(.white)
                } else {
                    Text(studio.isSilent ? silence ?? "It has no sound. Juju needs the microphone for that, in Settings." : "Your whole dance, with the sound in the room.").foregroundStyle(.white)
                }
            }
            Text("Nothing is kept unless you save it.").foregroundStyle(.white.opacity(0.66))
        }
        .font(.footnote)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.2), value: shown)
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

    private func share() {
        guard !isSharing else { return }
        isSharing = true
        let kind = shown
        Task {
            defer { isSharing = false }
            guard let file = await studio.file(kind), isHere else { return }
            ClipShare.show(file)
        }
    }
}

/// The system's sheet, with the file itself, so every app that takes videos or pictures is in it.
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
