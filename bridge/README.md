# Juju YouTube Music Bridge

Lightweight FastAPI bridge so the native iOS **Juju** app can search YouTube Music, read your personal library/history, build native YouTube Music radio queues, pre-warm signed audio URLs (`/prefetch/{id}`), and stream HTTP `Range` / `206 Partial Content` audio into `AVQueuePlayer`. It passes audio on as it is, except for the length in a song's header (`mp4_header.py`). Apple's player would count that twice and follow every song with a silence as long as the song.

## Local LAN Setup

```bash
cd bridge
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt

# Optional: connect your personal YouTube Music account
ytmusicapi browser   # creates gitignored browser.json

# Optional: require X-Mai-Token auth header (enter the same token in Juju under Profile → Music)
export MAI_BRIDGE_TOKEN="your-local-secret"

uvicorn server:app --host 0.0.0.0 --port 8765
```

## Playback and diagnostics

The app asks the bridge to resolve the next song's signed URL while the current song plays. For MP4 audio up to 8 MiB, overlapping byte ranges can share a single download. Each worker allows three active downloads of this kind. The bridge keeps these bytes in memory and releases them one second after the last reader leaves. It never writes an audio cache to disk.

New readers can join for up to three seconds after a shared download starts. A stalled download, a distant seek, a different signed URL or a larger track uses the direct proxy path. The bridge still checks the token before serving any range.

With the standard Uvicorn launch above, Juju logs route templates and response codes. It removes client addresses, queries and recording IDs from access lines. Restart an older bridge to apply the change. Earlier logs, external proxies and debug traces may still contain private data.

Set `MAI_STREAM_TIMINGS=1` on an isolated local bridge to log direct request timings and shared-read events. See the [Duo playback benchmarks](../benchmarks/RESULTS.md#when-does-the-music-actually-start) for the live and generated-audio tests.

## Finding music

Each of these needs the token when one is set. They answer with songs, best first, or an empty list.

| Request | Answer |
| --- | --- |
| `/search?q=nightcall kavinsky` | Songs that match the words |
| `/search?q=mai:playlist:rainy day jazz` | Songs that turn up in public playlists for those words, without your account |
| `/album?q=rumours fleetwood mac` | The songs of the album, in order |
| `/artist?q=dua lipa` | The artist's best-known songs |
| `/artist?q=dua lipa&new=song` | The latest single. `album` gives the latest album, and `any` gives the single followed by the album, unless the album is older |
| `/related/{id}` | Songs that go with a song |
| `/explore/new` | New releases |

| `/topic?q=james bond themes` | Songs from public playlists named after exactly that |
| `/about/{id}?title=…&artist=…` | Who sang, wrote and produced a song, and the first lines about its artist |

An older bridge doesn't know `/topic`, `/about`, `/album` and `/artist`, and takes `mai:playlist:` for ordinary words. Restart the bridge after updating it.

## Remote 5G Access (Cloudflare Tunnel)

Keep the bridge running on an always-on Mac and stream over 5G from anywhere:

```bash
brew install cloudflared
cd bridge
./start_tunnel.sh
```

`start_tunnel.sh` generates a random `MAI_BRIDGE_TOKEN` in gitignored `bridge/.env`, starts `uvicorn` + `cloudflared` in the background, and prints your `https://*.trycloudflare.com` URL. Enter both in Juju **Profile → Music → YouTube Music**. A `mai://configure?url=...` link asks for confirmation before changing the server. Changing the server clears the previous token. Keep tokens out of links and enter them in Settings.

## Tests

```bash
cd bridge
.venv/bin/pip install pytest
.venv/bin/pytest -v
```
