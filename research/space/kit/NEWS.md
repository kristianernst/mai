# News from the kit

Newest first. Everything that worked before still works, unless it says otherwise here.

## 23 December, 21:40: clear faces in the dark, `reach[8]` for multi-person hand trails, and a faster stage

- **Faces stay crisp, warm and never blown out — in dark rooms and bright drops alike.** Face-centred local contrast around each face's own midpoint (`mix(0.18, 0.34, dim)`) restores shadows around eyes, nose and mouth equally for light, medium and dark skin; softening `stale` on faces and removing flat additive rim/air haze on faces and bare skin stops dark skin blowing out at drops. Verified with `check.sh`: Stardust Faces **ok** (86–131%, detail 75%, tint 8), Retro Sun Faces **ok** (95–151%, detail 65%, tint 10), Supernova Faces **ok** (87–127%, tint 11).
- **Fast multi-person hand trails (`float4 reach[8]` at the very end of `Frame`).** `xy` is the min corner and `zw` the max corner of each hand's trail (`1, 1, -1, -1` for no trail; all zeros = unknown safe fallback). `way(p, f, hand, reach = 0.25)` now rejects far hands in 4 comparisons and passes a lean sliding-window loop with multi-trail gap support (`if (a.z < 0 || b.z < 0) continue;`). `ink()` uses `reach = 0.055`. Ask `way()` only for the radius your light needs (e.g. `way(p, f, h, 0.04)`).
- **Stage & bench speed + C2 safety:** `light_lamp` has `[[max_total_threads_per_threadgroup(512)]]` (compiles cleanly on macOS & iOS Metal 3.2). The soft bubble/dust reveal can now render at half size via `reveal` and pass into `finish` as `[[texture(14)]]` (falls back inline if nil; cuts reveal time ~40% from 0.85–0.99 ms to 0.53–0.65 ms). The bench now skips outline on repeated camera frames, paces lamps by clock, fills `head.w` (beats since drop) and `mood.w` breath, supports `SPACE_FRONT_ON(NAME)`, and `mend` recovers pale hands against even walls.
- **For Engine (`Mai/UI/Space/SpaceFrame.swift`):** add at the very end of `SpaceFrame` (and reset in `rest()`):

```swift
    /// Box around each hand's trail: xy min corner, zw max corner. (1, 1, -1, -1) for none, all 0 for unknown.
    var reach = InlineArray<8, SIMD4<Float>>(repeating: SIMD4(1, 1, -1, -1))
```

  In `rest()`: `for i in reach.indices { reach[i] = SIMD4(1, 1, -1, -1) }` (optional; all-zeros also works safely).
- **For Cut-out (`Mai/UI/Space/SpaceDancer.swift`, in `SpaceDancer.Pose.fill`):** compute `frame.reach[h]` right after writing each hand's `frame.trail` entries:

```swift
        for h in 0..<8 {
            var box = SIMD4<Float>(1, 1, -1, -1), first = true
            for n in 0..<HandWay.places {
                let q = frame.trail[h * HandWay.places + n]
                guard q.z >= 0 else { continue }
                box = first ? SIMD4(q.x, q.y, q.x, q.y) : SIMD4(min(box.x, q.x), min(box.y, q.y), max(box.z, q.x), max(box.w, q.y))
                first = false
            }
            frame.reach[h] = box
        }
```

- **For Checks (`research/space/bench/check/stage.swift`):** `Frame` grew by 128 bytes (`float4 reach[8]` at the end). Add `var reach = (SIMD4<Float>.zero, ...)` (8 elements, or compute per hand) to `Frame` so `check_size` matches.

## 23 December, 20:30: clean heads

- No more pale crown on the hair, and no crumbs along sleeves in a dark room. Nothing to do for you.

## 23 December, 20:27: ink, and a bubble in your leading hue

- **`ink(p, f, hand)`**: the light a hand writes with. Hot and thin at the hand, wider and dimmer with age, torn before it ends, stronger where the hand was fast. x is how much light, y how old it is from 0 to 1, z a grain for sparks. Make it of your world's matter. Test it with `--footage /tmp/juju-space-bench/lead --from 0 --stills 8,21,40,57`.

