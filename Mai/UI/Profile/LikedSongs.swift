import SwiftUI

/// The songs with a heart, newest first. Taking a heart back leaves the row where it is
/// until the page is left, so a slip can be put right in the same spot.
@MainActor
@Observable
final class LikedShelf {
    private(set) var songs: [Track] = []
    private var takenBack: Set<Track> = []
    /// Hearts are written down without a cover. Mai's song index often still has it.
    private var covers: [Track: Track] = [:]
    /// Songs from another source can't play until the listener goes back there, so they come last.
    private(set) var source = MusicProviderKind.defaultForBuild

    func canPlay(_ song: Track) -> Bool { song.provider == source }
    func isLiked(_ song: Track) -> Bool { !takenBack.contains(song) }
    func picture(for song: Track) -> Track { covers[song] ?? song }

    func load(from orchestrator: MaiOrchestrator) {
        takenBack.removeAll()
        source = orchestrator.settings.musicProvider
        let all = orchestrator.memory.lovedSongs().filter { orchestrator.sources.supports($0.provider) }
        songs = all.filter(canPlay) + all.filter { !canPlay($0) }
    }

    func toggle(_ song: Track, in orchestrator: MaiOrchestrator) {
        if takenBack.insert(song).inserted {
            orchestrator.removeHeart(song)
        } else {
            takenBack.remove(song)
            orchestrator.addHeart(song)
        }
    }

    func findCover(for song: Track, in catalog: LocalCatalog) async {
        guard song.artworkURL == nil, covers[song] == nil else { return }
        covers[song] = await catalog.recording(id: song.id, provider: song.provider)
    }
}

/// The top of Memory: a few of the liked songs, or all of them where there is room.
struct LikedSongs: View {
    let orchestrator: MaiOrchestrator
    let isWide: Bool
    let isCovered: Bool
    let deletions: Int
    let open: (ProfilePage) -> Void
    let play: (() -> Void) -> Void
    @State private var shelf = LikedShelf()

    var body: some View {
        VStack(spacing: 6) {
            if shelf.songs.isEmpty {
                empty
            } else {
                HStack {
                    heading
                    Spacer(minLength: 12)
                    PlayLiked(orchestrator: orchestrator, shelf: shelf, play: play)
                }
                .padding(.vertical, 6)
                if isWide {
                    ScrollView {
                        LazyVStack(spacing: 2) { rows(shelf.songs[...]) }.padding(.bottom, 24)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .mask { LinearGradient(stops: [.init(color: .black, location: 0.9), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
                } else {
                    VStack(spacing: 2) { rows(shelf.songs.prefix(4)) }
                }
            }
        }
        .padding(.top, 8)
        .onChange(of: isCovered, initial: true) { if !isCovered { shelf.load(from: orchestrator) } }
        .onChange(of: deletions) { shelf.load(from: orchestrator) }
    }

    /// Leads to all of them, unless they are all here.
    private var heading: some View {
        let showsAll = isWide || shelf.songs.count <= 4
        return Button { open(.liked) } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Text("Liked songs").font(.system(.title3, design: .rounded, weight: .bold))
                    if !showsAll { Image(systemName: "chevron.right").font(.subheadline.weight(.bold)).foregroundStyle(.secondary) }
                }
                Text(shelf.songs.count == 1 ? "1 song" : "\(shelf.songs.count) songs").font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(depth: 0.98))
        .allowsHitTesting(!showsAll)
        .accessibilityRemoveTraits(showsAll ? .isButton : [])
        .accessibilityAddTraits(.isHeader)
    }

    private func rows(_ songs: ArraySlice<Track>) -> some View {
        ForEach(songs, id: \.self) { LikedRow(orchestrator: orchestrator, shelf: shelf, song: $0, play: play) }
    }

    private var empty: some View {
        VStack(spacing: 4) {
            LovingMai().frame(height: isWide ? 190 : 150)
            Text("Nothing liked yet").font(.system(.title3, design: .rounded, weight: .bold))
            Text("Tap the heart on a good song and it’s kept here.").font(.subheadline).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: isWide ? .infinity : nil)
        .padding(.bottom, 14)
        .accessibilityElement(children: .combine)
    }
}

private struct PlayLiked: View {
    let orchestrator: MaiOrchestrator
    let shelf: LikedShelf
    let play: (() -> Void) -> Void

    var body: some View {
        if shelf.songs.contains(where: shelf.canPlay) {
            Button { play { orchestrator.send(.playLiked(from: nil)) } } label: { InkLabel(title: "Play all", symbol: "play.fill") }
                .buttonStyle(PressStyle(depth: 0.96))
                .accessibilityLabel("Play all liked songs")
        }
    }
}

private struct LikedRow: View {
    let orchestrator: MaiOrchestrator
    let shelf: LikedShelf
    let song: Track
    let play: (() -> Void) -> Void

    var body: some View {
        let isLiked = shelf.isLiked(song), canPlay = shelf.canPlay(song)
        HStack(spacing: 0) {
            Button { play { orchestrator.send(.playLiked(from: song)) } } label: {
                HStack(spacing: 12) {
                    TrackArtworkView(track: shelf.picture(for: song), vibe: orchestrator.vibe, cornerRadius: 9)
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(song.playerTitle).font(.system(.body, design: .rounded, weight: .semibold))
                        Text(canPlay ? song.artist : "\(song.artist) · \(song.provider.displayName)").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .opacity(isLiked && canPlay ? 1 : 0.5)
                .frame(minHeight: 54)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(depth: 0.98))
            .disabled(!isLiked || !canPlay)
            .accessibilityLabel("Play \(song.playerTitle) by \(song.artist)")
            .accessibilityHint(canPlay ? "" : "Switch to \(song.provider.displayName) to play it")
            Button { shelf.toggle(song, in: orchestrator) } label: {
                Image(systemName: isLiked ? "heart.fill" : "heart")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(isLiked ? AnyShapeStyle(.pink) : AnyShapeStyle(.secondary))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(PressStyle(depth: 0.82))
            .padding(.trailing, -10)
            .accessibilityLabel("Like \(song.playerTitle)")
            .accessibilityValue(isLiked ? "Liked" : "Not liked")
        }
        .task { await shelf.findCover(for: song, in: orchestrator.catalog) }
    }
}

struct LikedSongsPage: View {
    let orchestrator: MaiOrchestrator
    let play: (() -> Void) -> Void
    @State private var shelf = LikedShelf()

    var body: some View {
        List(shelf.songs, id: \.self) { song in
            LikedRow(orchestrator: orchestrator, shelf: shelf, song: song, play: play)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 1, leading: 20, bottom: 1, trailing: 20))
        }
        .listStyle(.plain)
        .safeAreaInset(edge: .bottom) { PlayLiked(orchestrator: orchestrator, shelf: shelf, play: play).padding(.bottom, 8) }
        .onAppear { shelf.load(from: orchestrator) }
    }
}

/// Mai with heart eyes, holding still.
private struct LovingMai: View {
    @AppStorage("mai.companion") private var savedLook = Data()
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let pose = CompanionMotion.Pose(state: .idle, isLoving: true)
            CompanionBody(look: CompanionLook(saved: savedLook), motion: CompanionMotion(still: pose), side: side, tint: .pink,
                          isDark: scheme == .dark, pose: pose)
                .frame(maxWidth: .infinity)
        }
        .accessibilityHidden(true)
    }
}

private extension CompanionMotion {
    convenience init(still pose: Pose) {
        self.init()
        place(pose)
    }
}
