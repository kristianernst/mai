import SwiftUI

enum ProfileTab: String, CaseIterable { case mai = "Juju", memory = "Memory", music = "Music" }

/// What is one tap deeper than a tab.
enum ProfilePage: Hashable {
    case liked, played, learned, privacy, icon, source(MusicProviderKind)

    var title: String {
        switch self {
        case .liked: "Liked songs"
        case .played: "What you played"
        case .learned: "What Juju remembers"
        case .privacy: "Privacy"
        case .icon: "App icon"
        case .source(let kind): kind.displayName
        }
    }
}

/// Where Profile is open. A heart leads to `.liked`, a sleeping bridge to its own page.
struct ProfilePlace: Equatable {
    var tab = ProfileTab.mai
    var path: [ProfilePage] = []

    static let mai = ProfilePlace()
    /// Liked songs are the first thing in Memory.
    static let liked = ProfilePlace(tab: .memory)
    static let icon = ProfilePlace(path: [.icon])
    static let played = ProfilePlace(tab: .memory, path: [.played])
    static let learned = ProfilePlace(tab: .memory, path: [.learned])
    static let privacy = ProfilePlace(tab: .memory, path: [.privacy])
    static func music(_ source: MusicProviderKind? = nil) -> ProfilePlace {
        ProfilePlace(tab: .music, path: source.map { [.source($0)] } ?? [])
    }
}

/// Making Mai yours, what it remembers, and where the music comes from.
struct ProfileView: View {
    let orchestrator: MaiOrchestrator
    /// Tells whoever presents Profile where it was left, so unfolding the phone can carry on there.
    private let onMove: (ProfilePlace) -> Void
    @State private var place: ProfilePlace
    /// With two halves a page opens in one of them, and the other stays as it is.
    @State private var hasHalves: Bool
    @State private var keyboard: CGFloat = 0
    @State private var goesForward = true
    /// Goes up when something was deleted, so the other half shows it.
    @State private var deletions = 0
    @Namespace private var marks
    @Environment(\.dismiss) private var dismiss
    @Environment(\.hasStageSidebar) private var sidebar
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(orchestrator: MaiOrchestrator, at place: ProfilePlace = .mai, hasHalves: Bool = false, onMove: @escaping (ProfilePlace) -> Void = { _ in }) {
        self.orchestrator = orchestrator
        self.onMove = onMove
        _place = State(initialValue: place)
        _hasHalves = State(initialValue: hasHalves)
    }

    var body: some View {
        NavigationStack(path: Binding { hasHalves ? [] : place.path } set: { if !hasHalves { place.path = $0 } }) {
            GeometryReader { geo in
                let layout = StageLayout(geo) { false }
                if hasHalves, layout.split { halves(layout) } else { single(geo.size) }
            }
            // Typing in one half leaves the other where it is.
            .ignoresSafeArea(.keyboard)
            .background { room }
            .background { ruler }
            .toolbar(sidebar ? .visible : .hidden, for: .navigationBar)
            .toolbar {
                if sidebar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: ProfilePage.self) {
                page($0).background { room }.background { ruler }
                    .navigationTitle($0.title).navigationBarTitleDisplayMode(.inline)
            }
        }
        .background {
            Color.clear.onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { keyboard = $0 > 100 ? $0 : 0 }
        }
        .onChange(of: place) { onMove(place) }
    }

    /// Notices when there is room for two halves. A page on top keeps the view below from
    /// noticing anything, so each has its own.
    private var ruler: some View {
        Color.clear.ignoresSafeArea(.keyboard).onGeometryChange(for: Bool?.self) { geo in
            geo.size.width > 0 ? StageLayout(size: geo.size).split : nil
        } action: { split in
            if let split { settle(hasHalves: split) }
        }
    }

    /// The same room as the stage, on every page.
    private var room: some View { AmbientAtmosphereView(vibe: orchestrator.vibe, state: .idle) }

    // MARK: - Layout