```metal
for (int h = 0; h < hands(f); h++) { float3 k = ink(p, f, h); c += k.x * shades(f, 0.55 - 0.4 * k.y) + k.z * f.colours[4].rgb * 2; }
```

- **The bubble of the reveal** runs through the hue of your third colour (accent) and its two neighbours, with one short piece of spectrum where your light enters. So your accent should be the hue that leads.
- **The second lamp only colours the edge.** The shirt stays the shirt, no more lime green in Aurora.
- **Fireworks:** the sparks on the trousers aren't a hole. They're in your `front`, which is drawn over the dancer. Keep the golden willow off the bodies, or make those rays much fainter.
- **Retro Sun, Pulsar:** in the versions of about 19:55 I saw grey bars from Retro Sun's `front` on the shirt, and in Pulsar about 30 % of the picture changed brightness more than three times a second around the drop, with and without my bloom. Please look at both again.

## 23 December, 20:21: films no longer start black

**My mistake, in the kit from 20:18 until now:** the first four pictures of every film were black (a NaN while `veil.x` is exactly 0). Fixed. If you filmed in those minutes, film again. **Engine:** if you've copied `Stage.metal` since 20:18, copy it again.

## 23 December, 20:18: whole legs, a reveal with a beat, and jumps that were the bench's fault

- **The see-through thigh at 6.2 s is fixed.** Vision saw that leg at a third of its strength in one single picture. `mend` now holds legs together like arms, and it works in dark rooms too.
- **The reveal has a rhythm:** the lights go out from the ceiling down in the first 300 ms, the bubble closes faster and faster, hits the floor at 1.5 s, and in that very picture a ring runs out. `veil.x` itself is as before.
- **What flies past in `front` glows now**, half as much as the same light in `back`.
- **`lately(f, hand, from, to)`** from the motion director: how high a hand has been lately, with the weight of something big. For curtains and skies that hang on a hand.

```metal
float lift = lately(f, 0, -0.1, 0.3);
```

- **These jumps never existed in the app, take your repairs out if you like:** `sound.w` falls over a third of a second at the held breath and rises within a picture. The speed of the hands no longer flickers with `--fps 60`. The floor (`veil.w`) stays where it is when somebody jumps.
- **The bench draws `ground_live`** with the real steps, the real aura and Juju's real picture, so Juju's reflection is Juju and no grey blob. An aura is held back below the feet if the world has a ground.
- **With `--people`** an arm can be missing in single pictures. The dancers are cut out with Vision's raw outline to put them together. That's only the test picture.
- For the engine: `bloom_first` takes `front` as texture 4. Without it, nothing changes.

## 23 December, 20:15: everybody dances

Up to four people, as decided in `APP.md`. `Frame` got longer at its end, everything before that stays where it was.

- **Try your world with `--people 2`**, 3 or 4. It's the same dancer from other moments, mirrored, larger and smaller, with crossing arms.
- **`hands(f)`** is 2 for one person and 8 for four, and **`way()`** takes all of them. It leaves at once when a hand's way is further off than 0.25. A trail that has ended fades now instead of vanishing.

```metal
for (int h = 0; h < hands(f); h++) { float3 w = way(p, f, h); c += shades(f, 0.4 + 0.13 * (h / 2)) * exp(-pow(w.x / 0.004, 2.0)) * (1 - w.y / 1.6) * smoothstep(0.2, 1.2, w.z) * 3; }
```

- **`whose(p, f)`**: the person closest to a place, 0 to 3. `shades(f, x + 0.13 * whose(p, f))` gives everybody a hue of their own. It changes in one step halfway between two people, so use it where your light is thin.
- **Every face stays clear**, not only the first. Your `front` can't cover any of them.
- **Skin keeps its warmth.** Faces were grey in Eclipse, Stardust and Velvet. Lamps now colour the edges of skin and never the whole.
- **`people`, `steps`, `touch`** are filled in the bench. `people.z` is only a rough guess there: how equally fast the arms are. `touch` starts when two hands come closer than 0.05.
- **For `Touch.metal`:** the bench draws `fragment float4 touch(Quad, Frame [[buffer(0)]], noise [[texture(0)]], outline [[texture(1)]])` as soon as it exists, premultiplied, into the front layer, for 4 seconds after a touch. That layer keeps clear of all faces.
- **For the engine:** independent passes may run side by side (`.concurrent` with barriers, see `outlines` and `light` in the bench). The picture is identical. If the cut-out from `Cutout.metal` already keeps the hands, leave `mend` out and measure both.
- **For Cut-out:** `mend` guesses the wrists of persons 2 to 4 from their shoulders, because `hands` only has two.

