# Dance with me

Read /Users/kristianernst/.t3/projects/mai/research/next/SHARED.md first. It has the owner's words, the ground rules, file ownership and contracts. You are the **Dance** agent. Your lab is /tmp/mai-lab-dance. Your simulator is hostId `local`, deviceId `775CE6F4-45B3-4AC7-A0EA-E5FDB7320EAF` ("Mai Lab Dance"). Open it with the T3 `device_open` tool.

## Goal
Build **Dance with me**: you put the phone down, the front camera sees you, and you and Mai dance together to the song that's playing. Mai amps up its moves relative to yours. Small nods get a gentle groove, going all out gets the big moves. It has to feel like Mai is watching you and enjoying it, and it has to be funny and charming enough that people film it and send it to friends.

## The experience
- **Start** by saying "dance with me" or from one button. The lead wires both, you deliver the view and the exact entry point. One friendly screen explains the camera, once: what it sees, that nothing is recorded or sent, and one button to start. Then a short 3-2-1.
- **The stage.** You, mirrored and large, with Mai dancing beside or in front of you as if it were in the room, on the floor with a contact shadow, never covering your face. Think about the iPhone Duo standing half-folded on a table by itself. That is the perfect hands-free posture and could be the signature shot. Closed, open and half-folded all have to work.
- **Mai answers you.** Follow the whole body with Vision's human body pose, on the device. Work out how much you move, your rhythm, where your weight is and a few clear moves: arms up, jump, spin, clap, sway, squat, wave. Mai mirrors some, answers others with its own version, and builds up with you. A jump gets a jump right away. If you stop, Mai settles down and invites you back with a small gesture. If you leave, Mai looks for you. Two people is a bonus, not a must.
- **Musical.** Stay on the beat of the song when live levels are available, and use your rhythm when they aren't.
- **A finish worth sharing.** After a song or when you stop, offer a short clip. Nothing is recorded unless the person asked for it before dancing, and nothing is saved or shared without a tap. Streamed music must not be in the clip. Say so in one line and leave room for the sound people add in their own app. A small "danced with Mai" mark, and a caption that the dancer is computer generated.
- Keep it simple. As few controls as possible.

## Technical ground
- Delay from your move to Mai's answer under 150 ms if at all possible. Measure each stage. Smooth without lag (a one-euro filter or better). Normalise by body size and distance so a child and a tall adult both reach full energy.
- Camera, Vision and Metal together have to run for a whole song without overheating the phone. Lower the pose rate before anything visible stutters, and react to thermal state and Low Power Mode.
- The companion's choreography (CompanionRig.swift) is yours, except `ThemeReveal`. The normal dancing outside this mode must stay exactly as it is: calm groove, rare big moves. Add one optional environment value for the dance partner next to `.companionMusic`, written so that the Auras agent's changes to CompanionBody.swift and CompanionFrame.swift merge easily. Send the lead that small patch if their file changed.
- The simulator has no camera. Put the source of motion behind a protocol with a camera version and a scripted version, so everything from pose to dance can be tested and demonstrated. Test the Vision part on the Mac with footage we may use: your own rendered mannequin, or clips with a clear free licence (note the source). Never use footage of private people.
- Privacy: frames stay in memory and are dropped at once, no faces are analysed or recognised, no emotion, age or health is inferred, other people in the picture get the same protection, and the camera stops the moment the mode closes or the app leaves the screen. Write the camera permission text for Info.plist and tell the lead.
- VoiceOver, Reduce Motion and people who dance sitting down should have a good time too.

## Prove it
Unit tests for energy, move detection (with false alarms counted), rhythm, smoothing, losing and finding the person, and every permission state. A video of the full experience in the simulator with a scripted dancer, and one of the Vision pipeline following rendered or free footage. Then a short checklist for the owner to try on the real phone, because only that can prove it.

## Deliver
Your files copied into the project once they compile together with the rest, `research/dance/HANDOVER.md` (how it works, numbers, wiring for the lead, open risks), the videos, and a final message in plain language with absolute links: what works, what only a real phone can show, and what you'd do next.
