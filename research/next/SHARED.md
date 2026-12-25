# Next version of Mai: ground rules for every agent

Mai is a native iOS AI DJ: SwiftUI, Swift 6 strict concurrency, iOS 26 target, Xcode 27.2, XcodeGen, a Metal companion called Stereo. Read `README.md`, `taste/DESIGN_TASTE.md`, `assets/companion/README.md` and `.agents/skills/verify-mai/SKILL.md` first.

## What the owner said on 23 December 2026, word for word

> 1) refine auras and quality of genre emplems. need flames and super cool auras that the current doesnt do too great.
>
> 2) explore features, one i have in mind is "dance with me" where you have the phone and it uses your camera to have a mode where u and it dances together xD and it will amp up its moves relative to your moves. but please look into a lot of cool things that might make it go viral or be super useful in general
>
> 3) simplify sidebar. i dont thinkthe "star" modes is meaningful i also think the settings shouldt be all the way down or somthing alike. and perhaps be a better and bigger meny for user customizaiton too. the composer also doenst feel modern. better to remove the keyvoard icon and just have a more visible chat input bar saying ask anything or something like that? the "more like this" on the right side of the player is also not something that i like. its also unclear what "love" means here. and if we include it for a song, then i guess we need to have a "liked" as well..
>
> 4) memorization i guess is also a nice feature to have and is something we can put inside the settings too, meaning here profile i guess, where we have multiple tabs for configuraiton. BUT KEEP IT SIMPLE!!!

Earlier wishes that still hold: "animations has to be perfect", "first class ios app", nothing pointless on screen, movements should feel anatomical, moves stay restrained with rare live accents, and a genre emblem appears once, when a genre is picked.

## Working side by side

- Everything is uncommitted and shared. Don't commit, stash, reset, or delete anything you didn't create.
- Build in your own lab, never in the project root:
  `rsync -a --exclude build --exclude .git --exclude bridge /Users/kristianernst/.t3/projects/mai/ /tmp/mai-lab-NAME/`, then `/opt/homebrew/bin/xcodegen generate` and `xcodebuild -jobs 6 -derivedDataPath /tmp/mai-lab-NAME/DerivedData` there.
- Own only your files (table below). At the end, compare them with the project again, merge anything that changed meanwhile, and copy yours in within one go. New files are fine inside your area. Don't run XcodeGen in the project root, the lead does that.
- Need a change in someone else's file? Describe it in your final message as an exact patch. Don't make it.
- The lead owns the app's brain: `Mai/Services/Agent/**`, `Mai/Services/Audio/**`, `Mai/Services/Music/**`, `Mai/Core/**`, `project.yml`, `README.md`, versions, releases and the owner's phone. Never install on a physical phone.
- A guest copy of the music bridge runs at `http://127.0.0.1:18765` (metadata and streams, no account). Use it, don't stop or restart it. Never touch port 8765, cloudflared or anything in `bridge/`.
- The Mac stays muted. Check `osascript -e 'output muted of (get volume settings)'` before anything that plays, and never unmute it.
- Drive a simulator only through the T3 device tools (`device_open` with the host and device ID in your task, then the `agent-device` command it returns). Never use the simulators called "iPhone Duo", "Mai Dev Tests" or "Mai Unit Tests", or another agent's.
- The computer is shared and was overloaded at 06:15 (load 100 on 24 cores). One `xcodebuild` at a time per agent, always `taskpolicy -b nice -n 20 xcodebuild -jobs 4`, shut down simulators you aren't using, and keep build folders out of watched places. While `pgrep -x LeagueofLegends` finds a process, do no GPU-heavy work at all.
- Keep commands short: split long suites into independent parts and run those side by side. Test what you change, just as thoroughly as usual.
- Privacy is part of the design (GDPR, EU AI Act): everything on the phone by default, ask before using a sensor, say plainly what is AI, infer nothing about a person's identity, health or emotions, and make deleting easy. No personal details in outside requests.
- Write code like the code around it: small, readable, little commentary, no dead code. Text on screen is short, friendly and plain.

## Who owns what

| Agent | Files |
| --- | --- |
| Auras | `Mai/UI/Companion/{Companion.metal, CompanionRenderer.swift, CompanionFrame.swift, CompanionBody.swift}`, `struct ThemeReveal` and its call sites in `CompanionRig.swift` (patch only those lines), `Mai/Resources/Companion/emblems.pack`, `assets/companion/emblems/**`, the emblem parts of `assets/companion/README.md` |
| Dance | New `Mai/UI/Dance/**`, `Mai/Services/Motion/**`, `MaiTests/Dance*`, `research/dance/**`, and `Mai/UI/Companion/CompanionRig.swift` except `ThemeReveal` |
| Stage | `Mai/UI/Views/MainStageView.swift`, `Mai/UI/Components/{StageToolbar, SteeringBar, SongStageCardView, StartMixView, ConversationView, FoundSongs, LyricsStageView}.swift`, `Mai/UI/DesignSystem/**` |
| Profile | New `Mai/UI/Profile/**`, `Mai/UI/Views/{SettingsSheetView, ListeningHistoryView, LearnedTasteView, MusicSourcesView, SpotifyAccountView}.swift`, `Mai/UI/Companion/CompanionStudioView.swift`, `Mai/UI/Player/DiscShelf.swift` |
| Ideas | `research/ideas/**` |

## Contracts between the parts

- **Profile replaces Settings.** Stage presents `ProfileView(orchestrator: orchestrator)` as a sheet, exactly where `SettingsSheetView(orchestrator:)` is presented today, from a button called `Profile`. Until Profile lands, Stage builds against a stub with that name in its lab.
- **"Like", not "love".** The heart stays, the word changes: `Like`, `Liked`, `Liked songs`. The lead changes the spoken lines, Siri phrases and the code behind them. Internal names such as `lovedTrackIDs` can stay.
- **Liked songs can be played.** The lead adds `orchestrator.send(.playLiked(from: Track?))`: nil plays all liked songs, a song starts there and continues with the rest. Profile may assume it exists and use a stub in its lab.
- **The companion's API stays**: `.companionMusic(style:request:selected:trackID:meter:)`. Dance adds one optional environment value for a dance partner. Auras leaves room for it by not renaming `CompanionFrame`'s fields.
- **Live sound** comes from `AudioDirector.visualizerLevels` (bass, mids, treble, 0 to 1, nil when unknown). It is measured only while `watchSound(_:isOn:)` has a watcher.