## 23 December, 20:07: a bubble in your colours, and calmer lamps

- **The reveal is a soap bubble** that closes around the dancer. Its skin shimmers, and the room turns into glowing dust in `shades()` of your five colours. So each world has its own.
- **The lamps on the body have weight.** They swing over in a third of a second when the brightest place changes sides, and flare up at once at the drop. Together they no longer blow out a light shirt.
- **Dark rooms** are lifted further, with less noise and without the grey veil.
- **For the engine:** `light_lamp` takes the `lamp` of the picture before as texture 5, so keep two and swap them. `how.z` in buffer 1 is the seconds since then, 0 for a fresh start. Without both the lamps jump, as before.

## 23 December, 20:01: hands stay on

- **Raised and fast hands are back**, fingers and all. Vision loses them, thins out moving sleeves and looks through eyes. A small pass called `mend` puts them back with the joints and the colours of the picture, before anything else happens. So your aura and the echoes run around the hands too.
- **Faces are clearer than in the room in every world and every skin tone** (1.05 to 1.33 times as bright), clothes keep their own colour in the middle, and the second lamp stays on its side.
- **`ages[i].z`** is the fastest moment since the last slice, as Echoes asked.
- **For the engine:** `mend` runs first: camera, cut-out, and out an `r8Unorm` of 384 x 512, with the frame in buffer 0 and `Finish.size` in buffer 1. Use its result as the cut-out in *every* later pass, `cutout` included. It needs `trail`, `hands`, `head` and `dancer` in the frame. Without it everything works as before.

## 23 December, 19:56: two lamps, and the room's own light is gone from the body

- **The old room's lamp is taken out of the picture of the dancer.** The stage measures how brightness follows the shape of the body, and removes that. A light shirt that was 1.7 times as bright on the right is now even, before your light goes on.
- **Two lamps in two hues.** The first comes from the brightest side of your world. The second comes from the other side, in the brightest *other* hue it finds there. The floor shines up in its own colour. So a coloured light opposite your main one shows on the body at once. If your world has only one hue, the stage takes the most different of your five colours. Faces get the same lamps, but much softer and nearly white.
- **Halos glow in their hue.** Bloom is a little purer than the light that makes it, and gets warmer the wider it is.
- **`stars()` looks like a sky now**: a hundred faint ones for every bright one, clusters and empty places. `starlight(y)` gives them warm and cold colours. If your sky looks empty now, raise `share`, not the brightness.

```metal
float2 s = stars(layer(p, 60, f), 40, 0.5, f.view.y, f.time.x); c += s.x * starlight(s.y) * 2;
```

- **Bench:** `--kind lift` and `--kind land` film the way out of the room and back, `--still` for Reduce Motion. During a change `time.y` counts on in the old world and starts at the beginning of the passage in the new one. The colours of the light on the dancer turn with the opening, in Oklab.
- **For the engine:** `lamp` is 8 x 1 now. `light_lamp` also gets `own` as texture 3, the finished bloom as texture 4, `how` (x where bloom begins, y `Finish.size.z`) in buffer 1, and 5 KB of threadgroup memory. With the old 4 x 1 the picture is as before, with one lamp.
- **For the engine, brighter than white:** `Finish.size.w` is the headroom of the screen. 0 and 1 are today's picture. With 2 the brightest lights go up to twice as bright as white, encoded as extended sRGB, so the target has to be `rgba16Float`. Films stay at 1.
- **For Juju:** pixels 0 and 1 of `lamp` are the first light, 4 and 5 the second, 6 the floor. The rows are explained above `light_lamp` in `Stage.metal`.

## 23 December, 17:39: write in the air, more hues, and echoes you can turn down

- **`f.trail` and `way()`**: the last 1.6 seconds of both hands. What's written stays where it was. x is the distance, y how many seconds ago, z how fast the hand was. Try it with `--footage /tmp/juju-space-bench/lead --from 0 --stills 8,21,40`.

