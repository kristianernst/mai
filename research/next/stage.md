# A simpler stage

Read /Users/kristianernst/.t3/projects/mai/research/next/SHARED.md first. It has the owner's words, the ground rules, file ownership and contracts. You are the **Stage** agent. Your lab is /tmp/mai-lab-stage. Your simulator is hostId `local`, deviceId `6A297237-DB33-4E8B-A0D4-E67056BDC548` ("Mai Lab Stage"). Open it with the T3 `device_open` tool.

## Goal
Make the main screen simpler and more modern. Point 3 of the owner's message is your brief. Remove more than you add.

## What has to change
- **Sidebar.** The sparkles menu ("Choose a mood") goes, everywhere. Moods stay reachable by asking. Settings becomes **Profile** and moves to the top, where people look first. Under it, only what the current moment needs: Up Next and Lyrics while a song is loaded. Think about what represents Profile best (the person, or Mai's face in the listener's own colours) and about every place the bar lives: the Duo's vertical toolbar, the lower-right controls in open portrait and tabletop, and older iPhones without a sidebar.
- **Composer.** No keyboard icon. A clearly visible, modern input that says **Ask anything** and looks like something you can type in: more presence against the background, the microphone on the right, and a smooth change into typing and listening. Look closely at how the best chat apps do it on iOS 26 and 27, then make it Mai's. Long requests should be able to grow to a few lines. The private session needs another quiet but unmistakable sign, because it used to replace the keyboard icon. The rotating hints ("Try a bit slower") may stay only if they earn their place.
- **Player.** The wand ("More like this") goes. People can say it. Balance the row again so it doesn't look like something is missing. Consider placing the heart next to the title, with previous, play and next centred, but decide with your own eyes on the closed Duo, open in landscape, half-folded, and on a normal iPhone.
- **"Like".** The heart stays and is called Like and Liked. The liked songs live in Profile, built by another agent. After the first heart, it should be clear in one glance where the song went, without a tutorial.
- **Start screen.** Look at everything on it and ask what a first-time user needs. Suggest what to drop, and drop it if you're sure.

## Keep
Everything that works today keeps working: one-handed reach, drafts that survive folding, empty Send closing the keyboard, the found-songs strip above the composer, captions while Mai talks, the source line, bridge recovery, VoiceOver labels and order, Dynamic Type, Reduce Motion, dark mode, touch targets of at least 44 points. A tap on the progress bar still does nothing. Motion is interruptible and starts from where things are.

## How to work
Look before you touch: capture every state on every posture first (idle, typing, listening, thinking, speaking, playing, record, lyrics, queue, found songs, private, error, light and dark). Then change, capture the same states again, and compare side by side. Record the transitions and step through them frame by frame. Do at least two rounds after your first version, and ask yourself each time what could still be removed. Update the verify-mai feature guides in .agents/skills/verify-mai/features where labels or steps changed, and send them to the lead as a patch.

## Deliver
Your files copied into the project once they compile together with the rest, tests for any logic you add, a before/after sheet as a PNG, a short video of the main transitions, and a final message in plain language with absolute links: what you removed, what you changed and why, what the lead has to wire, and one decision you'd like the owner to make, if any.
