import SwiftUI

/// Everything about Mai that can be changed. Mai shows each change as it is made.
struct CompanionChoices: View {
    let orchestrator: MaiOrchestrator
    let open: (ProfilePage) -> Void

    @AppStorage("mai.companion") private var savedLook = Data()
    @AppStorage("mai.player") private var savedDisc = Data()

    private var look: Binding<CompanionLook> {
        Binding { CompanionLook(saved: savedLook) } set: { if let data = try? JSONEncoder().encode($0) { savedLook = data } }
    }
    private var disc: Binding<PlayerLook> {
        Binding { PlayerLook(saved: savedDisc) } set: { if let data = try? JSONEncoder().encode($0) { savedDisc = data } }
    }

    var body: some View {
        VStack(spacing: 8) {
            Picker("Character", selection: look.character) {
                ForEach(CompanionLook.Character.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            colours
            discs
            voice.padding(.top, 6)
            if let chatGPT = orchestrator.chatGPT {
                ChatGPTCard(account: chatGPT, hidesSongs: !orchestrator.settings.musicProvider.service.terms.models).padding(.top, 6)
            }
            PrivacyLine(text: "Juju is an AI with a computer-generated voice.", open: open)
            if let version = appVersion {
                Text(version)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .padding(.bottom, 6)
            }
        }
        .sensoryFeedback(.selection, trigger: look.wrappedValue)
        .sensoryFeedback(.selection, trigger: disc.wrappedValue)
    }

    private var appVersion: String? {
        guard let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else { return nil }
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return build.map { "Juju \(short) (\($0))" } ?? "Juju \(short)"
    }

    private var colours: some View {
        HStack(spacing: 0) {
            ForEach(CompanionLook.Pads.allCases, id: \.self) { pads in
                let isChosen = look.wrappedValue.pads == pads
                let album = orchestrator.vibe.primaryColor.resolve(in: EnvironmentValues())
                let rgb = pads.rgb(SIMD3(album.red, album.green, album.blue))
                Button { look.wrappedValue.pads = pads } label: {
                    Circle()
                        .fill(Color(red: Double(rgb.x), green: Double(rgb.y), blue: Double(rgb.z)))
                        .frame(width: 30, height: 30)
                        .overlay {
                            if pads == .album {
                                Image(systemName: "music.note").font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(rgb.sum() > 1.65 ? Color.black : Color.white)
                            }
                        }
                        .modifier(ChosenRing(isChosen: isChosen))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(pads.name)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Colour")
    }

    private var discs: some View {
        let chosen = disc.wrappedValue.discItem
        return VStack(spacing: 2) {
            HStack(spacing: 0) {
                ForEach(PlayerCatalog.discs) { item in
                    Button { disc.wrappedValue.disc = item.id } label: {
                        CollectibleDisc(id: item.id, label: orchestrator.currentTrack?.labelImage, tint: orchestrator.vibe.primaryColor, angle: 0) {
                            Circle().fill(.primary.opacity(0.07))
                        }
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: 42)
                        .accessibilityHidden(true)      // The button says it.
                        .modifier(ChosenRing(isChosen: item.id == chosen.id))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(item.name)
                    .accessibilityValue(item.looks)
                    .accessibilityAddTraits(item.id == chosen.id ? .isSelected : [])
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Disc behind the cover")
            Text(chosen.story)
                .font(.footnote).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .id(chosen.id).transition(.opacity)
                .frame(maxWidth: .infinity)
                .animation(.easeInOut(duration: 0.2), value: chosen.id)
        }
    }

    // MARK: - Voice

    private var voice: some View {
        @Bindable var settings = orchestrator.settings
        return ProfileCard {
            if settings.hasCloudAPIKey {
                row { Text("Voice"); Spacer(); Text("From OpenAI").foregroundStyle(.secondary) }
            } else {
                row {
                    Menu {
                        Picker("Voice", selection: Binding(get: { settings.djVoice }, set: hear)) {
                            ForEach(DJVoice.allCases) { Text("\($0.name), \($0.accent)").tag($0) }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text("Voice")
                            Spacer(minLength: 8)
                            Text(voiceStatus).lineLimit(1).foregroundStyle(.secondary)
                            Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 50)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Voice")
                    .accessibilityValue(voiceStatus)
                    listen
                }
            }
            Toggle("Talk between songs", isOn: $settings.talksBetweenSongs)
                .fontWeight(.medium).fontDesign(.rounded)
                .padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 50)
            Button { open(.icon) } label: {
                row {
                    Text("App icon")
                    Spacer(minLength: 8)
                    AppIconPicture(icon: .current).frame(width: 30)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(depth: 0.98))
            .accessibilityLabel("App icon")
            .accessibilityValue(AppIcon.current.name)
        }
    }

    /// Mai speaks with the iPhone's own voice until this one is loaded.
    private var voiceStatus: String {
        let voice = orchestrator.settings.djVoice
        return orchestrator.neuralVoice.status == .preparing ? "\(voice.name), getting ready" : voice.name
    }

    private func row(@ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 6, content: content)
            .fontWeight(.medium).fontDesign(.rounded)
            .padding(.horizontal, 16).frame(minHeight: 50)
    }

    private var listen: some View {
        let isSpeaking = orchestrator.state == .speaking
        return RoundAction(symbol: isSpeaking ? "stop.fill" : "speaker.wave.2.fill", label: isSpeaking ? "Stop" : "Hear this voice", size: 15) {
            orchestrator.send(isSpeaking ? .endConversation : .previewVoice)
        }
        .padding(.trailing, -12)
    }

    /// Choosing a voice is hearing it.
    private func hear(_ voice: DJVoice) {
        orchestrator.settings.djVoice = voice
        orchestrator.send(.previewVoice)
    }
}

private struct ChosenRing: ViewModifier {
    let isChosen: Bool

    func body(content: Content) -> some View {
        content.padding(4)
            .overlay { Circle().strokeBorder(.primary, lineWidth: 2).opacity(isChosen ? 1 : 0).scaleEffect(isChosen ? 1 : 0.86) }
            .animation(.snappy(duration: 0.22), value: isChosen)
    }
}
