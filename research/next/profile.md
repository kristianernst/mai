# Profile, one simple place

Read /Users/kristianernst/.t3/projects/mai/research/next/SHARED.md first. It has the owner's words, the ground rules, file ownership and contracts. You are the **Profile** agent. Your lab is /tmp/mai-lab-profile. Your simulator is hostId `local`, deviceId `A2661C51-377E-4F59-B3C4-A79EA514E1AC` ("Mai Lab Profile"). Open it with the T3 `device_open` tool.

## Goal
Replace the long Settings form with **Profile**: one place that is a pleasure to open, for making Mai yours and for seeing what it knows about your music. The owner asked for "a better and bigger menu for user customization", for memory to live there, for "multiple tabs for configuration", and above all: "KEEP IT SIMPLE!!!"

## Shape
At most three tabs, one word each. A starting point to improve on:
- **Mai**: the companion large and alive at the top, reacting as you change things. Character, colours, disc and voice right there, by touching them, without opening another sheet for each. Whether Mai talks between songs belongs here too.
- **Memory**: Liked songs first, since every heart leads here. Play them all, start from one, take a heart back. Then what you played, what Mai has learned with a way to correct it, blocked music, and the private session. Show the few things that matter and keep the rest one tap deeper.
- **Music**: where songs come from, connected or not, one clear button for each source.

Privacy, the AI notice, the optional OpenAI key, how long history is kept, and clearing everything need a sensible, findable home that doesn't clutter the tabs. The legally relevant sentences in today's Settings must survive in plain words: Mai is an AI with a computer-generated voice, what stays on the device, what leaves it if you add a key, how long things are kept, and how to delete them.

## What has to be true
- Someone who never saw it finds "make Mai blue", "my liked songs", "connect Spotify" and "delete my history" within seconds. Test each path and count the taps.
- Each tab fits on about one screen on the closed iPhone Duo. Use the width when it's open. Half-folded has to look intentional too.
- Empty states are short and inviting: nothing liked yet, nothing played, history switched off, bridge asleep, Spotify not connected.
- `ProfileView(orchestrator:)` is the only entry point. It can open at a given tab, so that a tap on a heart's "Liked" or on the source line can land in the right place.
- Everything today's pages can do still works: disc shelf, studio, voice preview, sources with their setup pages, Spotify states and problems, retention choices, export, delete by day or song, corrections with undo, reset with its confirmation and failure message.
- For liked songs that play, use `orchestrator.send(.playLiked(from: Track?))` as described in the contracts, with a stub in your lab.
- VoiceOver, Dynamic Type, dark mode, Reduce Motion, 44 point targets. The large companion must not keep the phone busy when its tab isn't visible.
- Delete old views that nothing uses any more, within your own files.

## How to work
Capture today's pages first. Sketch two different structures quickly, choose with reasons, then build. Look at the result on every posture, light and dark, with a full and an empty library, and with long titles. Do at least two rounds after your first version and remove something in each. Get the motion between tabs and into the sheet right, and step through it frame by frame.

## Deliver
Your files copied into the project once they compile together with the rest, tests for any logic you add, a before/after sheet as a PNG, a short video, an updated guide for the verify-mai feature files as a patch for the lead, and a final message in plain language with absolute links: the structure and why, tap counts, what the lead has to wire, and what you left out on purpose.