    private func single(_ size: CGSize) -> some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, 20)
            turning { tab in
                ScrollView {
                    VStack(spacing: 0) {
                        lead(tab, isWide: false)
                        rest(tab)
                    }
                    .frame(maxWidth: 440)
                    .frame(maxWidth: .infinity, minHeight: max(0, size.height - 52), alignment: .top)
                    .padding(.horizontal, 20)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .foregroundStyle(MaiTaste.ink(scheme))
    }

    /// One half on each side of the fold.
    private func halves(_ layout: StageLayout) -> some View {
        let axis = layout.stacked ? AnyLayout(VStackLayout(spacing: layout.gap)) : AnyLayout(HStackLayout(spacing: layout.gap))
        return axis {
            VStack(spacing: 0) {
                header
                turning { lead($0, isWide: true).frame(maxWidth: 440, maxHeight: .infinity, alignment: .top) }
            }
            .padding(.horizontal, 24)
            .foregroundStyle(MaiTaste.ink(scheme))
            .frame(width: layout.primary.width, height: layout.primary.height)
            ZStack {
                if let page = place.path.last {
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            RoundAction(symbol: "chevron.left", label: "Back", action: back)
                                .glassEffect(.regular.interactive(), in: .circle)
                            Text(page.title).font(.system(.title3, design: .rounded, weight: .bold)).accessibilityAddTraits(.isHeader)
                            Spacer(minLength: 0)
                        }
                        .frame(height: 52)
                        .padding(.horizontal, 20)
                        self.page(page).safeAreaPadding(.bottom, keyboard)
                    }
                    .frame(maxWidth: 480)
                    .id(page)
                    .transition(.step(from: reduceMotion ? 0 : 26))
                } else {
                    restHalf(layout).foregroundStyle(MaiTaste.ink(scheme)).transition(.step(from: reduceMotion ? 0 : -26))
                }
            }
            .frame(width: layout.secondary.width, height: layout.secondary.height)
        }
    }

    private func restHalf(_ layout: StageLayout) -> some View {
        turning { tab in
            ScrollView {
                rest(tab)
                    .frame(maxWidth: 440)
                    .padding(.horizontal, layout.secondary.width < 340 ? 14 : 24)
                    // Mai stands in the middle. Lists begin at the same height on both sides.
                    .padding(.top, tab == .mai || layout.stacked ? 0 : 52)
                    .frame(maxWidth: .infinity, minHeight: layout.secondary.height, alignment: tab == .mai ? .center : .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var isCovered: Bool { !hasHalves && !place.path.isEmpty }

    @ViewBuilder
    private func lead(_ tab: ProfileTab, isWide: Bool) -> some View {
        switch tab {
        case .mai: CompanionPortrait(orchestrator: orchestrator, isCovered: isCovered).frame(minHeight: 170)
        case .memory: LikedSongs(orchestrator: orchestrator, isWide: isWide, isCovered: isCovered, deletions: deletions, open: open, play: play)
        case .music: SourceCard(orchestrator: orchestrator, kind: orchestrator.settings.musicProvider, open: open, play: play).padding(.top, 14)
        }
    }

    @ViewBuilder
    private func rest(_ tab: ProfileTab) -> some View {
        switch tab {
        case .mai: CompanionChoices(orchestrator: orchestrator, open: open)
        case .memory: MemoryRows(orchestrator: orchestrator, isCovered: isCovered, open: open)
        case .music: OtherSources(orchestrator: orchestrator, open: open, play: play)
        }
    }

    // MARK: - Tabs

    private var header: some View {
        HStack(spacing: 22) {
            HStack(spacing: 22) {
                ForEach(ProfileTab.allCases, id: \.self, content: tab)
            }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isTabBar)
            Spacer(minLength: 0)
            if !sidebar {
                RoundAction(symbol: "xmark", label: "Close", size: 16) { dismiss() }
                    .glassEffect(.regular.interactive(), in: .circle)
            }
        }
        .frame(height: 52)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func tab(_ tab: ProfileTab) -> some View {
        let isSelected = tab == place.tab
        return Button { select(tab) } label: {
            Text(tab.rawValue)
                .font(.system(.title2, design: .rounded, weight: .bold))
                .lineLimit(1).fixedSize()
                .foregroundStyle(isSelected ? .primary : .secondary)
                .frame(minHeight: 44)
                .overlay(alignment: .bottom) {
                    if isSelected { Capsule().frame(width: 20, height: 3).matchedGeometryEffect(id: "mark", in: marks) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func select(_ tab: ProfileTab) {
        guard let from = ProfileTab.allCases.firstIndex(of: place.tab), let to = ProfileTab.allCases.firstIndex(of: tab) else { return }
        goesForward = to > from
        withAnimation(motion) { place = ProfilePlace(tab: tab) }
    }

    private var motion: Animation { reduceMotion ? .easeInOut(duration: 0.2) : MaiTaste.Motion.morph }

    /// A tab comes in from the side it's on. Each keeps its own name, or the one that leaves
    /// would already draw the next one.
    private func turning(@ViewBuilder _ content: @escaping (ProfileTab) -> some View) -> some View {
        ZStack(alignment: .top) {
            ForEach([place.tab], id: \.self) {
                content($0).transition(.step(from: reduceMotion ? 0 : goesForward ? 26 : -26))
            }
        }
    }

    // MARK: - Pages

    private func open(_ page: ProfilePage) {
        if hasHalves { withAnimation(motion) { place.path = [page] } } else { place.path.append(page) }
    }

    private func back() { withAnimation(motion) { _ = place.path.popLast() } }

    private func settle(hasHalves: Bool) {
        self.hasHalves = hasHalves
        // The other half already shows every liked song.
        if hasHalves, place.path.last == .liked { place.path = [] }
    }

    /// Whatever starts music leads to the player.
    private func play(_ start: () -> Void) {
        start()
        dismiss()
    }

    private func page(_ page: ProfilePage) -> some View {
        content(of: page).scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private func content(of page: ProfilePage) -> some View {
        switch page {
        case .liked: LikedSongsPage(orchestrator: orchestrator, play: play)
        case .played: ListeningHistoryView(orchestrator: orchestrator)
        case .learned: LearnedTasteView(orchestrator: orchestrator)
        case .privacy: PrivacyView(orchestrator: orchestrator) { deletions += 1 }
        case .icon: AppIconPage()
        case .source(let kind): MusicSourcePage(orchestrator: orchestrator, kind: kind, play: play)
        }
    }
}

// MARK: - Shared pieces

private extension AnyTransition {
    /// What leaves is gone before what comes can be seen, so words never lie on top of each other.
    static func step(from distance: CGFloat) -> AnyTransition {
        .asymmetric(insertion: .modifier(active: Step(animatableData: 0, start: 0.35, distance: distance), identity: Step(animatableData: 1, start: 0.35, distance: distance)),
                    removal: .modifier(active: Step(animatableData: 0, start: 0.65, distance: 0), identity: Step(animatableData: 1, start: 0.65, distance: 0)))
    }
}

/// Both sides follow the same movement and only show their own part of it. A delay instead would flash.
private struct Step: ViewModifier, Animatable {
    /// 0 is away, 1 is here.
    nonisolated var animatableData: Double
    let start: Double
    let distance: CGFloat

    func body(content: Content) -> some View {
        content.opacity(min(1, max(0, (animatableData - start) / (1 - start)))).offset(x: distance * (1 - animatableData))
    }
}

/// Rows that belong together.
struct ProfileCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    row
                    if row.id != rows.last?.id { Divider().padding(.leading, 16) }
                }
            }
        }
        .background(.primary.opacity(0.055), in: .rect(cornerRadius: 22))
    }
}

struct ProfileRow: View {
    let title: String
    var value = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).fontWeight(.medium)
                Spacer(minLength: 8)
                Text(value).foregroundStyle(.secondary).lineLimit(1)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .fontDesign(.rounded)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(depth: 0.98))
    }
}

/// The one sentence that matters here, and the way to the rest.
struct PrivacyLine: View {
    let text: String
    let open: (ProfilePage) -> Void

    var body: some View {
        Button { open(.privacy) } label: {
            Text("\(Text(text).foregroundStyle(.secondary)) \(Text("Privacy").fontWeight(.semibold))")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(depth: 0.98))
        .accessibilityHint("Opens privacy and your data")
    }
}

/// The one button a card or a list is about.
struct InkLabel: View {
    let title: String
    var symbol: String?
    var isBusy = false
    var fills = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 7) {
            if isBusy { ProgressView().tint(Color(uiColor: .systemBackground)).accessibilityHidden(true) }
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            Text(title)
        }
        .font(.system(.body, design: .rounded, weight: .semibold))
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal, 18)
        .frame(maxWidth: fills ? .infinity : nil, minHeight: fills ? 50 : 44)
        .foregroundStyle(Color(uiColor: .systemBackground))
        .background(MaiTaste.ink(scheme), in: Capsule())
    }
}
