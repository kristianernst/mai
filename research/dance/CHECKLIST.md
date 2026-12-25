# Try it on the phone

About fifteen minutes. Only a real phone can show these things.

**Before you start**: play a song, put the Duo half-folded on a table at hip height, two to three metres of free floor, a normally lit room.

1. **Start.** Say “dance with me”. The first time, one screen explains the camera. Tap **Let’s dance** and allow the camera. *Does the music keep playing the whole time?*
2. **Finding you.** Step back. Juju should count 3, 2, 1 by itself once it sees you, without another tap.
3. **Small to big.** Nod for ten seconds, then step from side to side, then go all out. *Does Juju build up with you? Does it feel like it’s watching you?*
4. **Moves.** Jump. Spin once. Spin three times in a row. Clap. Wave with one hand. Squat. Both arms up. *Does the jump feel instant?*
5. **Lead it.** Do each of these for about four seconds and watch Juju join in, keep going and stop when you do:
   - pump both hands to the beat for disco, then raise both hands once and hold them still for a cheer
   - circle an arm overhead: helicopter (Chirp flies like a hummingbird)
   - right-angled arms: robot
   - glide sideways: moonwalk
   - one flat hand back and forth, as on a record: scratch
   - arms out and a wave through them: body wave
   - only your hips: samba
   - low kicks, then high ones: charleston, then can-can
   - a bow, a slow turn with open arms, headbanging (Chirp pecks), pointing left and right to the ceiling
   - a hand at your ear and the other arm out: sprinkler
   - hands in your armpits and flap: penguin (Chirp struts)
   - quick heels and toes on the spot, feet apart and together, hands down: C-walk. *Does it start within two seconds, and never while you just step from side to side?*
   - both arms up, then dive down with your chest: the worm. *Does it start when you only cheer, or bend down for something?*
   - lean back on bent knees with your arms out: limbo
   - hands on your knees and bounce your hips, with your back to the phone and then facing it: twerk

   *Does it feel like you’re in charge? Does it ever join in when you didn’t mean to?*
6. **Its turn.** Just dance for two minutes. Look for rolls, dips and sweeps blending into each other every four beats. Bigger moves should come about every eight to ten seconds. Repeat with Reduce Motion on to check that the extra rolls and dips stop. When it beckons after a move, do the same move back. It should cheer.
7. **Statues.** Dance hard and stop dead. Juju should freeze as well, and give up after about three seconds.
8. **Go away** and come back. Juju looks for you, then greets you.
9. **On the beat.** Try a slow song and a fast one. *Is Juju on the beat? Also with AirPods?*
10. **Sit down** on a chair, dance with your arms, and lead with them.
11. **Fold it** closed, open and half-folded while you dance. *Does the picture stay upright and mirrored? Does Juju stay off the fold and out of your face?*
12. **A video.** Start again, tap **Make a video** before the countdown ends, dance for a whole song. *Does the red sign show while filming? Is the whole dance in it, with nothing cut off? Is the music in it, and do steps and claps sit on the picture? Does the music get quieter while filming? Is it in Photos after **Save video**?*
13. **Two to four people.** Groove together for a minute and take turns leading. Have the smallest dancer jump, cross paths, hide a wrist, then let one person leave while another keeps dancing. Check for separate hand trails, a clear view of every face, and no freeze or goodbye while someone is still moving. A passerby should not take the lead.
14. **A whole song** without stopping. *Does the phone get hot? Does anything stutter?*

**The numbers.** With the phone on a cable and unlocked:

```sh
DEVICECTL_CHILD_MAI_METER=1 xcrun devicectl device process launch --console --terminate-existing --device "$PHONE_UDID" com.mai.agent
```

Once a second it prints a line such as `MAI_METER looks=30 vision_ms=9.1 light_to_joints_ms=38.0 heat=0`. Good is 30 looks, `light_to_joints_ms` under 60, and `heat` at 0 or 1 after a whole song. The older line with `gpu_ms` should stay under 6.
