# Director: space follows the song

Which world a song gets, in which colours, when one world turns into the next, and every musical number in a `SpaceFrame`. It draws nothing. An aura belongs to the song: nothing here knows, guesses or keeps anything about the person who dances.

| File in `Mai/UI/Space/` | What's in it |
| --- | --- |
| `SpaceAtlas.swift` | **The table. This is the one to change.** Which music lives where |
| `SpaceTint.swift` | Reads the colours of a cover, dresses a world in them, and moves the key of colour |
| `SpaceScore.swift` | Levels and beats in, calm numbers out. Drop, breath, energy |
| `SpaceDirector.swift` | Puts it together: songs, choices, flights |

Tests: `MaiTests/SpaceScoreTests.swift` and `SpaceDirectorTests.swift`.

**State on 23 December, 20:30:** in the project, 40 tests, all pass. New since 20:00: the beat runs down on a pause, `mood.w` keeps growing in a long breath, and `head.w` counts the beats since the last drop. Not tried on a phone.

## For the Engine

```swift
let director = SpaceDirector(isCalm: reduceMotion)

// Once per picture. SpaceSong(track) costs nothing, make it every time. tempo is in beats a second, as in BeatClock.
director.hear(SpaceSong(orchestrator.currentTrack), levels: levels, beats: partner.beats, tempo: Double(partner.tempo), dance: energy, at: now,
              isPlaying: orchestrator.state != .paused && orchestrator.state != .idle, hasBeat: session.floor.clock.leader != .nobody)

director.fill(&frame, next: false, at: now)
if director.next != nil { director.fill(&other, next: true, at: now) }

// For Change.metal: how = SIMD4(flight.through, layer, Float(flight.kind.rawValue), isCalm ? 1 : 0). Nil while nothing changes.
director.flight   // .passage 0, .liftOff 1, .landing 3
```

- **`isPlaying` matters.** Paused and Spotify both have no levels. Paused comes to rest, Spotify moves with the beat. Please don't use `state == .playing`: while Juju talks or thinks the song goes on, and space would fall asleep.
- **`next.world` can be the same world as `world`.** Rock after rock is a flight too, with another cover and another seed. So tell the two apart by `next: true`, not by the world.
- `fill` sets `time`, `beat`, `sound`, `mood`, the colours and `veil.x`. It sets **`time.y`** as well, because only the Director knows when a scene began (the same world twice, or a swipe that comes back). Please drop your own.
- `veil.y`, `veil.z`, `veil.w`, `eye`, `view` and everything about bodies stay as they are, except `head.w`. So call `dancer.fill` first, as you do. `heads[0].w` is something else, how surely somebody is there.
- Without `hasBeat` a flight still opens on a beat, just on one nobody hears.
- `flight` knows more than `veil.x` does: which way they were going when somebody changed their mind halfway, and it's `how.x` before the easing.
- `SpaceFrame.rest()` isn't needed with `isCalm`. If you keep it, call it after `fill`.

## For Choosing

- `choose(world)` stays until `choose(nil)`. It opens on the next beat that's far enough away. `suggested` is what the song wants.
- `hold(from, to, through:)` shows exactly that. After it, `choose` goes on from there, forwards or back.
- `isHome` starts as `true`. **`choose` never changes `isHome`.** After a swipe from the room into a world, set `isHome = false`, or it lands again.
- `veil` is how much of the room has given way, eased, as in `veil.x`.
- One flight at a time. `isHome = true` in the middle of a passage ends that one quickly, then lands. A song that changes during the lift-off waits for it.

## For worlds: what the numbers do

