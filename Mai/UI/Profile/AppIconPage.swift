import SwiftUI

/// What Juju looks like on the Home Screen.
enum AppIcon: String, CaseIterable {
    case night, neon, sunny, sky, chirp, candy

    var name: String { rawValue.capitalized }
    var preview: String { "Preview" + name }
    var looks: String {
        switch self {
        case .night: "Stereo under an amber light"
        case .neon: "Stereo under a pink light"
        case .sunny: "Stereo on orange"
        case .sky: "Stereo on blue"
        case .chirp: "Chirp on orange"
        case .candy: "Chirp on pink"
        }
    }

    /// The first one is the app's own and has no other name.
    private var alternate: String? { self == .night ? nil : "Icon" + name }

    @MainActor static var current: AppIcon {
        allCases.first { $0.alternate == UIApplication.shared.alternateIconName } ?? .night
    }

    /// iOS tells the listener about it in its own words.
    @MainActor func use() async -> Bool {
        guard self != .current else { return true }
        return (try? await UIApplication.shared.setAlternateIconName(alternate)) != nil
    }
}

struct AppIconPage: View {
    @State private var chosen = AppIcon.current

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92, maximum: 130), spacing: 18)], spacing: 20) {
                ForEach(AppIcon.allCases, id: \.self, content: button)
            }
            .frame(maxWidth: 440)
            .padding(.horizontal, 24).padding(.vertical, 16)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .sensoryFeedback(.selection, trigger: chosen)
    }

    private func button(_ icon: AppIcon) -> some View {
        let isChosen = icon == chosen
        return Button {
            let before = chosen
            chosen = icon
            Task { if await !icon.use() { chosen = before } }
        } label: {
            VStack(spacing: 8) {
                AppIconPicture(icon: icon)
                    .padding(5)
                    .overlay {
                        RoundedRectangle(cornerRadius: 27, style: .continuous).strokeBorder(.primary, lineWidth: 2.5)
                            .opacity(isChosen ? 1 : 0).scaleEffect(isChosen ? 1 : 0.92)
                    }
                    .animation(.snappy(duration: 0.24), value: isChosen)
                Text(icon.name).font(.system(.footnote, design: .rounded, weight: .semibold)).foregroundStyle(isChosen ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(depth: 0.95))
        .accessibilityLabel(icon.name)
        .accessibilityValue(icon.looks)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

struct AppIconPicture: View {
    let icon: AppIcon

    var body: some View {
        GeometryReader { geo in
            Image(icon.preview).resizable().interpolation(.high)
                .clipShape(RoundedRectangle(cornerRadius: geo.size.width * 0.225, style: .continuous))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
