# Reading the prompt as the model

Ten requests I made up, answered with nothing but the finished instructions and tools of a connected request with Apple Music. This is reading, not a run with a real model.

| They say | Where I'd have gone wrong | Now |
| --- | --- | --- |
| “skru op og find noget min farmor ville danse til, ikke dansktop” | `play` asked for “the full musical description”, while the rules say to choose the songs myself | The hint of `play` begins with title by artist |
| “den dér med sweet dreams are made of this, og stop kl 11” | I'd have worked out the seconds until 11. Nothing said that `timed` takes a time without music | The hint says so |
| “add ten more like this but nothing by him” | “Him” can't be removed, because I don't know who it is. `removeArtist` existed and nobody had told me | It's in the list of `player` |
| “30% volume and never play christmas music again lol” | `block` for good or `limits`? | `limits` says it's for this session. “Never” goes to `block` |
| “i'm 34, play what was big when i was 15” | I'd have copied “when I was 15” | It's refused with “ask, or use the years”, so it costs one round |
| “play the first three from Rumours, then Stevie Nicks alone” | Nowhere: `album`, a search and `put_songs` | |
| “pause, my mum is calling, how do i say happy birthday in italian” | Nowhere. After a pause the answer is written, not spoken | |
| “nah” | Nowhere, with the conversation in front of me | |
| “what was on before this, and play it again later tonight” | The phone names the song, so what I say is dropped. That the second wish can't be done, nobody hears | **Open** |
| “hvem har skrevet den her, og spil resten af albummet bagefter” | `playAlbum` cuts the song off. There's no way to put the current album behind it | **Open** |

Both open ones have the same reason: a model may not know which song is on.
