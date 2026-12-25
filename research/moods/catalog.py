"""Loopback-only recorder/replayer for the silent app probe. Run in lab root."""
import asyncio, json, os, sys, time
from pathlib import Path
from fastapi.responses import JSONResponse

os.environ["MAI_WARM_NEW_RELEASES"] = "0"
sys.path.insert(0, "bridge")
import server
import uvicorn

assert not server.BRIDGE_TOKEN and server._auth_revision() is None
lab = Path("research/moods")
file = lab / "catalog.jsonl"
entries = {r["url"]: r for r in map(json.loads, file.open())} if file.exists() else {}
live = "--live" in sys.argv
gate = asyncio.Semaphore(4)
locks = {}
app = server.app

@app.middleware("http")
async def snapshot(request, call_next):
    path = request.url.path
    if not (path in ("/search", "/explore/new") or path.startswith("/related/")):
        return JSONResponse({}, 404)
    key = path + "?" + request.url.query
    async with gate, locks.setdefault(key, asyncio.Lock()):
        if key in entries:
            entry = entries[key]
            await asyncio.sleep(entry["s"])
        elif not live or len(entries) >= 1450:
            print("MISS", key, flush=True)
            return JSONResponse({}, 503)
        else:
            start = time.monotonic()
            response = await call_next(request)
            data = json.loads(b"".join([part async for part in response.body_iterator]))
            for t in data.get("tracks", []):
                t.pop("artwork_url", None)
            entry = {"url": key, "status": response.status_code,
                     "s": round(time.monotonic()-start, 4), "data": data}
            entries[key] = entry
            with file.open("a") as out:
                print(json.dumps(entry, ensure_ascii=False, separators=(",",":")), file=out)
        return JSONResponse(entry["data"], entry["status"])

uvicorn.run(app, host="127.0.0.1", port=18777, access_log=False)