| Field | What it does |
| --- | --- |
| `time.x` | Seconds. 0 when space opens. After 1024 it starts again, but only in a new scene, so it can go beyond 1024 before that |
| `time.y` | Seconds since this scene began. The old world keeps counting during a passage |
| `time.z` | How far they've flown. Never backwards. 0.25 a second at rest, about 1 in a chorus, up to 4.5 at a drop, close to 0 in a held breath. A little push on both sides of a passage |
| `time.w` | The song's own number, the same one tomorrow |
| `beat` | What Juju dances to. On a pause it runs down like a record player that's switched off and stands still after 0.6 s. On play it's at speed again after 0.3 s, and finds back into step without a jump. `beat.w` stays the tempo of the song, so nothing divides by 0 |
| `sound.xyz` | Every band between its own low and high in this song, so an old quiet recording moves as much as a new loud one. Up within 50 ms, down over about 250 |
| `sound.w` | How loud, as large as the song is. A piano ballad stays around 0.4, a chorus near 0.9 |
| `mood.x` | Energy of the part: about 0.2 in a quiet intro, 0.5 in a verse, 0.9 in a chorus. Jumps up at a drop |
| `mood.z` | 1 at the drop, then a straight line to 0 over exactly eight beats. Never a second one before that's over. It also runs out through a pause |
| `mood.w` | The held breath: 0.85 after 0.3 to 0.4 s, then slowly on to 1 over the next second, for as long as it lasts. `smoothstep(0.85, 1.0, f.mood.w)` is for everything that gathers or draws in. Most breaths are short and never get to 1, so whatever has to show needs to be there at 0.85. Lets go over about 300 ms, so for a moment both `z` and `w` are up |
| `head.w` | Beats since the last drop, also when `mood.z` is long at 0. 999 if there was none in this scene, 0 in a bench that doesn't know it yet. In between it's `(1 - f.mood.z) * 8` |
| `colours` | See below. They change all the time, so read them in every picture |

On Reduce Motion `beat` stands still, `mood.z` is 0, `time.x` runs at 12 % and `time.z` at 5 %, and the sound breathes over about a second. Flights start at once.

**For Light and kit:** the bench needs the same two things, in `space.swift`: `mood.w` that goes on from 0.85 to 1, and `f.head.w = drop > 0 || t > 6 ? max(0.001, beats since the drop) : 999`. And a line in `Space.h` at `head`: `w beats since the last drop, 999 if there was none`.

## How a song finds its world

