import SwiftUI

/// Some services ask for their logo and a way back wherever their songs appear.
struct ServiceCredit: View {
    let track: Track

    var body: some View {
        if track.provider == .spotify, let link = track.link {
            Link(destination: link) {
                Image("SpotifyLogo").resizable().scaledToFit().frame(width: 74)
                    .frame(minWidth: 74, minHeight: 32)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Listen on Spotify")
        }
    }
}
