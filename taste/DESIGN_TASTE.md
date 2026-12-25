# Juju — Visual Taste System

Juju should feel like a small music player with a personality. Give the record, the companion or the current lyric room to be the focus.

## Appearance

- Don't put a logo or wordmark on the companion screen. Juju is the identity. Pair deep ink with a soft paper background, reversing the contrast for dark mode. Juju is Stereo, a plush shape that doubles as a lowercase “m”, with two small pads. The silhouette must read at 28 points. Don't add clothes, horns or detailed hands.
- Let Juju lean toward the listener during a request. The same marks form the eyes, the three thinking dots and the speaking waveform. Move between them without a cut. Hearts take the place of the eyes for a loved song. While music plays, Stereo may turn blue with a tiny trunk for a moment. Keep that rare and short.
- A conversation has the stage to itself. The record steps back, Juju steps forward, and whatever is leaving goes first so words never overlap. Return the record with its queue and scroll position as they were.
- Tie motion to sound. The mouth follows the voice being heard, words light up as they are said, and music fades down and swells back instead of jumping.
- Answer a touch at once. Do slow work, such as opening the microphone, after the first frame has moved and away from the main thread.
- Drive poses with springs that can turn around halfway. Add up phase over time. Deriving it from the clock makes Juju jump when the tempo changes.
- Use SF Rounded for titles, simple text for secondary credits and monospaced digits for time. Keep line measurements steady while lyrics advance.
- Give the primary Play or Pause action a solid fill. Reserve glass for navigation and secondary actions. The composer is the brightest surface on the stage, so it looks like something to type in. A dashed outline and a crossed-out eye mark a private session. Interactive targets should be at least 44 points.
- Respect Reduce Motion. Pause continuous animation while inactive or covered.

## Layout

- Use the system’s vertical toolbar for Profile, shown as Juju’s own face in the listener’s colors, and below it Up Next and Lyrics while a song is loaded. A mood is something to ask for, not a mode. Keep the player clear of the toolbar on the cover. Keep playback and requests within thumb reach. Lyrics and Up Next replace the illustration in place.
- Only a clear wish moves the music. Looking around, connecting an account, a tap on the progress bar and a fond remark all leave the song alone.
- On a wide, flat screen, the player sits next to Up Next or lyrics. Before playback, the second pane has the source, one button and the composer.
- In book mode, give the sleeve one side and keep the interactive controls together on the other. In tabletop mode, let Juju float above the hinge and reflect light onto the deck. Fade the reflection before the track title. Keep touch targets clear of the fold.
- Respect an explicit choice of Up Next or Lyrics across folds. A tap on the waveform restores the stage. Open portrait returns to the sleeve and detail layout with the same lower-right menus.
- Read the active division and occlusion rectangles from SwiftUI. The app window can be offset, resized or shortened by the keyboard. Keep the draft and the selected panel independent of these changes.
