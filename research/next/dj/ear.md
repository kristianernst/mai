# The ear

You know what a song is. When someone says “hard rock”, you can tell for each song on the table whether it is, and how sure you are.

1. **A book of styles.** Every style people really ask for, in English and Danish, with other names for it, what it belongs to, what's close to it and what defines it. Several hundred, not fifty-five. For each one the artists it's known for, checked against a source, not only remembered.
2. **What each song is.** Fine styles, sung or instrumental, energy and pace, each with how sure you are and where it comes from. Better on the songs people ask for than complete. Free data to look at first: Wikidata, MusicBrainz core data and ListenBrainz are already in use. Discogs publishes monthly dumps with hundreds of fine styles for each release, and I believe they're CC0. **Check the licence and the size before you build on it.**
3. **Strangers.** Many hits aren't in any table. What can be found out within a second, while the search is running? In how many public playlists for exactly these words does the song appear? What is its artist known for? Does a lyrics database have words for it or call it instrumental? What does its title say? Weigh these against each other and learn the weights from data, not from feeling. LRCLIB listed lyrics for an instrumental by Jinsang when I tried it, so no single source is safe.
4. **Find out why the playlist search for “lofi beats” comes back empty**, and what else is thrown away that shouldn't be. `_playlist_tracks` in `bridge/server.py` reads up to two lists. Give me a patch for the bridge, with tests.
5. **Say how good you are.** Accuracy for each kind of fact on songs you didn't build with, by style and by language, and how well your certainty matches reality. When you say 80% sure, it should be right 80% of the time.

The app may grow by at most 4 MB. A look-up of 40 songs on the phone has to take less than 5 ms. `SongFacts`, `SongKnowledge` and their users should keep working. `research/song-knowledge/` and `research/moods/HANDOVER.md` describe what exists.