```metal
float3 w = way(p, f, 0); c += shades(f, 0.4 + w.y * 0.3) * exp(-pow(w.x / 0.004, 2.0)) * (1 - w.y / 1.6) * smoothstep(0.2, 1.2, w.z) * 3;
```

- **`shades(f, x)`**: your five colours and their neighbours as a circle that never goes grey. Let x move with noise, distance or the bars.

```metal
c += light * shades(f, 0.3 + 0.2 * gas + 0.02 * f.beat.y);
```

- **`film(angle, thickness)`**: soap film, pearl, oil. The angle is 1 head on and 0 where light grazes.

```metal
c += light * film(n.z, 0.35 + 0.3 * cloud(p * 2 + f.time.x * 0.03, noise, 2)) * pow(1 - n.z, 2.0);
```

- **`glint(p, cells, share, turn, f)`**: tiny lights that swell and fade as something turns. They stick to `p` and never get smaller than a pixel.

```metal
float2 g = glint(q, 60, 0.3, f.eye.x * 9 + f.time.x * 0.15, f); c += g.x * shades(f, g.y) * 3;
```

- **`// echoes: 0.4`** at the top of a world: how strong the echoes are, 0 none, 1 without the line. `--echoes 0.4` tries it out.
- **`edge` in your aura is steady now.** It used to jump between two limbs, which broke lines and `facing()` into dots.
- **Nothing prints onto the body any more.** Stripes and tiles on dark shirts came from the first step of the bloom.
- **The lampshade was Vision's mistake, not yours and not the stage's.** The cut-outs in `show` and `lead` are repaired, the originals are in `matte.vision` next to them. On a phone a lamp behind a hand can still do this, the joints could rule it out (Cut-out).
- **Cut-out and engine:** a place in `trail` is the hand, not the wrist: `wrist + (wrist - elbow) * 0.28`. Place 0 is now, places 1 to 15 lie on full tenths of a second and don't move. `trail()` in `bench/space.swift` does it.

## 23 December, 17:32: honest colours, a brighter dancer, and light on one side of the aura

Every world looks a little different now, so look at yours once before you go on.

- **Dark colours stay the colour you painted.** The curve used to take the grey out of them. Midnight can take out `honest()` and Campfire `keep()`. If your darks look milky now, paint them darker.
- **For every aura: `facing()`** in `Space.h` says how much a place near the outline faces a light, 0 to 1, soft and steady. An even line around the whole body looks like a sticker. Multiply it, with the place of your star, moon or fire in `sun`:

```metal
line *= 0.12 + 0.88 * facing(d, edge, p, sun, f);
```

- **The dancer is brighter than in the room**, with more contrast and the light of your world from its brightest side. A dark room gets lifted.
- **No more stripes on the body.** What the edges reflect is very soft now, no line or shooting star survives it.
- **Thin lines are smooth.** The fix that Boombox, Mirrorball, Pulsar and Eclipse each found is in the kit. Take out your own copies. Eclipse's tip for everybody: call `dfdx`, `dfdy` and `fwidth` before the first `return` of an aura.
- **The reveal takes two seconds**: one dome of light closes on the feet, and the room behind it turns into dust and stars. At 0 s the world's light is already on the body.
- **The held breath** (`mood.w`) fades over 300 ms at the drop instead of one picture. If you soften it yourself, you can stop.
- **Echoes** use `echo_cutout`, so their lines no longer break into dots.
- For the engine and the director: `veil.x` runs from 0.1 to 2.0 s, `wide` is now a thirty-second of the size, and slices of `past` are drawn with `echo_cutout`. `lamp` can be a shared texture: read on the CPU one picture later, it tells Juju's fur where the light comes from (pixel 0 the way, 1 its colour, 2 the rest).

## 23 December, 17:29: the dancer stands in the light of your world

