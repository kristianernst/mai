# Juju · The first eight songs

**With both integration edits, all 30 requests opened with eight songs by at least five lead artists, live and with added delays.** Among the 28 requests that 0.7.0 filled, 18 met both conditions in that release and 13 did in round three. The main patch alone filled all 30 and met both conditions on 27 of the original 28 in each run. Topic search for “string quartets” returned three ensembles. Routing it to the planner restored five.

**Speed and variety.** Across 30 requests the integrated live median was 1.55 s, down from round three’s 2.30 s and close to 0.7.0’s 1.60 s. The 90th percentile was 2.70 s. On eight plain styles the main patch matched the release’s live median of 1.40 s. Both integrated runs took 1.50 s, 0.10 s slower. Twelve live requests had fewer distinct leads than in 0.7.0, including German techno, down from eight to five.

**How it works.** Five artist searches can start together, with a spare for dated material. Ordinary styles get up to 1.2 s before a playlist joins them. For requests that depend on a list, it starts immediately. The planner counts eligible recordings and can search again within four seconds. A refill has one round and 1.35 s. Late lists pass the current filters again. `DJPlan.isShort` requires a short set and successful answers from every source. The caller’s introduction, including silence, is untouched.

**Limits.** An artist’s home or the song’s language can satisfy a country. Asking for lyrics removes the home shortcut. When the language is unknown, the phone can infer it from a title. Titles can mislead, an era profile cannot date a recording, and a “no screaming” list cannot guarantee every vocal. Known recording contradictions still veto a song.

**Reproduction.** Apply `mind.patch` with `git apply` alongside the ear’s separate `ArtistHomes.swift` and `ArtistHomes.bin`. The patch includes the 70,828-byte `SongEarArtists.swift` index from round three. The lead’s whole-app runner used four workers on a private guest bridge plus its separate model lane, with playback and speech stubbed. All 131 focused simulator tests passed on each build. In `RoundThreeTests` the integrated five-artist test took 0.911 s, the missing artist test 0.906 s and the playlist-only test 2.517 s. A pending source at 4.005 s left `isShort` false.

<details>
<summary>All 30 requests · songs / distinct lead artists in the first eight · seconds to plan</summary>

The original runs come from the supplied release and round-three files. Round 4 uses only the main patch and the ear’s country lookup. The last two columns also use the two integration edits below. Each pair starts with a fresh guest bridge. Its second run reuses that bridge and holds artist searches for at least 0.9 s and playlists for at least 2.5 s. Longer network waits still count. The lead measure takes the first credit before a comma. Plain styles are French house, hard rock, solo piano, bebop, K-pop, techno, instrumental hip hop and Irish folk.

