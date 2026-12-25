# Checks: is every world safe, quick and free of flaws?

**Before you finish, check your world yourself:**

```sh
/Users/kristianernst/.t3/projects/mai/research/space/bench/check/check.sh supernova
```

It takes about 15 seconds, longer when the Mac is busy. You get a table, what to change and where, and a sheet with pictures in `/tmp/space-check/supernova/sheet.jpg`. Several names work too, no name checks all 20. A world that hasn't changed keeps its result, `--again` in front checks it anyway.

**STOP** is over a limit and must change. **LOOK** means: see for yourself, your eyes decide. **ok** is ok.

| Column | What it measures |
| --- | --- |
| Flashes | The most flashes in one second in any 10° of what one sees, and how much of the picture flashes at once. More than 3 is too many. Counted by WCAG 2.3.1 and ITU-R BT.1702-3: a tenth of full brightness up and down again, or to and from saturated red, over a quarter of the view. Changes between opposite colours count here too, although no standard asks for it. Tried with the start, the drop, 180 BPM, a drop at 180 BPM in the dark, and a passage in and out |
| Faces | How much of its light a face keeps in light, medium and dark skin, against the camera's own picture, and how far its colour moves (10 is easy to see) |
| Speed | Your slowest layer as a share of its limit · the whole picture in ms in its worst second, and what a phone does with it · the same while two worlds like yours run. *full*: everything, 60 pictures a second. *thinner*: the engine takes away details and pixels. *half*: 30 a second. *off*: it gives up on space |
| Flaws | Bands, shimmering lines and stars, broken numbers, black dots, straight edges, loops, jumps between two pictures, empty sides in 3:4, 1:1 and 4:3, and whether it's still there after a quarter of an hour |
| Stillness | How much still moves with Reduce Motion, and how much light is left in a silent song |

**How sure is the speed?** Not very. A phone needs about 10 times as long as this Mac at best, and up to 20 when it's warm, so expect one step worse than the table says. The Mac is shared, which can only make a world look slower, never faster. So the check measures until the quickest runs agree, tries again later when something is over, and keeps the smallest number. A layer a few percent over its limit may be fine. Only a phone can tell.