1. **Its title.** Christmas, New Year, party, nightcore, Holi. Whole words, with a list of exceptions (*Santa Monica* isn't Christmas).
2. **Its styles vote.** From the song table and `SongEar`, the most exact ones only. Song tags count more than what an artist is known for. A style that isn't in the table lives where its parents do. `pop`, `rock`, `dance` and other broad words count half.
3. **At most one move,** the first line that fits: quiet songs, the eighties, light rock, old songs, modern rap, festivals. What nobody knows never fits.
4. **A neighbour,** if that world isn't in the app.

Nothing known at all means Stardust. The same song always gets the same world. Spotify songs always get Stardust, because its rules don't allow looking them up, except when their title says Christmas or New Year.

| World | Lives there | Also moves there |
| --- | --- | --- |
| Supernova | rock, metal, punk, grunge, power pop, industrial, emo | loud indie rock |
| Pulsar | electronic, dance, house, techno, trance, drum and bass, eurodance | |
| Mirrorball | pop, disco, funk, French house, J-pop | bright pop rock, playful funky soul |
| Midnight Ring | jazz, blues, bossa nova, traditional pop, easy listening, chanson, tango | pop and rock before 1960 |
| Orrery | classical, piano, opera, choirs, soundtracks, musicals, baroque pop | calm or warm piano songs |
| Aurora | ambient, new age, lo-fi, downtempo, trip hop, lullabies | calm pop, quiet electronic music |
| Velvet | soul, R&B, gospel, adult contemporary | warm ballads, slow pop that isn't sad |
| Eclipse | trap, drill, grime, phonk, gangsta rap, cloud rap, crunk | dark rap since 2013 |
| Vinyl Belt | hip hop, breakbeat, rock and roll, doo wop, beat music | rock from 1960 to 1965 |
| Campfire Sky | folk, country, acoustic, soft rock, folk rock, southern rock | quiet rock |
| Twin Suns | reggae, ska, dub, Latin, afrobeats, amapiano, tropical house, surf rock | |
| Retro Sun | synth pop, new wave, synthwave, city pop, italo disco, yacht rock | pop, pop rock and soft rock from 1980 to 1989 |
| Candy Galaxy | K-pop, hyperpop, bubblegum and teen pop, kids' songs | bright J-pop |
| Snow Globe | Christmas | titles |
| Fireworks | | titles, bright and fast dance pop |
| Deep Blue | indie, alternative rock, britpop, dream pop, shoegaze, post-rock | slow psychedelic and progressive rock |
| Still Rain | ballads | sad slow pop, sad soul |
| Colour Burst | Bollywood, bhangra, Indian pop, big room house | bright festival EDM |
| Arcade | video game music, chiptune, happy hardcore, eurobeat | nightcore in the title |
| Stardust | | nobody knows |

### All 29,057 songs of the song table

| | | | |
| --- | --- | --- | --- |
| Mirrorball 23.5 % | Supernova 19.6 % | Retro Sun 8.5 % | Campfire Sky 7.4 % |
| Deep Blue 6.3 % | Velvet 6.1 % | Vinyl Belt 5.0 % | Midnight Ring 4.1 % |
| **Stardust 4.0 %** | Pulsar 3.6 % | Twin Suns 2.4 % | Still Rain 2.1 % |
| Candy Galaxy 1.8 % | Eclipse 1.6 % | Snow Globe 1.1 % | Fireworks 1.1 % |
| Aurora 0.7 % | Orrery 0.6 % | Colour Burst 0.3 % (83 songs) | Arcade 0.1 % (17 songs) |

The table itself is mostly pop and rock, with hardly any classical, ambient, Indian or game music. The last four are small because of that, not because of the rules.

Checked by eye: 200 random songs with the first table, 210 spread over all worlds and 100 famous ones with nearly the final one. About 6 of the 210 are arguable. Known weak spots: 2,500 J-pop songs are Mirrorball because the table knows nothing else about them, and an artist's usual style decides when nothing is known about the song.

## Colours

**The cover.** It gives up to five colours, sorted in OKLab. Colour weighs more than grey, so a red dress on a white wall counts. The cover's colour meets the one of the world it's closest to, and all the others turn along with it, by 24 degrees at most. So neighbours stay neighbours, and the opposite stays one, even when the cover has a single colour. The world keeps its light and dark. A second colour only gets a say when it's really another one and squeezes nothing together. A black and white cover takes some colour away, never more than 30 %. `SpaceAtlas.takes` says how much each world takes on, Snow Globe the least. Stardust takes on the whole cover, as its artist wants it: up to three colours, one each for the arms (accent), the dust (body) and the heart (glow). What a cover doesn't have comes from right next to its colour. Dark colours get more light and more colour with it, pale ones stay pale, and black and white shimmers like a pearl. A cover that arrives late fades in.

**The key.** All five colours turn together. Every eight bars by 15 to 25 degrees, back and forth, softly over one bar. A drop pushes by up to 40 degrees within a beat, and the picture stays there and moves on from there. Never more than 40 degrees from home. `SpaceAtlas.keys` has two limits for each world, because orange may go far towards rose and hardly at all towards brown. Every scene has its own key and starts at home, so the next song never begins in a strange one. Worlds get all of this for nothing in `f.colours`. Colours written into a shader don't turn along.

**The mood.** Up to 25 % more colour with more energy. Quiet songs get up to 10 % darker in body, accent and glow, and keep all of their colour.

On Reduce Motion the key stands still.

## Flights

`how.x = 0.4` is on the one of a bar, and the way there is a whole number of half beats, as `kit/Change.md` asks. The flight runs on beats, not seconds, so it still opens on the beat if the tempo drifts. If the bar is more than 2.4 s further away than it has to be, any beat will do. Without a beat it starts at once and takes 2.6 s. A new song in the middle of a flight makes that one finish faster, then the latest song gets its own. Skipping through five songs shows two or three worlds, never a jump. Lift-off and landing take 2.6 s, and turning round halfway is the same flight backwards. There is no hyperspace.

"The one" is every fourth beat of `BeatClock`. It finds beats, not bars, so it can be a different beat than the song's own one.

## The drop, and how sure it is

Bass far above anything in the last four seconds, together with the loudness, is a drop. After a real stop it only has to come back. Heard live, without knowing the song, with at least 9 s between two.

| | Drops | Found | False |
| --- | --- | --- | --- |
| 19 recorded songs, the first 50 s of each | 7 | 7, within 30 ms (Despacito 100 ms) | 0 |
| 10 made-up songs, 100 to 140 BPM, loud and quiet | 11 | 11, within 20 ms | 0 |

The seven were marked by hand from the levels, and the limits were tuned on these same songs, so expect a little less with others. A part that only gets fuller without more bass, such as in *Blinding Lights*, counts as energy and not as a drop. No whole songs were recorded, and no real phone was used.

Pictures: `build/verify-artifacts/space/director-close.png`, `director-whole.png`, `director-colours.png` (every world with eight covers) and `director-keys.png` (every world in seven keys).
