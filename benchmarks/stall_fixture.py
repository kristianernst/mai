"""Loopback-only test music source. Run with the bridge venv and ffmpeg on PATH.

Request "play signal by test tone". A generated AAC track has a
single network pause. The other tracks remain playable during that pause.
Use --hold 0 --duration 20 for a short uninterrupted automatic transition.
Use --stall-at 36 --hold 54 to interrupt a segmented stream during playback.
Use --hold 0 --fail-next to reject the first queued recording after its probe.
No real music, account or bridge credentials are used.
"""
import argparse
import asyncio
import re
import subprocess
import tempfile
import time
from pathlib import Path

import uvicorn
from fastapi import FastAPI, Request, Response
from fastapi.responses import StreamingResponse

app = FastAPI()
tracks = [
    dict(id=f"mai-tone-{i:02}", title=name, artist=artist, duration_seconds=90)
    for i, (name, artist) in enumerate([
        ("Signal", "Test Tone"), ("Ocean", "Blue Sky"), ("Glass", "Echo"),
        ("Pine", "Letters"), ("South", "Atlas"), ("Vinyl", "Reverse")
    ])
]
audio = {}
segments = {}
resume_at = None
rejected_id = None


@app.get("/health")
def health():
    return {"status": "ok", "authenticated": False}


@app.get("/taste")
def taste():
    return {"liked": [], "recent": []}


@app.get("/search")
@app.get("/explore/new")
@app.get("/related/{video_id}")
def catalog(video_id: str = ""):
    return {"tracks": [t for t in tracks if t["id"] != video_id]}


@app.post("/prefetch/{video_id}")
def prefetch(video_id: str):
    return {"cached": video_id in audio}


@app.get("/stream/part{index}.ts")
async def segment(index: int):
    if index not in segments or resume_at is None:
        return Response(status_code=404)
    if index * 4 >= args.stall_at and (delay := resume_at - time.monotonic()) > 0:
        print(f"Waiting {delay:.3f}s for segment {index}", flush=True)
        await asyncio.sleep(delay)
    return Response(content=segments[index], media_type="video/mp2t")


@app.api_route("/stream/{video_id}", methods=["GET", "HEAD"])
async def stream(video_id: str, request: Request):
    global resume_at, rejected_id
    if video_id not in audio:
        return Response(status_code=404)
    data = audio[video_id]
    if video_id == tracks[0]["id"] and segments:
        if resume_at is None:
            resume_at = time.monotonic() + args.hold
        return Response(content=data, media_type="application/vnd.apple.mpegurl")
    header = request.headers.get("range")
    match = re.fullmatch(r"bytes=(\d+)-(\d*)", header or "bytes=0-")
    if not match:
        return Response(status_code=416)
    first, end = int(match[1]), min(len(data) - 1, int(match[2] or len(data) - 1))
    if first > end:
        return Response(status_code=416)
    headers = {"Accept-Ranges": "bytes", "Content-Length": str(end - first + 1)}
    if header:
        headers["Content-Range"] = f"bytes {first}-{end}/{len(data)}"
    status = 206 if header else 200
    if request.method == "HEAD":
        return Response(headers=headers, status_code=status, media_type="audio/mp4")
    if args.fail_next and video_id != tracks[0]["id"] and (first, end) != (0, 1):
        if rejected_id is None:
            rejected_id = video_id
        if video_id == rejected_id:
            return Response(status_code=403)
    if video_id == tracks[0]["id"] and resume_at is None:
        resume_at = time.monotonic() + args.hold
        print(f"Signal pauses at {args.cut_kib} KiB until t={args.hold}s", flush=True)

    async def chunks():
        offset = first
        while offset <= end:
            stop = min(offset + 16384, end + 1)
            if video_id == tracks[0]["id"]:
                if offset < args.cut_kib * 1024:
                    stop = min(stop, args.cut_kib * 1024)
                    if args.pace:
                        await asyncio.sleep(args.pace)
                elif (delay := resume_at - time.monotonic()) > 0:
                    print(f"Waiting {delay:.3f}s for Signal from byte {offset}", flush=True)
                    await asyncio.sleep(delay)
            yield data[offset:stop]
            offset = stop

    return StreamingResponse(chunks(), headers=headers, status_code=status, media_type="audio/mp4")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=18770)
    parser.add_argument("--duration", type=int, default=90, help="Track length in seconds")
    parser.add_argument("--cut-kib", type=int, default=128)
    parser.add_argument("--hold", type=float, default=24)
    parser.add_argument("--stall-at", type=int, help="Use HLS for Signal and hold segments at this second")
    parser.add_argument("--fail-next", action="store_true", help="Reject the first queued song's audio")
    parser.add_argument("--pace", type=float, default=0, help="Seconds per initial 16 KiB block")
    args = parser.parse_args()
    if not 1 <= args.duration <= 600 or min(args.cut_kib, args.hold, args.pace) < 0:
        parser.error("Use a duration of 1–600 seconds and nonnegative delay settings")
    if args.stall_at is not None and not 0 < args.stall_at < min(args.duration, args.hold):
        parser.error("--stall-at must fall before playback ends and the network resumes")
    with tempfile.TemporaryDirectory() as tmp:
        for i, track in enumerate(tracks):
            track["duration_seconds"] = args.duration
            path = Path(tmp) / f"{i}.m4a"
            subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i",
                            f"sine=frequency={330 + 110*i}:duration={args.duration}", "-c:a", "aac",
                            "-b:a", "128k", "-movflags", "+faststart", str(path)], check=True)
            if i == 0 and args.stall_at is not None:
                # Segments can stop arriving after playback starts. A progressive
                # file can instead leave AVPlayer waiting for its initial buffer.
                subprocess.run(["ffmpeg", "-loglevel", "error", "-i", str(path), "-c:a", "copy",
                                "-hls_time", "4", "-hls_playlist_type", "vod", "part.m3u8"],
                               cwd=tmp, check=True)
                path = Path(tmp) / "part.m3u8"
                for part in Path(tmp).glob("part*.ts"):
                    segments[int(part.stem[4:])] = part.read_bytes()
            audio[track["id"]] = path.read_bytes()
    uvicorn.run(app, host="127.0.0.1", port=args.port)
