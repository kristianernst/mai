# Mai YouTube Music Bridge

Lightweight FastAPI bridge so the native iOS **Mai** app can search YouTube Music, read your personal library/history, build native YouTube Music radio queues, pre-warm signed audio URLs (`/prefetch/{id}`), and stream HTTP `Range` / `206 Partial Content` audio into `AVQueuePlayer`.

## Local LAN Setup

```bash
cd bridge
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt

# Optional: connect your personal YouTube Music account
ytmusicapi browser   # creates gitignored browser.json

# Optional: require X-Mai-Token auth header (enter the same token in Mai Settings)
export MAI_BRIDGE_TOKEN="your-local-secret"

uvicorn server:app --host 0.0.0.0 --port 8765
```

## Remote 5G Access (Cloudflare Tunnel)

Keep the bridge running on an always-on Mac and stream over 5G from anywhere:

```bash
brew install cloudflared
cd bridge
./start_tunnel.sh
```

`start_tunnel.sh` generates a random `MAI_BRIDGE_TOKEN` in gitignored `bridge/.env`, starts `uvicorn` + `cloudflared` in the background, and prints your `https://*.trycloudflare.com` URL. Enter both in Mai **Settings → Music → YouTube Music** (or open `mai://configure?url=...&token=...` on iPhone).

## Tests

```bash
cd bridge
.venv/bin/pip install pytest
.venv/bin/pytest -v test_server.py
```
