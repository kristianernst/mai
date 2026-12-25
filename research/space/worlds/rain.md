# Still Rain

Rain that stops in the air, in front of a city at night. Sad songs, ballads, heartbreak, slow pop.

**Blue leads, the amber lamp is the surprise.** At 6.6 s, without people: 68 % of the coloured light is blue, 19 % amber, 6 % violet and pink (60 % before). The rainbow is the first moment with every colour.

**The one idea:** a sad song that ends in a rainbow. The rain falls, stands still, turns round and rises, and a bow stands where it was. Every drop on the bow shows the one colour that belongs to its place, as in real rain.

## What's in the picture, from far to near

1. Night sky in ink, a river of cloud from indigo to turquoise, faint stars.
2. A city on the other shore, out of focus: five rows of lights, two rows of houses with windows, its glow in the mist. Most lights are blue, every fifth is amber. Rose, violet and teal only turn up in the small ones.
3. One street lamp that stands alone in the water: a tiny white point under a dark hood, and a large glow. The dancer's light comes from there.
4. The water: lamp and city as long roads of light, rings where drops have landed, a dark mirror of the dancer.
5. Rain at five depths. The three finest layers are points, the next has a small highlight, the largest are lenses with the whole picture upside down in them: lamp, city, rainbow and everybody who dances, each as one dark shape with a gold edge towards the lamp and a blue one on the other side.
6. The dancer, with splashes around them.
7. Six large drops right in front of the lens, three on each side. Those on one side share a speed, so they never meet. They get small in front of people and disappear in front of Juju.

## What the music does

| Song | Picture |
| --- | --- |
| Beat | The rain falls a little and stops, softly. Drops stretch, then ring like a bell until they're round |
| Bass, middle, treble | Lamp, large lights and small lights, each hears its own part |
| Energy | More of the city wakes up. Quiet songs have about a third of the lights and a dark blue sky |
| Held breath | Everything hangs still, some lights go out |
| Drop | All of it falls at once, slows after a beat, turns after nearly two, and rises. The light leaves the lamp and needs a third of a second for one height of the view, so the city wakes up from left to right. From the second beat the bow climbs out of the water on both sides and closes above the head |
| After it | About a third of the bow stays for as long as the song is wide open, in a new key of colour |
| Every eight bars | The key of colour moves on |

## The aura

Tiny splashes on places that stay where they are in the air. One wakes when the outline comes near and sleeps when it leaves, so nothing pops. Strongest on top and towards the lamp: gold and amber on that side, silver on top, all the blues on the other. While the rainbow stands, splashes have its colours. Harder rain splashes higher. Splashes run backwards while the rain rises. Hands leave drops along their real way (`f.trail`), white gold at first, then ice, azure and deep blue.

## Up to four people

Splashes, drops from every hand, the shapes in the lenses and in the water, and the shadows on it are there for everybody. The bow stands around the middle of the group. Each person has their own shade of blue.

## Good to know

- **One number rules it: `falling()`.** `y` is how far the rain has come. Everything reads it, so it all stops together.
- It has the speed of `time.z` built in: `0.25 + 0.9 * energy + 3.4 * drop²`, times `1 - 0.92 * hush`. If the Director changes that, change it here too, or the rain creeps between the beats.
- It counts on `mood.z` falling in a straight line over eight beats.
- I checked the start and end of the drop with the same formulas in Python. On the beat or after a held breath there's no jump above 0.002 heights. A drop that starts off the beat with no held breath can jump by up to 0.024, hidden in the fall.
- The layers of rain close their loop when `time.z` wraps at 1024. Splashes and rings change their pattern once in that one picture.
- A cover leans the night to one side by 30 % and tints the lights by 12 %. Amber stays amber.
- `// echoes: 0`, since the bow and the splashes need the room. `// ground: none`, the world brings its own water.

## Cost & Check (23 December)

`check.sh --again rain` — **5/5 `ok`** (zero STOPs, zero LOOKs):

| Flashes | Faces | Speed | Flaws | Stillness |
| --- | --- | --- | --- | --- |
| ok 1 a second, 53% at once | ok 87–133% light, colour 7 | ok 90% · 1.09 thinner · half | ok none | ok rest 12%, silent 70% |

At 1398x2034 (fair cost, ±3%):

| Layer (limit) | usual | drop | 4 people | q 0.4 |
| --- | --- | --- | --- | --- |
| `back` (0.350) | 0.281 | 0.314 | 0.342 | 0.222 (71%) |
| `aura` (0.120) | 0.064 | 0.086 | 0.118 | 0.055 (64%) |
| `front` (0.080) | 0.042 | 0.051 | 0.060 | 0.030 (59%) |

Whole picture: `1.086 ms` full / `0.635 ms` thin (under the `0.800 ms` budget).

Optimizations applied without changing Still Rain's look:
- `thrown()` uses `f.reach[k]` + segment AABB early-outs, evaluates the drop field once for the nearest moving hand, and scales segments/reach with `f.view.w` and crowd count.
- `aura()` uses two splash layers in a compact table loop with a bounding-radius early-out, guards `prism()` to lit splash pixels, reuses `noise.a` for edge wetness, and simplifies multi-person `wave` and hue selection.
- `water()` uses a lean 5-limb rippled reflection without elbow IK; `scene()` adds x/y bounds before `person()` and uses a direct directional rim; `front()` skips the center band early and switches to `bead()` at low quality.
- `lens()` anti-aliases the rim and specular dot with `px` (eliminating sub-pixel specular pops on small drops).

## Film

- `/Users/kristianernst/.t3/projects/mai/build/verify-artifacts/space/rain-drop.mp4` (`--from 14 --song drop --seconds 16`)

## Still to do

- Seen only with the rendered dancer. A real person, a real phone and Reduce Motion on-device remain to be tested.
- The six drops in front never meet. Those behind the dancers can still pass behind one of them, for example at 8.5 s, top right.
