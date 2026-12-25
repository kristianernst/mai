import SwiftUI

extension CareCard {
    /// What the two buttons open. With the country code, so the helpline answers from abroad, too.
    var call: URL? { dials.flatMap { URL(string: "tel:\($0)") } }
    var callEmergency: URL? { URL(string: "tel:\(emergency)") }
}

/// Someone to talk to, one tap away. It stays until it's put away, because the
/// words above it disappear.
struct CareCardView: View {
    let card: CareCard
    let dismiss: () -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.title).heading(.headline)
                    Text(card.detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                RoundAction(symbol: "xmark", label: card.isDanish ? "Luk" : "Dismiss", size: 13, action: dismiss)
                    .foregroundStyle(.secondary)
                    .padding(.top, -10).padding(.trailing, -8)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons }
                VStack(spacing: 8) { buttons }
            }
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    @ViewBuilder
    private var buttons: some View {
        if card.isUrgent { emergency(isMain: true) }
        if let phone = card.phone, let call = card.call {
            button("\(card.isDanish ? "Ring" : "Call") \(phone)", symbol: "phone.fill", isMain: !card.isUrgent) { openURL(call) }
        }
        if let web = card.web {
            button(web.label, symbol: card.phone == nil ? "globe" : "bubble.left.fill", isMain: card.phone == nil && !card.isUrgent) { openURL(web.url) }
        }
        if !card.isUrgent { emergency(isMain: false) }
    }

    private func emergency(isMain: Bool) -> some View {
        button(card.emergency, symbol: "phone.fill", isMain: isMain) { if let call = card.callEmergency { openURL(call) } }
            .accessibilityLabel("\(card.isDanish ? "Ring" : "Call") \(card.emergency)")
    }

    private func button(_ title: String, symbol: String, isMain: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                // A number that ends in dots helps nobody.
                .lineLimit(1).minimumScaleFactor(0.5)
                .padding(.horizontal, 16)
                .frame(maxWidth: isMain ? .infinity : nil, minHeight: 46)
                .foregroundStyle(isMain ? Color(uiColor: .systemBackground) : MaiTaste.ink(scheme))
                .background(MaiTaste.ink(scheme).opacity(isMain ? 1 : 0.09), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(PressStyle(depth: 0.97))
    }
}
