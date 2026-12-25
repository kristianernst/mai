import CoreImage
import SwiftUI

/// A clip is 1080 x 1920, whatever the phone's shape. Points here have y down.
enum ClipSheet {
    static let size = CGSize(width: 1080, height: 1920)
    static let rate = 30.0
    /// What TikTok, Reels and Shorts all leave free of their own buttons and captions: a wide part, and a
    /// narrower one below it next to the buttons. Sources are in research/space/VIRAL.md.
    static let top = CGRect(x: 120, y: 288, width: 768, height: 552), low = CGRect(x: 120, y: 840, width: 660, height: 408)
}

/// Everything that's written on a clip, drawn once.
struct ClipWords: @unchecked Sendable {
    /// The name of an aura and its song. Its letters go from `left` to `right`, around `middle` with y down.
    struct Title { var name: CIImage, song: CIImage?, glow: CIColor, left: CGFloat, right: CGFloat, middle: CGFloat }

    /// The law asks for something like it, and it's fair. It also says who's dancing, without a logo.
    static let note = "Space and Juju are computer-generated"

    /// Words in a picture as large as the clip, inside `box`.
    @MainActor
    static func draw(_ words: some View, in box: CGRect, _ alignment: Alignment) -> CIImage? {
        let size = ClipSheet.size
        let renderer = ImageRenderer(content: words
            .frame(width: box.width, height: box.height, alignment: alignment)
            .padding(EdgeInsets(top: box.minY, leading: box.minX, bottom: size.height - box.maxY, trailing: size.width - box.maxX))
            // The clip looks the same whatever text size its maker reads with.
            .environment(\.dynamicTypeSize, .large)
            .environment(\.colorScheme, .dark)
            .environment(\.layoutDirection, .leftToRight))
        renderer.scale = 1
        return renderer.cgImage.map { CIImage(cgImage: $0) }
    }

    /// In the middle of the picture above their head, or across their hips if somebody is that tall.
    static let high = CGRect(x: 192, y: ClipSheet.top.minY, width: 696, height: 122), low = CGRect(x: 120, y: 980, width: 660, height: 122)

    @MainActor
    static func title(_ scene: DanceTake.Scene, isLow: Bool = false) -> Title? {
        let box = isLow ? low : high
        guard let aura = scene.aura, let name = draw(ClipName(text: aura), in: box, .top) else { return nil }
        let song = scene.song.isEmpty ? nil : draw(ClipSong(song: scene.song, artist: scene.artist), in: box, .top)
        let ink = name.inkedBox
        return Title(name: name, song: song, glow: scene.light, left: ink.minX, right: ink.maxX, middle: ink.midY)
    }

    /// The small print. `spot` comes from `ClipCamera.quietSpot`.
    @MainActor
    static func credit(in spot: CGRect, isInSpace: Bool = true) -> CIImage? { draw(ClipCredit(isInSpace: isInSpace), in: spot, .bottomLeading) }
}

extension DanceTake.Scene {
    /// The light of this world, as bright as it gets.
    var light: CIColor {
        let c = glow / max(glow.max(), 0.001)
        return CIColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!) ?? .white
    }
}

/// White letters that can be read on anything, without a box behind them.
struct Legible: ViewModifier {
    func body(content: Content) -> some View {
        content
            .foregroundStyle(.white)
            // As one, or the shadow of one line would fall on the next.
            .compositingGroup()
            .shadow(color: .black.opacity(0.5), radius: 4)
            .shadow(color: .black.opacity(0.5), radius: 24)
    }
}

struct ClipName: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 66, weight: .semibold).width(.expanded))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .modifier(Legible())
    }
}

struct ClipSong: View {
    let song: String, artist: String
    var body: some View {
        // One line, so it stays clear of their head.
        Text("\(Text(song).fontWeight(.semibold))\(artist.isEmpty ? "" : "  \(artist)")")
            .font(.system(size: 32, weight: .regular))
            .lineLimit(1)
            .modifier(Legible())
            .padding(.top, 80)
    }
}

struct ClipCredit: View {
    var isInSpace = true
    /// Two lines, so it fits next to somebody's legs.
    nonisolated static let size = CGSize(width: 282, height: 72)

    var body: some View {
        // Without space there's only Juju to explain.
        Text(isInSpace ? "Space and Juju are\ncomputer-generated" : "Juju is\ncomputer-generated")
            .font(.system(size: 29, weight: .semibold, design: .rounded))
            .fixedSize()
            .modifier(Legible())
    }
}
