# Light, dust and confetti for the dance

Read `/Users/kristianernst/.t3/projects/mai/research/next/SHARED-2.md` first: ground rules, who owns which file, and the contract with the Moves agent. You are the **Effects** agent and know this code, you built the flames and auras. Start with a fresh copy in `/tmp/mai-lab-auras`. Your simulator is hostId `local`, deviceId `A2661C51-377E-4F59-B3C4-A79EA514E1AC` ("Mai Lab Profile").

## What the owner said

> and perhaps we should also create some nice effects while dancing, just like we have the flaming auras for new generes and stuff.

They loved the auras. These should be just as good, and belong to the dancing instead of announcing a genre.

## What to make

**Every big move leaves something behind.** Read `CompanionRig.moment` and `heat`. Some ideas, better ones are welcome:

- The helicopter is getting a proper lift-off right now: the trunk swings in full circles above the head. Give it a glowing disc drawn by the tip, wind that presses the coat down, and dust pushed outwards over the floor.
- Landings and stomps: a ring that runs across the floor, and dust where the feet hit, bigger the harder.
- Spins: ribbons of light that wind around and unwind. Slides: a streak on the floor. Cheers: confetti that falls, turns and stays on the floor for a moment. Claps: a spark that pops. A freeze: everything hangs in the air until the dance goes on.
- A drop in the song: one wave through the whole stage.

**It builds up.** As the dance gets hotter, something of the genre comes alive around the feet and coat, from a faint glow to the real thing when both go all out, and it cools down again. It shouldn't be a second copy of the aura that announces a genre.

**You get some too.** In Dance with me the light also follows the person: trails from their hands (`DanceFloor.body`), rings where they land, confetti across the whole picture when both cheer. It should look as if you two were in the same room with the same lights, so that people want to film it. Trails sit exactly on the hands, without a visible delay.

Each genre has its own material and colour, as the auras do: embers for rock, dots from a mirror ball for pop, lightning for electronic, notes for classical, and so on.

## Keep it tasteful

- On the main stage it stays calm: small effects for the rare big moves, nothing while Juju just grooves. The full programme is for Dance with me.
- The dancer and the person's face stay clearly visible at all times. Effects never cover either.
- Never more than three flashes a second, nothing big that flashes red, and no strobe. Reduce Motion gets a soft glow and no particles.
- Effects belong in the clip as well (`DanceFilm`), exactly where they were.
- On the light and the dark stage, on camera pictures of bright and dark rooms, folded, open and half-folded.

## Technical ground

- The auras work without stored particles, and that's worth keeping where it fits. Dust from the last landing has to go on while the next move begins, so remember a handful of moments.
- With everything on, a frame may cost at most 6 ms of GPU on a phone, together with the camera and Vision, for a whole song. Measure it on the Mac against today's version, and say how you get from there to the phone. Fewer particles as the phone warms up or in Low Power Mode. No cost at all while nothing happens.
- Until Moves has filled in `moment` and `heat`, drive them from a script in your lab, for every kind, with overlaps and interruptions. Test again with the real ones when their files are in the project (`research/dance/READY-1.md` appears with the first part).

## Prove it

Films and stills of every effect for both characters, on both stages, next to a person (a scripted or rendered dancer, never real private people). Look at them critically, at full size and at the size of a phone, and compare them with the auras: would the owner call this great? Tests for timing, interruptions, flash limits, Reduce Motion and cost.

## Deliver

Files copied into the project once they compile together with the rest, `research/effects/HANDOVER.md` (how it works, numbers, wiring for the lead, open risks), the films, `assets/companion/README.md` brought up to date, and a final message in plain language, under 250 words, with absolute links: what there is, what only a real phone can show, and what you'd do next.
