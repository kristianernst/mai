<img src="Mai/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="76" height="76" alt="Mai App Icon">

# Mai

A native iOS autonomous AI music agent built with Apple Liquid Glass, an expressive headphone companion, dynamic album-matched atmospheres, tactile spinning vinyl Now Playing, and live time-synced lyrics.

## Highlights

- **Companion (Home):** Mai's headphone companion floats over a slowly breathing `MeshGradient` dynamically tinted from the playing album's dominant hue — bobbing with cozy `^ ^` eyes, tilting its right ear cup when you hold to speak, and blushing when tapped. A floating Liquid Glass Now Playing pill opens the full vinyl stage or jumps straight to synced lyrics.
- **Now Playing + Synced Lyrics:** Peeking spinning vinyl, 544×544 Retina album sleeves backed by a shared single-flight `ArtworkCache`, interactive scrubber, swipe-to-edit **Up Next** sheet, and Apple Music-style blurred-focus time-synced lyrics powered by LRCLIB (tap any line to seek).
- **On-Device First, Optional Cloud Upgrade:** Runs locally by default using Apple `FoundationModels`, on-device `SpeechAnalyzer` / `SpeechTranscriber`, Apple Neural Voice, and persistent SwiftData taste memory. Sub-second fast paths handle common AirPods/voice commands (`"skip"`, `"more like this"`, `"surprise me"`, `"never play <artist>"`, `"pause"`). Add an optional OpenAI API key in Settings to upgrade curation and voice (microphone audio and CoreMotion/route context always stay on-device).
- **X-Algo Multi-Source Discovery & Multimodal Relevancy:** Combines 4 parallel retrieval pools (core taste, 2-hop out-of-network graph walks, LLM adjacent-scene bridges, and taste-gated fresh releases) scored by a pure-Swift heavy ranker with `0.55^k` author-diversity decay, persistent 14-day exposure cooldown, adaptive exploration bandit temperature, and on-device motion/route/temporal context.
- **Background & Lock Screen Built-In:** Gapless `AVQueuePlayer` pre-buffering + next-track prefetch for YouTube Music, scoped inaudible keep-alive + clean `.duckOthers` handoff for Spotify Connect, Lock Screen artwork & scrubbing (`MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`), off-main-thread serial `AVAudioSession` IPC, and `beginBackgroundTask` protection for in-flight curation.

## Build & Install on iPhone (Free Apple ID Supported)

Requires Xcode with iOS 26+ SDK and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
brew install xcodegen
xcodegen generate
open Mai.xcodeproj
```

1. Select the **Mai** target → **Signing & Capabilities**.
2. Sign in with your free Apple ID under **Team** (no paid Developer Program needed for personal 7-day sideloading; change **Bundle Identifier** if `com.mai.agent` is already claimed).
3. Connect your iPhone over USB, enable **Developer Mode** on iOS if prompted, and press **Cmd+R**.

## Connecting Music Subscriptions

### YouTube Music (Local LAN or Remote 5G via Cloudflare Tunnel)

See [bridge/README.md](bridge/README.md) for full details:

```bash
cd bridge
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
ytmusicapi browser   # optional: connects your personal YouTube Music history & likes

# Local LAN:
uvicorn server:app --host 0.0.0.0 --port 8765

# Or remote 5G HTTPS via Cloudflare Quick Tunnel (generates a random X-Mai-Token in bridge/.env):
./start_tunnel.sh
```

Configure in Mai **Settings → Music → YouTube Music**, or open a one-tap deep link on your iPhone:
```text
mai://configure?url=https://<your-tunnel>.trycloudflare.com&token=<your-token>
```

### Spotify (Native PKCE OAuth, Zero Backend)

1. Create a Personal Tier app at [developer.spotify.com](https://developer.spotify.com/dashboard).
2. Add `mai://spotify-callback` as a **Redirect URI**.
3. Open **Settings → Music → Spotify**, paste your Client ID, and tap **Connect Spotify**.

## Running Tests

```bash
# Swift unit tests (Swift 6 strict concurrency: complete)
xcodegen generate
xcodebuild test -project Mai.xcodeproj -scheme Mai \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro'

# Python bridge tests
cd bridge && .venv/bin/pytest -v test_server.py
```
