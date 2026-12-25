# More moves, and you can lead them

Read `/Users/kristianernst/.t3/projects/mai/research/next/SHARED-2.md` first: ground rules, who owns which file, and the contract with the Effects agent. You are the **Moves** agent and know this code, you built Dance with me. Start with a fresh copy in `/tmp/mai-lab-dance`. Your simulator is hostId `local`, deviceId `775CE6F4-45B3-4AC7-A0EA-E5FDB7320EAF` ("Mai Lab Dance").

## What the owner said after dancing with it

> also for the dancing, the 3d figure isnt great at making different moves i think. the helicopter is also a bit buggy now. it just goes straight up but it doesnt swing w the trunk for some reason. fix this.
>
> ah okay for the dance with me i feel like it should have all the moves available that we generated and it tries to mimic at times what the user does fx so user also has somewhat control of its moves

## 1. The helicopter, first

What the lead found in the code: the full trunk swing exists only as `.solo` on the main stage. In Dance with me `figure` is always `genre.accent` or `genre.highlight`, so the helicopter can't come up. What the owner sees is `.cheer`: the trunk goes straight up (`.pi + 0.3 * sin(t * 9)`) and only wiggles. With live levels the solo hardly comes up on the main stage either, only after a heart. Check that yourself on both stages before you fix it, and film before and after.

Also: `blend(from:)` hands over the trunk's reach but not its angle, so an interrupted wave snaps from up to down in one frame.

Make it a real helicopter: wind up, the trunk swings in full circles faster and faster above the head, Juju gets light on its feet, lifts off, hovers and wobbles with dangling feet while the body turns a little against the swing, then sinks and lands with weight. The trunk must be visibly circling from every side and at every tempo. Chirp has no trunk, so it hovers on fluttering wings. A cheer has to look different enough that nobody takes it for a broken helicopter.

**As soon as the helicopter is right on both stages**, copy your changed files into the project, compiled together with the rest, and write `research/dance/READY-1.md` with what changed. The lead may ship that before you're done. Then go on.

## 2. Everything we have, in Dance with me

Charleston, scratch, backspin, pirouette, robot, stage dive, moonwalk, float, body wave, jig, samba, waltz, spin jump, somersault, helicopter. All of them can happen there, whatever the genre, on the beat and fitting the moment. Then add new ones, at least ten, each with a shape you recognise from three metres away on a phone. Classic social and stage dance, animals, slapstick, and things only a round furry thing with a trunk can do. Your own inventions are welcome. Stay away from choreography that belongs to somebody, such as signature dances from games and music videos.

No two big moves in a row are the same, and short combinations build up to one: two or three moves over eight bars, the biggest at the top.

## 3. You lead, it follows

What somebody does should steer Juju, clearly enough that they notice and start playing with it:

- **Copy.** The way they move picks the move: an arm circling overhead starts the helicopter, sliding backwards the moonwalk, stiff right-angled arms the robot, a flat hand going back and forth in front of them the scratch, an arm wave the body wave, circling hips the samba, kicks the charleston, a bow gets a bow, a slow turn with open arms the waltz. Choose the list by what Vision reads reliably and what people would really try. It keeps going for as long as they do, at their speed and on their side, and lands when they stop.
- **Answer.** Sometimes it copies, sometimes it goes one better, and sometimes it does its own thing and gives them time to copy that. Trading moves like this should feel like a conversation. Decide how it takes turns.
- **Never in the way.** The direct mirroring of weight, knees and arms stays. A wrong guess must look like a dance move, never like an error. Count false alarms the way you did before, and keep a jump's answer as fast as it is.

People sitting down, children, and somebody with one arm in use should be able to lead too. Reduce Motion stays gentle.

## 4. The main stage

It shows one familiar step for each genre, so it always looks the same. Give each genre three or four that take turns, let highlights and the helicopter come up with live levels as well, and never the same one twice in a row. The calm groove, the pauses in between and the rare big moments stay as they are. The owner asked for "natural restrained dance pacing with rare live accents", and still wants that there.

Moves can be asked for by voice ("do a backflip" runs the somersault through `trickCount` today). Offer them all under short names, in one type with a spoken name in English and Danish for each, and write down how the lead connects it.

## 5. For the effects

Fill in `CompanionRig.moment` and `heat` on both stages for everything above: take-off, landing, stomp, spin, helicopter, slide, drop, clap, wave, cheer, freeze, pose. The place and side have to be exact, because dust will rise there.

## Prove it

- A contact sheet and a film of every move for both characters, from the front, and in Dance with me next to the person who leads it. Look at them critically: anatomy, weight, silhouette, feet that don't slide, nothing going through the floor or the body.
- Your numbers from last time again: recognition, false alarms, delay, faces covered, and the cost of a frame.
- Tests for recognition, taking turns, no repeats, interruptions from every move into every other without a jump, and a trunk that never snaps.

## Deliver

Files copied into the project once they compile together with the rest, `research/dance/HANDOVER.md` and `CHECKLIST.md` brought up to date, the films, and a final message in plain language, under 250 words, with absolute links: what's new, how to lead each move, and what only a real phone can show.
