import SwiftUI

/// Renders album artwork from any music service via the shared `ArtworkCache`
/// (zero flicker when switching surfaces), with a clean procedural sleeve derived from
/// the current vibe palette when artwork is loading or unavailable.
struct TrackArtworkView: View {
    let track: Track?
    let vibe: VibePalette
    var cornerRadius: CGFloat = MaiTaste.Radii.sleeve
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loadedImage: UIImage?

    private var displayedImage: UIImage? {
        if let url = track?.artworkURL, let cached = ArtworkCache.shared.cachedImage(for: url) {
            return cached
        }
        return loadedImage
    }

    var body: some View {
        // Barely rounded where nothing of a cover may be cropped.
        let shape = RoundedRectangle(cornerRadius: track?.provider.service.terms.croppedCovers == false ? min(cornerRadius, 8) : cornerRadius, style: .continuous)

        // The sleeve decides the size. A still from a video is wide, and as part of a
        // stack it would push itself out over the title.
        proceduralSleeve
        .overlay {
            if let uiImage = displayedImage {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .id(track?.artworkURL)
                    .transition(.opacity.animation(.easeInOut(duration: 0.28)))
            }
        }
        // A cover already in memory would otherwise replace the last one in a single frame.
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: track?.artworkURL)
        .clipShape(shape)
        .overlay(
            shape
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            .white.opacity(colorScheme == .dark ? 0.28 : 0.75),
                            .white.opacity(0.06)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .task(id: track?.artworkURL) {
            guard let url = track?.artworkURL else {
                loadedImage = nil
                return
            }
            if let cached = ArtworkCache.shared.cachedImage(for: url) {
                loadedImage = cached
                return
            }
            loadedImage = nil
            let fetched = await ArtworkCache.shared.image(for: url)
            if !Task.isCancelled {
                withAnimation(.easeInOut(duration: 0.28)) {
                    loadedImage = fetched
                }
            }
        }
    }

    private var proceduralSleeve: some View {
        let seedHue = vibe.primaryHue
        let altHue = vibe.secondaryHue
        let isDark = colorScheme == .dark

        return ZStack {
            LinearGradient(
                colors: isDark
                    ? [
                        Color(hue: seedHue, saturation: 0.44, brightness: 0.28),
                        Color(hue: altHue, saturation: 0.50, brightness: 0.16)
                    ]
                    : [
                        Color(hue: seedHue, saturation: 0.26, brightness: 0.96),
                        Color(hue: altHue, saturation: 0.36, brightness: 0.84)
                    ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(hue: seedHue, saturation: 0.34, brightness: isDark ? 0.72 : 1.0).opacity(0.75),
                            Color(hue: altHue, saturation: 0.48, brightness: 0.82).opacity(0.25),
                            .clear
                        ],
                        center: .center,
                        startRadius: 2,
                        endRadius: 110
                    )
                )
                .offset(x: 24, y: -26)
                .blur(radius: 10)

            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                if side > 90 {
                    ZStack {
                        Circle()
                            .stroke(.white.opacity(isDark ? 0.14 : 0.38), lineWidth: 1)
                            .frame(width: side * 0.62, height: side * 0.62)
                        Circle()
                            .stroke(.white.opacity(isDark ? 0.09 : 0.24), lineWidth: 0.8)
                            .frame(width: side * 0.38, height: side * 0.38)
                        Circle()
                            .fill(.white.opacity(isDark ? 0.22 : 0.55))
                            .frame(width: side * 0.07, height: side * 0.07)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            }

            LinearGradient(
                colors: [.white.opacity(isDark ? 0.12 : 0.28), .clear, .clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}