| Request | 0.7.0 | Round 3 | Round 4 | Delayed | With route | Route + delay |
|---|---:|---:|---:|---:|---:|---:|
| swedish pop | 8/6 · 2.7 | 8/8 · 2.2 | 8/6 · 1.9 | 8/6 · 1.8 | 8/6 · 1.6 | 8/6 · 1.7 |
| pop sung in swedish | 1/1 · 2.7 | 1/1 · 2.6 | 8/5 · 1.7 | 8/5 · 1.9 | 8/5 · 2.0 | 8/5 · 1.6 |
| norwegian rock | 8/7 · 1.6 | 1/1 · 2.5 | 8/5 · 1.8 | 8/5 · 1.1 | 8/5 · 1.2 | 8/5 · 1.1 |
| french house | 8/6 · 2.4 | 8/8 · 1.6 | 8/5 · 1.0 | 8/5 · 1.1 | 8/5 · 2.7 | 8/5 · 1.0 |
| danish music | 8/3 · 1.3 | 8/2 · 2.0 | 8/7 · 2.3 | 8/7 · 2.2 | 8/5 · 2.3 | 8/5 · 1.8 |
| 1950s jazz | 8/7 · 1.6 | 8/4 · 2.3 | 8/5 · 2.9 | 8/5 · 1.5 | 8/5 · 2.3 | 8/5 · 1.5 |
| jazz from the 50s without vocals | 8/5 · 2.6 | 5/2 · 2.4 | 8/5 · 2.9 | 8/5 · 1.8 | 8/5 · 2.3 | 8/5 · 1.7 |
| german techno | 8/8 · 2.0 | 0/0 · 2.5 | 8/5 · 3.4 | 8/5 · 2.2 | 8/5 · 3.6 | 8/5 · 3.5 |
| italian pop | 8/8 · 2.3 | 8/8 · 2.0 | 8/5 · 2.0 | 8/5 · 1.6 | 8/5 · 1.4 | 8/5 · 1.6 |
| hard rock | 8/6 · 1.3 | 8/8 · 2.3 | 8/5 · 1.4 | 8/5 · 1.5 | 8/5 · 1.5 | 8/5 · 1.6 |
| lofi without any singing | 8/8 · 2.7 | 5/2 · 2.3 | 8/5 · 1.7 | 8/5 · 1.2 | 8/5 · 1.5 | 8/5 · 1.2 |
| jazz without vocals | 8/5 · 1.7 | 5/2 · 2.3 | 8/5 · 1.5 | 8/5 · 1.2 | 8/5 · 1.2 | 8/5 · 0.9 |
| 90s hip hop | 8/8 · 1.6 | 5/2 · 2.4 | 8/5 · 1.5 | 8/5 · 1.5 | 8/5 · 1.9 | 8/5 · 1.6 |
| 1970s rock | 8/4 · 2.0 | 8/8 · 2.0 | 8/5 · 1.7 | 8/5 · 1.9 | 8/5 · 2.1 | 8/5 · 2.1 |
| rock but no live recordings | 8/4 · 1.5 | 8/8 · 2.3 | 8/5 · 2.0 | 8/5 · 2.3 | 8/5 · 2.7 | 8/5 · 2.5 |
| metal but no screaming | 8/5 · 1.7 | 0/0 · 2.5 | 8/8 · 3.3 | 8/8 · 3.2 | 8/8 · 3.4 | 8/5 · 3.0 |
| solo piano | 8/4 · 1.4 | 8/3 · 1.8 | 8/5 · 2.0 | 8/5 · 2.0 | 8/5 · 1.8 | 8/5 · 1.9 |
| string quartets | 10/3 · 1.6 | 10/3 · 4.3 | 10/3 · 3.5 | 10/3 · 1.4 | 8/5 · 1.8 | 8/5 · 1.8 |
| bebop | 8/4 · 1.4 | 8/4 · 1.4 | 8/5 · 1.7 | 8/5 · 1.5 | 8/5 · 1.4 | 8/5 · 1.8 |
| danish hip hop | 8/7 · 1.4 | 8/5 · 2.1 | 8/6 · 1.7 | 8/6 · 1.6 | 8/6 · 1.1 | 8/6 · 1.3 |
| french chanson | 8/8 · 1.5 | 8/8 · 2.0 | 8/5 · 1.2 | 8/5 · 1.0 | 8/5 · 1.2 | 8/5 · 1.6 |
| k-pop | 8/4 · 1.4 | 8/6 · 2.3 | 8/5 · 1.4 | 8/5 · 1.4 | 8/5 · 1.5 | 8/5 · 1.4 |
| spanish guitar | 10/7 · 0.4 | 10/7 · 2.9 | 10/7 · 2.5 | 10/7 · 1.0 | 10/7 · 2.4 | 10/7 · 0.7 |
| female jazz singers | 8/6 · 3.2 | 1/1 · 2.9 | 8/5 · 2.8 | 8/5 · 2.5 | 8/5 · 2.3 | 8/5 · 2.2 |
| techno | 8/4 · 1.4 | 8/4 · 1.4 | 8/5 · 1.1 | 8/5 · 1.1 | 8/5 · 0.8 | 8/5 · 1.0 |
| dansk pop fra 90erne | 8/7 · 1.4 | 19/7 · 3.8 | 8/5 · 1.6 | 8/5 · 1.1 | 8/5 · 1.0 | 8/5 · 1.3 |
| instrumental hip hop | 8/4 · 1.4 | 8/4 · 1.4 | 8/5 · 1.2 | 8/5 · 1.0 | 8/5 · 0.6 | 8/5 · 1.0 |
| swedish house | 0/0 · 1.4 | 0/0 · 2.4 | 8/6 · 1.3 | 8/6 · 1.3 | 8/5 · 1.1 | 8/5 · 1.6 |
| irish folk | 8/4 · 1.4 | 8/6 · 2.2 | 8/5 · 1.5 | 8/5 · 2.2 | 8/5 · 1.5 | 8/5 · 2.1 |
| 60s soul | 8/5 · 2.5 | 8/6 · 2.4 | 8/5 · 1.1 | 8/5 · 1.3 | 8/5 · 1.2 | 8/5 · 1.2 |
| **8 songs** | 28 | 20 | 30 | 30 | 30 | 30 |
| **8 songs, 5 leads among original 28** | 18 | 13 | 27 | 27 | 28 | 28 |
| **Median seconds** | 1.60 | 2.30 | 1.70 | 1.50 | 1.55 | 1.60 |
| **Plain style median** | 1.40 | 1.70 | 1.40 | 1.45 | 1.50 | 1.50 |

</details>

<details>
<summary>Two edits for the lead, outside mind.patch</summary>

The plural “string quartets” takes the topic path in the copied app. Recognize plurals and send the sound to the chamber music planner. On refill, pass the last 30 plays in reverse playback order, including the end of the pending queue. The planner can enforce the seven-in-thirty cap only over the history it receives.

```diff
--- a/Mai/Services/Agent/Direction.swift
+++ b/Mai/Services/Agent/Direction.swift
@@ -326,4 +326,5 @@
                 guard !isOpposite else { return nil }
                 steer.sound = name
+                if name == "string quartet", steer.style == nil { steer.style = "chamber music" }
             case .era(let era): steer.era = era
             case .origin(let origin): (steer.origin, steer.isSung) = (origin, isSung(words, at: index))
@@ -565,5 +566,5 @@
         add("guitar riff, guitar riffs, guitarriff", .sound("guitar riffs"))
         add("big, huge, strong", .filler)
-        add("string quartet, strygekvartet", .sound("string quartet"))
+        add("string quartet, string quartets, strygekvartet, strygekvartetter", .sound("string quartet"))
         add("solo piano, kun klaver", .style("solo piano"))
         add("no live recordings, no live versions, no live, without live recordings, uden live", .exclude(.live))
--- a/Mai/Services/Agent/MaiOrchestrator.swift
+++ b/Mai/Services/Agent/MaiOrchestrator.swift
@@ -4027,7 +4027,7 @@
         let tools = makeTools()
         if forceAgentOverride == nil, limits.active || (reason != .discoverFresh && context.direction?.hasNamedStyle == true) {
-            if reason == .refill, let last = upcomingQueue.last {
-                context.recentQueueHistory = upcomingQueue + context.recentQueueHistory
-                context.currentTrack = last
+            if reason == .refill {
+                context.recentQueueHistory = Array((upcomingQueue.reversed() + recentHistory).prefix(30))
+                context.currentTrack = upcomingQueue.last ?? currentTrack
             }
             return try await dj.planNextSet(reason: reason, context: context, tools: tools)
```
</details>
