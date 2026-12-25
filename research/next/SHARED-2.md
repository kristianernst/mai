# Juju: ground rules for every agent, afternoon of 23 December 2026

Juju (called Mai until today, and still Mai in the code) is a native iOS AI DJ: SwiftUI, Swift 6 strict concurrency, iOS 26 target, Xcode 27.2, XcodeGen, a Metal companion called Stereo (or Chirp). Version 0.8.0 is on the owner's phone. Read `README.md`, `taste/DESIGN_TASTE.md` and `.agents/skills/verify-mai/SKILL.md` first.

## What the owner wants from everything

"First class ios app." "Animations has to be perfect." "KEEP IT SIMPLE!!!" Nothing pointless on screen. Movements feel anatomical. Text is short, friendly and plain.

## Working side by side

- Everything is uncommitted and shared. Don't commit, stash, reset, or delete anything you didn't create.
- Build in your own lab, never in the project root:
  `rsync -a --exclude build --exclude .git --exclude bridge /Users/kristianernst/.t3/projects/mai/ /tmp/juju-lab-NAME/`, then `/opt/homebrew/bin/xcodegen generate` and `xcodebuild … -derivedDataPath /tmp/juju-lab-NAME/DerivedData` there. If you have an older lab, refresh it from the project first.
- Own only your files (table below). At the end, compare them with the project again, merge anything that changed meanwhile, and copy yours in within one go, only when they compile together with the rest. New files are fine inside your area. Don't run XcodeGen in the project root, the lead does that.
- Need a change in someone else's file? Write it as an exact patch in your handover. Don't make it.
- Never install on a physical phone, and never touch port 8765, cloudflared or anything in `bridge/`. For music data use the guest copy of the bridge at `http://127.0.0.1:18766` (metadata and streams, no account). Don't stop it.
- The Mac stays muted. Check `osascript -e 'output muted of (get volume settings)'` before anything that could play, and never unmute it. Write speech and sound to files.
- Drive a simulator only through the T3 device tools (`device_open` with the host and device ID in your task, then the `agent-device` command it returns). Use only the simulator you were given.
- The computer is shared by six agents. One `xcodebuild` at a time each, always `taskpolicy -b nice -n 20 xcodebuild -jobs 4`. Shut your simulator down when you don't need it. While `pgrep -x LeagueofLegends` finds a process, do no GPU-heavy work at all.
- Apple's on-device models (language and speech) are one copy for the whole Mac. If a result is slow or odd, run it again alone before you believe it.
- Keep commands short: split long suites into independent parts and run those side by side. A script you write should finish in about a minute, unless a longer run is needed for a reliable answer. Test what you change, just as thoroughly as usual.
- Write code like the code around it: small, readable, little commentary, no dead code.

## Privacy is part of the design (GDPR, EU AI Act)

Everything on the phone by default. Ask before using a sensor or downloading a model. Say plainly what is AI. Infer nothing about identity, health, emotions, beliefs or who else is in the room. Make seeing, correcting and deleting easy. Sound and pictures are dropped as soon as they've been understood. No personal details, project names or secrets in outside requests. Spotify's catalogue may not train anything or be given to a model.

## Who owns what

| Agent | Files |
| --- | --- |
| Names (Astra 5) | `Mai/Services/Voice/{SpeechTranscription, VoiceInputEngines}.swift`, new `Mai/Services/Voice/Names/**`, `MaiTests/SpokenName*`, `research/dictation/**` |
| Dreaming (Astra 6) | New `Mai/Core/Memory/Dream/**`, `MaiTests/Dream*`, `research/dreaming/**` |
| The mind (Astra 3) | `Mai/Services/Agent/{Crate, MoodShelf, RecordShop, Topic, Crowd}.swift`, `Mai/Core/Ranking/{DJCandidateRanker, DirectionFit, RequestedSet, LocalTasteModel}.swift`, `Mai/Core/Songs/**`, their tests, `research/dj/mind/**` |
| Moves (Opus 2) | `Mai/UI/Companion/{CompanionRig, CompanionPartner, DanceMoment}.swift`, new `Mai/UI/Companion/Moves/**`, `Mai/Services/Motion/**`, `Mai/UI/Dance/{DanceFloor, DanceSpot, DanceSession, DanceView, DanceScreens}.swift`, `Mai/UI/Components/CompanionMotion.swift`, `MaiTests/Dance*`, `research/dance/**`, `assets/companion/checks/**` |
| Effects (Opus 1) | `Mai/UI/Companion/{Companion.metal, Companion.h, Aura.metal, CompanionRenderer, CompanionBody, CompanionFrame}.swift` and headers, new `Mai/UI/Companion/Effects/**`, `Mai/UI/Dance/{DanceStage, DanceFilm}.swift`, `struct ThemeReveal` in `CompanionRig.swift` (patch only those lines), `assets/companion/emblems/**`, `MaiTests/Effects*`, `research/effects/**` |
| The lead | Everything else, above all `MaiOrchestrator.swift`, `CloudAPIAgent.swift`, `TasteMemory.swift`, `Direction.swift`, `ListeningLimits.swift`, `AudioDirector.swift`, Profile, `project.yml`, `README.md`, versions, releases and the owner's phone |

## The contract between Moves and Effects

It's in the project already, so start from a fresh copy.

- `DanceMoment` (`Mai/UI/Companion/DanceMoment.swift`) says what the dancer is doing: a kind, an id that changes for every new one, age, progress, strength, side and place. `CompanionRig.moment` publishes the current one and `CompanionRig.heat` (0 to 1) how worked up the dance is, on the main stage and in Dance with me. **Moves fills both in, Effects reads them.** Neither renames them.
- Effects remembers earlier moments itself, so dust can still settle while the next move begins.
- `DanceFloor.body` has the joints of the person in the last picture, for light that follows their hands. It's nil when nobody's there. Nothing of it is stored.
- The scripts that list Companion files by name (`research/dance/bench/*.sh`, `assets/companion/checks/check.sh`, `assets/companion/emblems/film.sh`) need `DanceMoment.swift` too. Each fixes its own.
