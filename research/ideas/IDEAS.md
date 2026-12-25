# Eight ideas for Mai

23 December 2026. Look at the [board](board.html) first ([picture](board.png)). It takes two minutes.

**Build next: Music for exactly this long.** It is useful every day, one sentence explains it, and the part I doubted passed its test. **First of all**, put the [Lock Screen loop](media/lock-screen-loop.mp4) on the real phone, because only that can show whether it works. **For sharing**, do Mai says it for you once Dance with me has its clip maker. [Hear it](media/greeting.mp4).

## The scores

My judgement, 1 to 5. Delight, usefulness and spreading count double, so 40 is the most. Ease means little work in this code. Safety means few legal, technical and social risks.

| | Idea | Delight | Useful | Spreads | Ease | Safety | Total | Without YouTube Music or Spotify? |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| 1 | Music for exactly this long | 4 | 5 | 4 | 4 | 4 | **34** | Needs some music source. Own files would do |
| 2 | Mai says it for you | 5 | 3 | 5 | 3 | 3 | **32** | Works fully |
| 3 | Mai dances on your Lock Screen | 5 | 3 | 3 | 4 | 4 | **30** | Needs some music source. The picture is ours |
| 4 | Good night, good morning | 4 | 5 | 2 | 3 | 3 | **28** | The alarm works, the music doesn’t |
| 5 | Mai takes requests | 4 | 3 | 5 | 2 | 2 | **28** | No. Needs a big catalogue |
| 6 | Mai in your chats | 4 | 2 | 3 | 5 | 5 | **28** | Works fully |
| 7 | Before or after? | 5 | 2 | 4 | 3 | 2 | **27** | No, and Spotify forbids games |
| 8 | Your month, pressed | 4 | 2 | 4 | 3 | 3 | **26** | Needs listening history. Spotify’s can’t be used |

## The eight

### 1. Music for exactly this long
*“Something Italian, eleven minutes for the pasta.” When the music stops, dinner’s ready.*

