# Dance with me

The front camera sees how someone moves, and Juju dances with them. The harder they go, the bigger Juju's moves. [How it works](../../../../research/dance/HANDOVER.md) has the parts, the numbers and the open risks.

## Sub-features

- `dance-open` starts from the button on the start screen, the dancing figure next to Lyrics, or “dance with me”.
- `dance-intro` explains the camera once, before it's ever used.
- `dance-start` counts down by itself as soon as someone stands far enough away.
- `dance-answer` mirrors swaying and answers jumps, spins, claps, waves, squats and raised arms.
- `dance-group` keeps up to four dancers separate. Try the Debug routines `MAI_DANCE=two` and `MAI_DANCE=three`. Check the camera’s accessibility value for the group count, separate trails and a reply to the smaller dancer.
- `dance-freestyle` blends five shuffled moves into ordinary dancing. Try `MAI_DANCE=groove` and look for changes every four beats between big moves. Repeat with Reduce Motion on.
- `dance-light` leaves fire, tiles, arcs or whatever the genre is made of behind the big moves, and trails on the person's hands.
- `space-lift-off` turns the room into the song's world at zero, says so once before the first time, and names the world for two seconds.
- `space-choose` goes to other worlds by swiping, by an arm held out and swept across, or on the wheel. The wheel has no ends. `Follow the song` brings the song's own world back.
- `space-stay` keeps a world on screen for the whole dance, on a hot phone, while the next one loads, and when the camera stops.
- `dance-video` films the whole dance with the sound in the room, only when asked for before the countdown ends.
- `dance-leave` ends with the cross, when the app goes to the background, or after 40 seconds with nobody there.

## How to get to it (user POV)

- Tap `Dance with me`, or say “dance with me” or “dans med mig”.
- Stand the phone up, step back and move.

## Driving it with agent-device

Preconditions:

- A simulator has no camera, so Debug builds bring a stick figure that dances a fixed routine. Say so in the report. Only a phone shows the real thing, with [the checklist](../../../../research/dance/CHECKLIST.md).

1. **Open.** From the start screen, press the `Dance with me` button ref. The accessibility tree still lists the screen behind it first, so look for `Let’s dance` further down. On later visits the camera view opens at once.
2. **Start.** Press `Let’s dance`. Expect the countdown without another tap and music starting if none was playing. `Make a video` is offered until the countdown ends.
3. **Move.** Take a screenshot every two seconds. Juju must change with the figure, keep its feet on the floor and never cover the figure's face.
4. **Light.** Expect rings and dust on landings, a wheel behind the helicopter, trails on the figure's hands and confetti once both cheer. Without music it's gold. No light may cover a face. With Reduce Motion only a soft glow on the floor is left. [All genres and the limits for flashing](../../../../research/effects/HANDOVER.md).
5. **Worlds.** Swipe the picture to the right more than 20 times. Every swipe brings another world, all 20 come by, and never `My room`. The accessibility tree always has `World` with its name. Press `Worlds` for the wheel: drag it, tap a planet, press the house, then swipe back out of the room.
6. **Heat.** In a simulator, `defaults write com.mai.agent MAI_DANCE party` dances for an hour, `MAI_SLOW -float 60` plays a phone that can't keep up, and `MAI_HEAT -int 3` a very hot one. The world must stay. The stage says what it does in the log, category `Space`.
7. **Fold.** Unfold, half-fold and close the phone during the dance. It goes on in every posture. Half-folded, the lower half turns into a dance floor of light.
8. **Leave.** Press `Close`. The player is back and the song goes on. Send `dance with me` through `Ask anything` and expect the same view.
9. **Video.** Allow the microphone with `xcrun simctl privacy <device> grant microphone com.mai.agent`. Start again, press `Make a video` before the countdown ends and dance for at least 20 seconds. Expect a red `Filming` sign and, after `Stop dancing`, the whole dance in the shape of the screen, with “danced with Juju” and “Juju is computer-generated” in the picture. The speaker button turns its sound on and pauses the song. `Save video` puts it into Photos, closing the screen deletes it. A simulator has no microphone, so its sound is two clicks a second. `ffprobe` on the file in the app’s `tmp/Dance` shows a video and an audio track of the same length.

## Gotchas

- Reduce Motion keeps Juju's answers small. Test with it on and off.
- Spotify gives no sound levels, so Juju follows the dancer's rhythm there instead of the song's.
- `MAI_DANCE_FOOTAGE` replaces the stick figure with a rendered dancer. The handover shows how.
