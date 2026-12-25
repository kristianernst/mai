# Juju · Planning a whole set

Apply `mind.patch` with `git apply` from the project root. Three changes in `MaiOrchestrator.swift` pass up to 30 queued and recent plays newest first and stop both radio fallbacks from bypassing the request. The only new data is `SongEarArtists.swift` (70,828 bytes, 4,806 artist entries across 282 styles from the existing CC0 profiles and recording joins). Neither binary changed.

**What listeners get.** Check guest credits, voice and sample tags, live albums, original year and sung language at opening and refill. When the language is unknown, Apple’s local title recognizer can corroborate an otherwise matching song. Spotify material never enters it. Artist searches and two targeted public lists can run together. Late results survive up to three minutes and pass the current filters again. Empty refills rotate searches. Short sets explain the shortfall in `spokenIntro`.

A suitable favourite gets a search slot and can win among comparably supported openers. The sequencer limits a lead to seven of 30 slots, prevents six-song alternations and groups identifiable numbered movements by work and lead in order.

**Local replay against the copied 0.7.0 tree.** I used independent requests and frozen guest results, replaying the Swift planner to 30 songs or two empty refills with playback cooldowns.

- In 13 controlled conflicts tried at opening and refill, unsafe admissions fell from 22/26 to 0/26. All 26 safe alternatives survived in both versions. Unlabelled samples and the actual sung language behind a translated title remain uncertain.
- Across 26 language, decade and instrumental combinations, complete sets rose from 6 to 16 and songs from 448 to 596. Five got shorter. Norwegian rock fell from six songs to one and 1950s jazz from 17 to six. Four still fell short of eight.
- Every eleventh catalogue style from the fifth, with four synthetic listeners favouring different seed artists, yielded 132 full sets in both runs. Median artists rose from 12 to 26. Sets with eight appearances by one lead fell from 80 to zero and six-song alternations from four to zero. Neither run repeated recordings within a set. Openers varied by listener on 17/33 styles before and 30/33 after. Favourites got fewer slots overall, 578 down to 244.
- On 17 cold guest requests per build, median time to the first plan went from 1.50 to 1.45 seconds and p90 from 2.47 to 2.06. Both returned eight songs every time. Mac timings exclude playback.

All 120 selected iOS simulator tests passed. The patch recreated the tested files byte-for-byte and passed `git apply --check` against the newer shared tree. That tree has its own extra wait for late lists. Combined runtime and blind scoring remain untested.
