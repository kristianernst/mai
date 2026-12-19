import SwiftUI

/// Codified visual taste tokens for Mai:
/// Apple Music (iOS 26/27 Liquid Glass) × OpenAI Voice serenity × Teenage Engineering tactile warmth.
enum MaiTaste {
    enum Typography {
        static let trackTitle = Font.system(size: 24, weight: .semibold, design: .rounded)
        static let trackArtist = Font.system(size: 16, weight: .medium, design: .default)
        static let miniTitle = Font.system(size: 14, weight: .semibold, design: .rounded)
        static let miniArtist = Font.system(size: 12, weight: .regular, design: .default)
        static let lyricActive = Font.system(size: 28, weight: .bold, design: .rounded)
        static let lyricInactive = Font.system(size: 24, weight: .semibold, design: .rounded)
        static let timecode = Font.system(size: 11, weight: .medium, design: .monospaced)
    }

    enum Radii {
        static let sleeve: CGFloat = 28
        static let miniSleeve: CGFloat = 11
        static let companionBody: CGFloat = 82
    }

    enum Spacing {
        static let screenHorizontal: CGFloat = 22
        static let dockButtonGap: CGFloat = 20
        static let topBarTop: CGFloat = 10
    }

    enum Motion {
        static let morph = Animation.spring(duration: 0.46, bounce: 0.22)
        static let lyricScroll = Animation.spring(duration: 0.52, bounce: 0.14)
    }
}