- **First ten seconds.** You say it with flour on your hands. Mai: “Three songs. Drain it when I stop.” The first song starts. One line shows the time left and when it ends.
- **On a Tuesday.** Pasta, a shower, a nap, 25 minutes of work, the bus at 8:10. “Until I fall asleep” makes it the sleep timer Mai lacks.
- **Why tell a friend.** “My DJ is my pasta timer” is a whole video. [Barilla](https://www2.eurobest.com/winners/2021/social_and_influencer/entry.cfm?entryid=2158&award=99&order=0&direction=1) got 162,000 followers with eight fixed playlists on the same thought. Mai can do it for any length and any taste.
- **In the code.** Song lengths (`Track.durationSeconds`), the queue and soft fades. Missing: understanding a length or a clock time, choosing the combination, stopping at the end, refitting after a skip or a pause.
- **Effort** small to medium. **Main risk:** pauses, skips and slow starts move the end. Offer an iPhone timer beside it when the end really matters (AlarmKit).
- **Test that could kill it.** Can real songs hit the time at all? Done today, see [below](#what-i-tested). Next: cook pasta with it five times.

### 2. Mai says it for you
*Type one line. Mai says it out loud, dances to a beat it made itself, and you send the clip.*

- **First ten seconds.** “Tell Sofie happy birthday.” Mai performs it for you, full screen. One button: Send. Sofie needs no app.
- **Why send it.** It’s about Sofie, not about the app. That is the strongest pattern in the cases below.
- **In the code.** The voice, the mouth, the dance and the heart. Missing: writing a video file, which Dance with me also needs, and the beat.
- **Effort** medium. **Main risk:** the voice speaks only English, so a Danish greeting would sound wrong. Someone will also make Mai say something nasty. Keep a visible “AI voice” mark. The AI Act also asks for a mark machines can read, and the plain file comment in my sample is not enough for a public release.
- **Test that could kill it.** Send the sample to five friends without explaining. If nobody asks for one, drop it.

### 3. Mai dances on your Lock Screen
*Press play, lock the phone, and Mai keeps dancing in the colours of the album.*

- **First ten seconds.** A song starts, you lock the phone, Mai fills the screen behind the clock. Jazz comes on and Mai changes its step and its light.
- **Why it spreads.** Phones lie on tables, and people ask. The nearest case is Pixel Pals, a pet at the top of the iPhone screen.
- **In the code.** `AudioDirector` already fills in the Lock Screen, and the dance exists for every genre. Missing: a handful of short loops, plus one entry (`MPNowPlayingInfoProperty3x4AnimatedArtwork`). Keep the normal cover for the small picture, and add an off switch.
- **Effort** small. **Main risk:** nobody here has seen it on a Duo. Leave it off for Spotify, whose [rules](https://developer.spotify.com/policy) forbid syncing its music to video.
- **Test that could kill it.** One loop on the real phone, one evening. If it looks bad on the Duo or drains the battery, stop.

### 4. Good night, good morning
*The phone stands half-folded by the bed. Mai falls asleep with your music and wakes up with your alarm.*

- **First ten seconds.** “Good night, seven o’clock.” Mai curls up, the screen goes dark, the music gets quieter over 20 minutes.
- **On a Tuesday.** Every night, on the one piece of furniture where a folding phone makes sense.
- **In the code.** The sleeping pose, fades and the tabletop layout. Missing: the clock and the alarm.
- **Effort** medium. **Main risk:** an app iOS has put to sleep can’t start a stream by itself. The alarm has to ring with a short tune of Mai’s own, and your song starts when you tap.
- **Test that could kill it.** Build number 1 first and use it as a sleep timer for a week. If you don’t, this won’t be used either.

### 5. Mai takes requests
*Guests scan a code and wish for a song in their own browser. Mai reads it out: “Anna wants ABBA.”*

- **First ten seconds.** The phone stands on the table and shows a code. A guest scans it, types “ABBA”, and hears their name.
- **Why it spreads.** Everyone in the room meets Mai without installing anything. Spotify’s shared listening, Jam, reached [100 million hours a month](https://www.marketscreener.com/news/spotify-technology-s-a-jam-reaches-100-million-monthly-listening-hours-ce7c50d8db8ff226).
- **In the code.** Search, queue, voice and blocked artists. Missing: a tiny web page served by the phone itself.
- **Effort** large. **Main risk:** guests must be on the same Wi-Fi, some networks block it, and it depends on the unofficial YouTube Music connection.
- **Test that could kill it.** At the next party, pass the phone around and let people talk to Mai. If nobody wishes for anything, a code won’t help.

### 6. Mai in your chats
*The heart, the sleeper, the ears. Mai’s own poses as stickers.*

- **First ten seconds.** You open the stickers in Messages and send a heart that is also Mai.
- **Why send it.** Stickers get used when words don’t fit. [LINE](https://www.linecorp.com/en/pr/news/en/2019/2699) built a business on them, with a huge chat app behind it, so don’t expect the same.
- **In the code.** All the poses. Missing: a sticker extension and exported files.
- **Effort** small. **Main risk:** few use a character they don’t know yet. It should sign with a free account, but I haven’t tried.
- **Test that could kill it.** Send friends three transparent pictures by hand for a week. Does anyone send one back?

### 7. Before or after?
*Mai plays a song. The table shouts: before or after 1994?*

- **First ten seconds.** “Everyone ready? Was this before or after Thriller?” The song starts. You answer out loud.
- **Why it spreads.** [Hitster](https://globaltoynews.com/2026/09/16/64814/), a card game about song years, claims more than 10 million copies. Don’t borrow its name, cards or timeline.
- **In the code.** Voice, playback, the tabletop layout and the year of 28,999 songs. On a fresh sample 36 of 39 years were right, so only ask about sure ones.
- **Effort** medium. **Main risk:** Spotify’s rules say “Do not create a game, including trivia quizzes”, and YouTube Music is unofficial.
- **Test that could kill it.** Christmas dinner. Play ten songs from Mai and ask the question yourself.

### 8. Your month, pressed
*On the last day Mai presses a record. One ring per day, coloured by what you played.*

- **First ten seconds.** “December is done.” The disc drops behind the cover. You can keep it, spin it or send the picture.
- **Why send it.** Spotify’s recap has the most shares of anything in this list, and a record nobody else has suits your disc collection.
- **In the code.** The listening journal, genres and the disc shelf. Missing: the pressing.
- **Effort** medium. **Main risk:** history is kept for 14 days unless you choose longer, so the month has to be asked for. Never count hours, never compare people.
- **Test that could kill it.** Draw your December by hand and see whether you want to show it to someone.

## Close these gaps first

Not ideas, just things a music app should have. I searched the code and found none of them.

- **A button for AirPlay and speakers.** The sound can already go there, but nothing in Mai lets you choose.
- **A sleep timer.** Comes with number 1.
- **Share this song.** A link and Mai’s own picture, no cover.

## Leave these out

- **Streaks, hunger, a sad Mai.** You asked for nothing that punishes.
- **Two phones dancing together.** Both people need the app first, and SharePlay needs a [paid account](https://developer.apple.com/help/account/reference/supported-capabilities-ios/).
- **Running to the beat.** Mai knows the pace of only 483 songs.
- **Finding a song by humming.** The right tune came first in 8 of 16 tries.
- **Reading your mood from face or voice.** Creepy, and the law is strict.
- **Feeds, friends, leaderboards.** Need a server and moderators.
- **Songs in shared clips, karaoke, remixing.** No rights to the recordings.
- **Apps for Watch and CarPlay.** Later. The normal controls already reach both.

## What 15 cases say

1. **People share themselves and each other, never the app** (1, 2, 4, 10, 11).
2. **A small character that keeps you company can carry an app** (7, 8, 9).
3. **Without a reason to come back, it’s over in weeks** (5, 6, 13).
4. **Put the name in the clip.** Most people who saw Elf Yourself credited the wrong company.

| | Case | What people shared, and how new people came in | What happened | How solid |
| ---: | --- | --- | --- | --- |
| 1 | [Spotify Wrapped](https://techcrunch.com/2025/12/04/spotify-says-wrapped-2025-is-its-biggest-yet-with-200m-users-in-its-first-day), 2025 | Cards about their own year. Friends want theirs | 200 million people and 500 million shares in a day. The AI-heavy 2024 edition was disliked | Spotify’s numbers. Shares include screenshots. Huge existing audience |
| 2 | [Receiptify](https://www.cmu.edu/dietrich/about/aoci/newsletter/volume-five), 2020 | Top songs as a shop receipt | A student built it in a day. 25,000 shares by the next morning | University newsletter. No user count |
| 3 | [Airbuds](https://techcrunch.com/2025/09/17/airbuds-is-the-music-social-network-apple-and-spotify-wish-they-had-built/), 2025 | What they play, live in a widget. Recaps ask you to invite friends | 5 million a month, 1.5 million a day | Company numbers, $10 million raised |
| 4 | [Locket](https://techcrunch.com/2022/01/11/locket-an-app-for-sharing-photos-to-friends-homescreens-hits-the-top-of-the-app-store), 2022 | A photo on a loved one’s Home Screen. Useless alone, so everyone invites | Made as a birthday present. 2 million sign-ups in 11 days, no ads | Good. One TikTok with 5 million views was luck |
| 5 | [BeReal](https://www.tubefilter.com/2024/06/12/game-company-voodoo-acquires-bereal-500-million/), 2022 | One unposed photo a day | Daily users fell 61% in five months. Sold for about €500 million | Good |
| 6 | [Bondee](https://klse.i3investor.com/web/blog/detail/ceomorningbrief/2023-04-28-story-h-272345199-Exposure_of_Secret_Chinese_Connection_Cripples_Rise_of_Viral_App), 2023 | Their avatar and room | 2.6 million downloads in February, 400,000 in March. Distrust and boredom | Good |
| 7 | [Focus Friend](https://techcrunch.com/2025/11/18/hank-greens-focus-friend-is-google-plays-app-of-the-year), 2025 | A bean that knits while you work | First on the App Store, Google’s app of the year | Good, but Hank Green already had a large audience |
| 8 | [Pixel Pals](https://techcrunch.com/2023/10/18/reddit-may-have-killed-apollo-but-the-developers-new-pixel-pals-app-has-hit-50k-subscribers/), 2022 | A pet in the Dynamic Island | About 3.3 million installs in a year, just under 50,000 subscribers | Installs are an estimate. The developer was known |
| 9 | [Bongo Cat](https://www.dexerto.com/gaming/one-of-steams-most-popular-games-is-actually-losing-the-devs-money-3220149/), 2025 | A cat that drums as you type | 194,000 at once, and still losing money | Tradable items inflate the count |
| 10 | [Talking Tom](https://www.entrepreneur.com/science-technology/with-billions-of-app-downloads-and-youtube-views-talking/246484), 2010 | Clips of a cat repeating them | Over a billion views of fan clips by 2015 | Company numbers. Early App Store luck |
| 11 | [Elf Yourself](https://en.wikipedia.org/wiki/Elf_Yourself), 2006 | Friends’ faces on dancing elves, sent to those friends | [193 million visits](https://www.mediapost.com/publications/article/74695/officemax-out-elfs-itself-a-case-study-in-viral-m.html) in winter 2007, 56 million in 2008. Still returns every year | I couldn’t open the 193 million source, only a summary |
| 12 | [Animoji karaoke](https://www.macrumors.com/2017/11/04/animoji-karaoke/), 2017 | Characters lip-syncing | Took off within days. Apple soon used it in ads | No numbers. Rode the iPhone X launch |
| 13 | [Lensa](https://www.statista.com/statistics/1350961/lensa-ai-app-downloads-worldwide/), 2022 | AI portraits of themselves | 19.3 million downloads in December, 1.4 million in January | Summary only, the page is closed |
| 14 | [Hitster](https://globaltoynews.com/2026/09/16/64814/), to 2026 | An evening. Guests buy their own | More than 10 million sold | Company claim |
| 15 | [Barilla Playlist Timer](https://www2.eurobest.com/winners/2021/social_and_influencer/entry.cfm?entryid=2158&award=99&order=0&direction=1), 2021 | Playlists as long as pasta takes | 162,000 followers in about two months | Their own award entry, with paid media |

## What I tested

- **Do real songs fit a time?** [fit.py](media/fit.py) asked the guest bridge for 20 kinds of music. 17 gave seven or more usable songs, 239 in all. For 5, 8, 9, 11, 15, 20, 25 and 30 minutes, every one of the 17 could be combined to end within 20 seconds, and usually within 5. At 45 minutes two of 17 ran out of songs. With only eight songs to choose from it got worse, 73% at 30 minutes, so ask for about 15. This ignores the gap between songs, about half a second each, and whether the songs go well together.
- **Is the Lock Screen possible?** The call compiles for iOS 26. The loop comes from Mai’s own renderer, 1080 × 1440, 1.8 seconds, 0.65 MB, and the seam is no bigger than a normal step between two frames. Not tried on a phone or a simulator.
- **Can Mai make a clip?** Yes, on the Mac, with the app’s renderer and voice. The beat is synthesised, with no samples. Not measured on a phone.
- **What does the free Apple account allow?** Widgets that share data (App Groups) and Health, yes. SharePlay, push messages, NFC and web links that open the app, no. From [Apple’s table](https://developer.apple.com/help/account/reference/supported-capabilities-ios/).

The Mai you see on the board is real. The phone screens around it are drawings, and the chat is invented.

## Every idea I considered

**Send** means people pass it on. **Daily** means a reason to open Mai. Numbers point to the eight.

| | Idea | Kind | Verdict |
| ---: | --- | --- | --- |
| 1 | A set that ends on the minute | Daily | **1** |
| 2 | Arrive with the last note (“until 8:10”) | Daily | Part of 1 |
| 3 | Focus session with Mai beside you | Daily | Part of 1 |
| 4 | Sleep timer that fades | Daily | Part of 1 |
| 5 | Cooking timer with several dishes | Daily | No, the Clock app does it |
| 6 | Tooth brushing song, two minutes | Daily | Part of 1. Don’t aim it at children |
| 7 | Spoken greeting as a clip | Send | **2** |
| 8 | Mai delivers a song with a message | Send | Later, as a link after 2 |
| 9 | Mai sings Happy Birthday | Send | No, the voice can’t sing |
| 10 | Mai as a video reply in calls | Send | No, too much work |
| 11 | Mai dances on the Lock Screen | Both | **3** |
| 12 | Mai in the Dynamic Island | Both | No, music already lives there |
| 13 | Home Screen widget, one tap for my mix | Daily | Later, small |
| 14 | Control Center button for Talk to Mai | Daily | Later, small. The shortcut exists |
| 15 | StandBy face with Mai | Daily | Part of 4 |
| 16 | Bedside mode with alarm | Daily | **4** |
| 17 | Wake up to a song a friend chose | Send | No, needs a server |
| 18 | Morning hello with weather and news | Daily | No, Siri does it |
| 19 | Guests wish for songs by code | Send | **5** |
| 20 | Party vote on the next song | Send | Later, inside 5 |
| 21 | Listening together over FaceTime | Send | No, paid account |
| 22 | Two phones, two Mais dancing | Send | No, both need the app |
| 23 | Mai hops from phone to phone | Send | No, lovely but the same problem |
| 24 | Photo booth with Mai at a party | Send | Belongs to Dance with me |
| 25 | Dance with me | Send | Already being built |
| 26 | Freeze dance | Both | Good second game for Dance with me |
| 27 | Teach Mai a move | Send | Later, inside Dance with me |
| 28 | Sticker pack | Send | **6** |
| 29 | Mai as a Watch face | Daily | No, Apple allows no custom faces |
| 30 | Live wallpaper from Mai | Send | No, 3 does it better |
| 31 | Guess the year | Both | **7** |
| 32 | Name that tune | Both | Later, inside 7 |
| 33 | Who in the family chose this? | Send | No, needs profiles of people |
| 34 | Musical chairs with Mai as host | Send | Later, small and funny |
| 35 | Karaoke with lyrics | Both | No, rights and vocals |
| 36 | Monthly record | Send | **8** |
| 37 | Yearly recap | Send | In December 2027, from 8 |
| 38 | Taste compared with a friend | Send | No, profiles people |
| 39 | “A year ago you played this” | Daily | Later, only if history is kept |
| 40 | Shareable card for one song | Send | Gap, see above |
| 41 | Collect discs by listening | Daily | Yes, as gifts. No countdowns, no lost items |
| 42 | Design your own disc from a photo | Send | Later, fits the disc shelf |
| 43 | Discs from artists in a store | Both | Later, not with Spotify in the app |
| 44 | Lyrics in your language | Daily | Later. Apple and Spotify have it, so it’s no reason to switch |
| 45 | Learn a language with songs | Daily | No, another product |
| 46 | “What is this song about?” | Daily | Later. Must not invent answers |
| 47 | One-minute story about the artist | Daily | Later, from checked facts only |
| 48 | Running to your steps | Daily | No, pace is known for 483 songs |
| 49 | Workout intervals, loud and calm | Daily | Later, with 1 |
| 50 | Commute mode in the car | Daily | No, needs Apple’s approval |
| 51 | Wave to skip a song | Daily | No, the camera would always be on |
| 52 | Fold the phone to pause | Daily | Try it. Cheap, and only a Duo can |
| 53 | Hum to find | Daily | No, not good enough yet |
| 54 | Identify a song in the room | Daily | No, Shazam is built in |
| 55 | Music for a photo you took | Send | Later. Look at colours and place, never at people |
| 56 | Mai reads your diary for a playlist | Daily | No, too private |
| 57 | Mood from face or voice | Daily | No, creepy and strictly regulated |
| 58 | Streaks and a hungry Mai | Daily | No, guilt |
| 59 | Friend feed | Send | No, server and moderation |
| 60 | AI-made songs | Send | No, rights and taste |
| 61 | AirPlay button | Daily | Gap, see above |
| 62 | Smooth transitions between songs | Daily | Later. Spotify forbids it |
| 63 | Quiet hours, softer at night | Daily | Later, one setting |
| 64 | A plush Mai you can hold | Send | One day. Everything here makes it more likely |
