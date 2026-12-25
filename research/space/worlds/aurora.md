# Aurora

For ambient, lo-fi, chill and sleep. You stand on a still lake on a small icy moon. One long curtain of northern light folds away from you over the water, a planet hangs on the left, and a ridge with snow stands on the right.

**The thing to show somebody:** hands write in the air with northern light. Raise one and the hem of the curtain lifts above it. Raise both and the sky parts.

## Hues

- **From the hem up:** a pink hem that ripples fast, green, turquoise, violet, wine and deep red. Broad places in the curtain have a hue of their own. All of them come from the five colours (`hues()`), so a cover tints them together. Only the deepest red is partly fixed.
- **Green and turquoise lead, rose is the surprise.** The key of colour (`key()`) moves on every eight bars, but only between those two.
- **The drop** is a wave from left to right, through turquoise, blue, violet and rose, and behind it everything is green again. The sky opens too: rays meet over the dancer, and the Milky Way appears. Violet, magenta and rose together are 16 % of the colour at 6.6 s and 5 % at 10 s. At 7.4 s, in the middle of the wave, they lead for a moment.
- **Green is the third colour of the file**, because the bubble of the reveal takes that one.
- **Light runs along the curtain:** slowly once in eight beats, and on every second beat with the bass. The second one is gone in a calm song.
- Where hues lie on top of each other, `curtain()` makes them a little purer, or they turn grey.

## Up to four people

- **Each hand** lifts the hem at its own place. Each pair of raised arms opens the sky a little further.
- **Everybody writes and glows in a hue of their own** (`own_hue`), turned a little from the leading green. The first person looks the same as when they're alone.
- **The halo** finds the nearest body with `body_near()`. Between two people it is a bit of both. The kit's `whose()` changes in one step, and a halo is too wide for that.
- **The mist** makes way for everybody's legs.

## How it works

- **The curtain** is a real sheet in depth on a line that snakes away over the ice (`path()`). It is cut into pieces, and the light in each is added up exactly. At any height we see it only up to one depth, and the light ends right there.
- **The rays** depend only on where the view crosses the sheet, never on height, or they'd draw combs along the edge.
- **The hands** leave a small curtain of the same light directly in `aura()`: a rose hem along the way they went, and rays that rise from it. Hot and thin at the hand, wider and dimmer with age, torn before it ends. The older it is, the more it folds to the side (`drifted()` via period-exact `fsin_t()`), so a straight stroke unfurls and never looks like a stick. It isn't the kit's `ink()`, on purpose: this is Aurora's own matter.
- **Speed & culling:** each hand is rejected first by the kit's `f.reach[hand]` box, then a 4-point drifted box, before streaming scalar curtain weights (`acc`, `paleA`) with lazy noise fetches and tinting once (`hand_tint()`) to keep register pressure low and occupancy high. With >2 people, the older tail steps more coarsely.
- **The big curtain is heavy** (`held()`). It hangs on where each hand has been over the last second and a half, combining x-position and lift into one loop without trig. The dim far sheet uses a lean `curtain_far()` pass, and `curtain()` skips hairlines, hem ripples, wine/red bands, and shore glints outside their visible height ranges.
- **Water:** the kit's. What shines up through it is painted brighter here, so the mirror is whole down to the lens. The strip at the far shore has hardly any waves of its own.
- **Lights on the far shore**, and ice dust at three depths, each crystal in one pure colour. None of it flies in front of Juju.
- **The halo** of the body hangs on the place and the distance only: bright towards the curtain, rose and violet on the other side.

Curtain, rays and dust move in whole turns per 1024 seconds, so the wrap of `time.x` doesn't show in them. The kit's `stars()` don't have that guarantee.

## Low quality

- `back` (≤ 0.6): no hairlines, no far curtain (`curtain_far()`), one layer of stars, fewer curtain steps, and the near lake is the kit's alone (~65 % of drop cost at q 0.4).
- `aura` (≤ 0.55): coarser hand-curtain stepping, one noise sample instead of three, tighter body-halo cutoff (`0.22`) with one combined `.rg` sample (~69 % of drop cost at q 0.4).
- `front` (≤ 0.55): two diamond-dust depths instead of three and one mist noise sample (~70 % of drop cost at q 0.4).

## For others

- **Ground:** the bright fold next to the feet still tears into teeth in the water (`--song drop --bpm 80`, 5 s and 10 s). Aurora adds hardly any waves now, so that's the fine noise in `water()`.
- **Ground:** the rings at the drop are hard, thin lines across the whole lake, and at 6.15 s the crown still has thin upright peaks with a row of dots over them.
- **Ground:** bright stars in the near water turn into short double dashes.
- **Light:** the yellow shirt turns lime when the green leads (10 s).
