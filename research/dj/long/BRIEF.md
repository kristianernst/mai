# Long sets: songs by heart, and the next ones out of a pool

Juju is an iOS DJ app (SwiftUI, Swift 6 strict concurrency, iOS 26). Today it only ever plans about eight songs at a time. Someone who says “a playlist for a party, about 4 hours”, “50 songs for a birthday”, “make it three hours long” or “keep it going until 2” gets a short or wrong queue. You build the part that needs taste: **which songs, and in which order.**

**Where it stands on 24 December 2026:** the app side is in 0.11.0. A model on the phone changes the queue with four tools (`Mai/Services/Agent/QueueTools.swift`), and `MaiOrchestrator.songs(for:)` finds the songs. On Spotify an evening is made of blocks of styles for now (`Occasion.styles(for:)`: dance pop, disco, funk … for a party). That's the right length and the right mood, but nobody would call it a great set: no arc, few surprises, and the songs are whatever the search puts first. That's what your two pieces are for. The requests to try are in `research/dj/requests/queue.txt`.

Two pure, offline pieces. No network, no UI, no state outside the values.

## 1. `Mai/Core/Songs/SongPicks.swift`: what Juju would play by heart

On Spotify the app may not read public playlists, search returns ten hits at most, and nothing may be derived from Spotify's own data. So the choice has to come from Juju's own library (`Mai/Resources/Songs/SongLibrary.bin`, 29,057 songs with year, language, genres, three-step pace and energy, feels; read through `SongLibrary` / `SongRows`), the hand-tagged artists (`Crate`), `StyleBook`, `ArtistHomes` and `SongEar`. The caller then searches the service for each song by name. On YouTube Music the same picks fill up a set when the public playlists run dry.

Please keep exactly this surface, it is being coded against:

```swift
/// A song Juju knows by name. Nobody has looked it up yet.
struct SongPick: Hashable, Sendable {
    let title: String
    let artist: String
}

/// What Juju would play by heart for a wish, in playing order. It only reads what's on the phone.
struct SongPicks: Sendable {
    /// A style, a mood, a decade, a country …
    var direction: Direction
    /// What it's for, as `Occasion.label` or the first of `Occasion.lists` says it: “a party”, “wedding party”, “dinner party”, “road trip”, “dansk fest” …
    var occasion: String?
    /// Playing or waiting already, first to last. None of it comes again, and what's new follows on from it.
    var after: [SongPick] = []
    /// How much the listener likes an artist, by folded name (`SongTitle.fold`). Empty for a new listener.
    var loving: [String: Double] = [:]
    /// Artists they don't want, folded.
    var without: Set<String> = []
    /// Another number, another selection.
    var turn = 0

    /// The next `count` songs of a set that will have `total` in the end. Nil when Juju doesn't know enough of this kind to stand by it.
    func songs(_ count: Int, of total: Int) -> [SongPick]?
}
```

What good means here:

- **It fits.** Hard rock is hard rock, a dinner stays quiet, a children's party has nothing for adults, Danish means Danish. When the library can't say it with some certainty, leave the song out. Nil is better than wrong.
- **People know it.** At an event nobody wants album track nine. The library has no popularity, so find an honest proxy from what's there (crate artists, songs with several known versions, several sources agreeing, chart years …) or add a small new resource file under `Mai/Resources/Songs/` from openly licensed data (Wikidata CC0, for example lists of best-selling singles, chart number ones, wedding or party standards). Document source and licence. Nothing from Spotify, YouTube, Apple or scraped playlists.
- **It has a shape.** A party warms up, peaks, breathes and peaks again. A wedding starts with everybody and ends on the dance floor. A dinner stays level. A road trip alternates. `after.count` and `total` say where in the set we are.
- **Variety.** No artist twice within six songs, at most about one song in twenty by the same artist, unless the wish is narrow. Mixed decades for mixed company, unless a decade was asked for. No Christmas songs unless asked.
- **The listener shows.** `loving` moves the choice within what fits. It never overrules the wish.
- **It holds for 200 songs**, and for the wishes people really have at events: party, birthday, wedding (reception, dinner, dancing), barbecue, dinner, company, New Year's Eve, date night, road trip, workout, study, kids' party, confirmation, office party, bar, café, 60s to 2010s parties, Danish versions of all of those, and every style in `StyleBook`.
- **Fast.** Under 60 ms for the first call on a phone, under 15 ms after that, from any thread.
- Titles in the library are folded (“im not here to make friends”). That's fine for searching. Whoever calls compares folded titles and artists.

## 2. `Mai/Core/Songs/SetArc.swift`: the next songs out of a pool

When public playlists are there, the pool is good already but comes in the playlists' order.

```swift
/// Which songs come next in a long set, out of those that fit.
enum SetArc {
    /// `pool` holds the best first. `after` is what plays and waits, first to last. Returns up to `count` of them, in playing order.
    static func next(_ count: Int, from pool: [Track], after: [Track], of total: Int, for occasion: String?, knowledge: any SongKnowledge) -> [Track]
}
```

Same shape rules as above, so please share the curve between the two. For a Spotify track `knowledge.facts(for:)` is always nil, and then the pool's own order counts, with artists spaced out. The first song of a set has already been chosen by the caller.

## Showing that it works

- Tests in `MaiTests/SongPicksTests.swift` and `MaiTests/SetArcTests.swift` (XCTest like the others, plain sentences as names, no network, quick).
- `research/dj/long/RESULT.md`: for at least 30 wishes and two different listeners, the actual sets with a sober verdict on each: what fits, what doesn't, what you changed because of it. Please listen with the ears of a guest at that party, not of a statistician.
- The share of picks the service really finds: search “title artist” through the test bridge at `http://127.0.0.1:18766/search?q=…&limit=5` (public metadata only, a few per second at most). Folded title and artist have to match.
- A short handover at the top of `RESULT.md`: how it works, what it can't do, what you would do next.

## Ground rules

- Your files: the two Swift files above, their two test files, `research/dj/long/`, and a new resource under `Mai/Resources/Songs/` if you need one. **Nothing else in `Mai/` or `MaiTests/`.** `MaiOrchestrator.swift` and everything in `Mai/Services/Agent/` is being changed at the same time. If you need a change there, write it down in `RESULT.md`.
- Don't run `xcodegen` in the project directory and don't touch `Mai.xcodeproj`. Work in a copy (`rsync` the project to `/tmp/juju-long`, without `build/`), generate and build there with your own DerivedData, and copy your finished files back. The pure parts also compile with plain `swiftc` on the Mac, which is much quicker to iterate on.
- Make your own disposable simulator. Leave every other simulator, the phone and ports 8765, 18767 and 18768 alone. The Mac is shared, so leave the CPU some room.
- Code style: the comments and names in this project are plain, short sentences. Match them. No clever abstractions, as little code as does the job, no dead ends left behind.
- Never write anything about the user of this Mac into a file or a request. No accounts, no audio, no secrets. Don't commit.
- Privacy: everything stays on the phone. No model sees Spotify content. Artist preferences are the listener's own and are only read, never stored by this code.
