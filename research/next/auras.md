# Flames and auras

Read /Users/kristianernst/.t3/projects/mai/research/next/SHARED.md first. It has the owner's words, the ground rules, file ownership and contracts. You are the **Auras** agent. Your lab is /tmp/mai-lab-auras.

## Goal
When someone picks a genre, Mai shows a miniature emblem once (a flaming skull for rock, a saxophone for jazz, and so on, 11 in total). The owner likes the idea but not the quality yet: "need flames and super cool auras that the current doesnt do too great". Make this the moment people screenshot.

Today the flames are flat shapes and the aura is a blurred mask behind the emblem. See build/verify-artifacts and build/orb-lab/sets/mint/media/reel.mp4 for how it looks now, then judge it yourself with fresh eyes.

## What great looks like
- **Real fire.** Flames with depth that lick, split, curl and shed embers, brighter at the root, driven by layered noise and not by scaling a shape. They light the emblem and throw warm, moving light on Mai's fur.
- **An aura with its own idea per genre**, not one glow in eleven colours. Starting points: electric arcs that jump and crawl for electronic, mirror-ball beams with light dots travelling over the fur for pop and disco, blue smoke with drifting gold sparks for jazz, bass shock rings for hip hop, a slow aurora and star dust for ambient, a warm halo with feathers for soul, fireflies for folk, a gold ribbon drawing itself for classical, heat haze and sun rays for reggae and Latin. Change any of these if you have something better.
- **It involves Mai.** For a second or two the aura wraps around the whole character: rim light in the genre's colour, light on the coat, a look up at it. Then it's gone. The owner wants things restrained, so nothing stays on screen as decoration. You may propose a very faint afterglow that answers real musical lifts, but only if it truly looks good. Make it one constant to switch off.
- **Better miniatures** where they need it: silhouette readable at 60 points, materials that hold up next to the fur, one clear moving detail each.
- Works on light and dark backgrounds, for Stereo and Chirp.

## Limits
- It has to stay smooth on a real iPhone. The renderer thins the fur when GPU time passes 6 ms. Measure before and after in a host Metal harness (assets/companion/checks has one), report the cost of each aura at the phone's resolution (up to 1500 pixels wide), and stay within 1.5 ms extra at the peak and zero when no aura is showing.
- Premultiplied alpha, no banding, no popping in or out, no clipping at the edge of the surface. Interruptions land softly, as they do today. Reduce Motion skips it all.
- Keep emblems.pack under 3 MB. Everything is original work.
- Timing and choreography of the reveal (`ThemeReveal`) is yours. All other dancing in CompanionRig.swift belongs to the Dance agent.

## How to work
Look at your own frames constantly: render contact sheets and videos offscreen, at real size and zoomed in, light and dark, and be your own harshest critic. Compare against the best game and film effects you know. Do at least three full rounds of improvement after your first working version. You need no simulator. If you want one for a last check, ask the lead.

## Deliver
Your files copied into the project once they compile together with the rest. A video of all eleven at real size on light and dark, a before/after sheet, the cost table, updated notes in assets/companion/README.md. Final message in plain language: what changed, links to the video and sheet as absolute paths, what you're still not happy with, and anything the lead has to do.