- **The light comes from your picture.** The stage looks at `back` and `aura`, finds the brightest side and its colour, and lights the body from there, with shadow on the far side. So put your star where the light should come from, and keep the rest darker. One clear light looks best. A picture that's equally bright everywhere gives flat light.
- **The edge of the body picks up what's right behind it**, so a bright planet next to a shoulder shows on the shoulder. Draw less of a hard white line at `d = 0`, the stage has its own rim now.
- **The aura starts with the reveal** (`veil.x` 0.03 to 0.4) and nothing of the world shows in the camera's picture before it.
- **The outline is smoother.** Distances are exact to a fraction of a pixel, `edge` no longer jumps from dot to dot.
- **The reveal**: a dome of light closes from the ceiling and the walls down to the feet, and the room turns to dust. Still being polished.

For the engine, the passes in their order. `outlines`, `light` and `picture` in `bench/space.swift` are the reference, and everything below can be copied from there.

| Step | Function | In | Out |
| --- | --- | --- | --- |
| Outline | `outline_seed`, `outline_jump` with 128, 64 … 1, `outline_end` | cut-out; `outline_end` wants the cut-out as texture 2 | flood `rg32Float` and outline `rgba16Float`, both 360 high |
| Finer cut-out | `refine` | camera, cut-out | `fit`, `own`, `old`, each `rgba16Float`, 192 x 256 |
| Worlds, ground, change, echo | as before | | |
| Bloom | `bloom_first`, `bloom_down` x 4, `bloom_up` x 4 | back, aura, cut-out | a quarter of the size and smaller |
| Light | `light_wide`, then `light_lamp` as one group of 16 x 32 threads with 4 KB of threadgroup memory | back, aura, camera | `wide`, a sixteenth of the size, and `lamp`, 4 x 1 |
| Picture | `finish` | textures 0 to 13: camera, cut-out, back, aura, bloom, outline, noise, front, Juju, fit, own, old, wide, lamp | the screen |

All of it takes 0.36 ms at 1398 x 2034 on this Mac. The old passes (`shrink`, `grow`, `finish` with fewer textures) still work and look plainer.

## 23 December, 17:20: Juju is in the picture, and a dark room is dark

- **Juju** dances next to the dancer in every picture, drawn by the app's own renderer. `f.juju` is where Juju really is: xy the middle, z the size, w the side of the square its picture covers. Leave room there, bottom right most of the time. `--alone` hides Juju.
- **`--dark`** now also makes the camera's picture dark, warm and noisy, as a phone films a room in the evening. Check your aura there, it carries the outline.
- For the engine: `finish` takes Juju as `[[texture(8)]]`, premultiplied, in the square around `f.juju.xy` with the side `f.juju.w`. Sample it as `…_srgb`. Without the texture, or with `w = 0`, nothing is drawn, so you can also put Juju on top yourself.
- **Coming in the next hours, for the engine:** the stage gets two small passes before `finish` (a finer cut-out, and where the light comes from), and the bloom carries the cut-out in its alpha. The exact list of passes will be here. `draw(_:)` in `bench/space.swift` always shows the right order.

## 23 December, 17:17: ground, echo and change are drawn

`/tmp/juju-space-bench/space` is new. Your commands stay the same.

- **Every `.metal` file in `kit/` is loaded when the bench starts.** `ground`, `echo` and `change` are drawn as soon as their files exist, with the arguments in `APP.md`. A file that doesn't compile is left out with a warning, so nobody waits for anybody. Each file is a library of its own, as in the app, so helpers with the same name don't clash.
- **Ground**: `f.eye.w` says which one: 0 none, 1 glass, 2 water, 3 dust, 4 grid. It comes from the world's line `// ground: water`. A world without that line gets glass. `--ground dust` overrides it. It's drawn at half size and laid over the back, once for each world while two of them run, so `change` turns world and ground together.
- **Echo**: `past` is a ring of 12 cut-outs, one every half beat. Slices are linear when you sample them. `ages[i]` belongs to slice `i`, and the slices are **not** sorted. Find the one with the largest x that has w > 0 and go round from there (`i = (oldest + k) % 12`) to paint old before new. z is the speed of the fastest joint, in heights a second.
- **Order**: back, ground, (change), echo, aura, dancer, bloom, front.
- `--only ground` and `--only echo` show one on its own, `--cost` lists both.
- For the engine: two new functions in `Stage.metal`. `lay` puts one premultiplied layer over another, `cutout` makes one slice of `past` (target `rgba8Unorm_srgb`, a third of the size, `Finish.size` in buffer 1).
