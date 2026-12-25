# Hearing names right

Read `/Users/kristianernst/.t3/projects/mai/research/next/SHARED-2.md` first: ground rules, privacy and who owns which file. You are the **Names** agent. Your lab is `/tmp/juju-lab-names`. Your simulator is hostId `local`, deviceId `3A074153-CBB1-4C9E-AC4F-955600D94843` ("Mai Lab ChatGPT").

## What the owner said

> ok dictation works quite bad too. get astra on it. i feel like its quite bad at getting names right!

And a few days ago:

> if we can enable siri / mlx better with some better models for audio i would prefer that!

They talk to a DJ, so most of what they say is a name: an artist, a song, an album. If the wrong name shows up on screen, everything after it feels broken, even when the right song plays.

## How it works today

Read `Mai/Services/Voice/{SpeechTranscription, VoiceInputEngines}.swift`, and `beginVoiceSteer` and `speechHints()` in `Mai/Services/Agent/MaiOrchestrator.swift`.

- Apple's `DictationTranscriber` through `SpeechAnalyzer`, `contentHints: [.shortForm]`, volatile results on screen, then the finished text goes to the DJ.
- At most 100 hints of up to four words: "Juju", then artists from what's playing, liked, recent and in the library, a few song titles, then a fixed list of familiar artists. They are all given the same weight.
- **Always English**, although typed Danish requests work ("spil noget pop"), the owner lives in Denmark, and Danish artists are part of their world. A Danish name or a Danish sentence goes through an English model.
- Nothing checks a name against what exists. Whatever was heard goes to the screen and into the request.
- Not used, though the SDK has them: `ReportingOption.alternativeTranscriptions`, `ResultAttributeOption.transcriptionConfidence`, `ContentHint.customizedLanguage(modelConfiguration:)`, `ContentHint.farField`. Echo cancellation isn't used either. The music is ducked, or silent on the loudspeaker (see `configureSessionForListening` in `AudioDirector.swift`).
- Thousands of artist names already ship with the app: `Mai/Core/Songs/{SongEarArtists, StyleData, ArtistHomes}.swift`, `Mai/Resources/Songs/*.bin`, `Crate.swift`. The listener's own library and likes are on the phone too.

## Build a fair test first

- Synthesised speech, written to files and never played: several voices and engines, English and Danish, English names in Danish sentences and the other way round, fast and slow, clean, in a room, and with music or chatter underneath at realistic levels. Corpora with a clear free licence are fine as well. No recordings of private people, and nobody's voice is cloned.
- Names from easy to nasty: Khruangbin, Röyksopp, Sigur Rós, MØ, Rasmus Seebach, Nik & Jay, Fela Kuti, Rosalía, deadmau5, CHVRCHES, Sade, INXS, The The, and song titles that are ordinary words. Requests as people say them ("play…", "something like…", "no, I said…", "who sings…", "spil…", "noget med…").
- At least a third are sentences **without** a name ("something for the beach", "make it slower"). A fix that turns "the beach" into Beach House is worse than none.
- Freeze a hidden half before you tune anything, with names that appear nowhere in the open half. Score it once at the end.
- Report: names right on screen, right artist or song found, sentences damaged, time from the last word to the finished text, time to the first word on screen, memory and download size. Say how today's version scores on the same test.

## Then make it better, cheapest first

1. **Get more out of Apple's model.** Who is likely right now, how many hints it takes before they start to hurt, a custom language model with sentence patterns and pronunciations, alternatives and confidence, English and Danish side by side with the better one winning, far-field, echo cancellation while music plays.
2. **Check names after hearing them.** Look only where a name belongs. Compare how it sounds, not how it's spelled, with what's playing, the listener's library and likes, the names that ship with the app, and last the music service's own search. Replace a word only when that's clearly better, and keep what was heard, so "no, I said …" can use it. The words on screen may change once, smoothly, never back and forth.
3. **A better model on the phone**, if it beats 1 and 2 on names by a margin worth its size. Check today's documentation and model cards rather than your memory: licence, Danish, size, memory and speed on an iPhone, Core ML or MLX. It could listen to the finished recording as a second opinion. Sound stays in memory and is dropped after the answer. Anything the listener would have to download needs their yes, so deliver that as an option with your recommendation, not as a dependency.

Never at any stage: sending sound or text to a cloud recogniser, recognising who is speaking, or keeping recordings.

Aim for at least nine out of ten names right when the speech is clean, at most one in two hundred nameless sentences damaged, and no more than 0.3 seconds later than today. If that isn't possible, say what is.

## Deliver

- Your files copied into the project once they compile together with the rest, with tests. Patches for the lead's files (`speechHints()`, `AudioDirector`) written out exactly.
- `research/dictation/HANDOVER.md`: how it works, the numbers, how to run the test again, what's left.
- A final message in plain language, under 250 words: before and after on the hidden half, five examples, what only the owner's phone can show, and whether a bigger model is worth a download.
