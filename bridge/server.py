from __future__ import annotations

import asyncio
import os
import re
import time
from collections import OrderedDict
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Optional

import httpx
from fastapi import Depends, FastAPI, Header, HTTPException, Query, Request, Response
from fastapi.responses import StreamingResponse

AUTH_FILE = os.environ.get("YTM_AUTH_FILE", "browser.json")
BRIDGE_TOKEN = os.environ.get("MAI_BRIDGE_TOKEN", "").strip()
VIDEO_ID_RE = re.compile(r"^[A-Za-z0-9_-]{11}$")
THUMB_SIZE_RE = re.compile(r"=w\d+-h\d+")
STREAM_CACHE_TTL = 1800.0  # 30 minutes (avoids re-extracting during long tracks or locked pauses)
STREAM_CACHE_MAX_ITEMS = 128

_ytm_client = None
_ytm_mtime: Optional[float] = None
_stream_cache: OrderedDict[str, tuple[float, str, dict[str, str], str]] = OrderedDict()
_resolve_locks: dict[str, asyncio.Lock] = {}
_http_client: Optional[httpx.AsyncClient] = None


@asynccontextmanager
async def lifespan(_app: FastAPI):
    global _http_client
    _http_client = httpx.AsyncClient(
        timeout=httpx.Timeout(connect=10.0, read=None, write=10.0, pool=10.0),
        follow_redirects=True,
        limits=httpx.Limits(max_connections=32, max_keepalive_connections=16),
    )
    try:
        yield
    finally:
        if _http_client is not None:
            await _http_client.aclose()
            _http_client = None


app = FastAPI(title="Mai YouTube Music Bridge", version="0.3.0", lifespan=lifespan)


def _get_http_client() -> httpx.AsyncClient:
    global _http_client
    if _http_client is None:
        _http_client = httpx.AsyncClient(
            timeout=httpx.Timeout(connect=10.0, read=None, write=10.0, pool=10.0),
            follow_redirects=True,
        )
    return _http_client


def _lock_for(video_id: str) -> asyncio.Lock:
    lock = _resolve_locks.get(video_id)
    if lock is None:
        if len(_resolve_locks) > 256:
            _resolve_locks.clear()
        lock = asyncio.Lock()
        _resolve_locks[video_id] = lock
    return lock


def verify_token(x_mai_token: Optional[str] = Header(default=None)):
    if BRIDGE_TOKEN and x_mai_token != BRIDGE_TOKEN:
        raise HTTPException(status_code=401, detail="Invalid or missing X-Mai-Token")


def _validate_video_id(video_id: str) -> str:
    if not VIDEO_ID_RE.match(video_id):
        raise HTTPException(status_code=400, detail="Invalid YouTube video ID")
    return video_id


def _get_ytm():
    global _ytm_client, _ytm_mtime
    try:
        from ytmusicapi import YTMusic
    except ImportError as exc:
        raise HTTPException(status_code=500, detail="ytmusicapi is not installed") from exc

    auth_path = Path(AUTH_FILE)
    mtime = auth_path.stat().st_mtime if auth_path.exists() else None
    if _ytm_client is None or mtime != _ytm_mtime:
        _ytm_client = YTMusic(str(auth_path)) if auth_path.exists() else YTMusic()
        _ytm_mtime = mtime
    return _ytm_client


def _best_thumbnail(item: dict) -> Optional[str]:
    thumbs = item.get("thumbnails") or item.get("thumbnail") or []
    if isinstance(thumbs, dict):
        thumbs = thumbs.get("thumbnails") or []
    if not isinstance(thumbs, list) or not thumbs:
        return None
    best = max(
        (t for t in thumbs if isinstance(t, dict) and t.get("url")),
        key=lambda t: int(t.get("width") or 0),
        default=None,
    )
    if not best:
        return None
    url = str(best["url"])
    # Upscale Googleusercontent album sleeves (often 120x120) to crisp Retina 544x544
    if "googleusercontent.com" in url and THUMB_SIZE_RE.search(url):
        url = THUMB_SIZE_RE.sub("=w544-h544", url)
    return url


def _normalize_track(item: dict) -> Optional[dict]:
    video_id = item.get("videoId")
    if not video_id or not VIDEO_ID_RE.match(str(video_id)):
        return None
    artists = item.get("artists") or []
    artist_name = ", ".join(
        a.get("name", "") for a in artists if isinstance(a, dict) and a.get("name")
    )
    album = item.get("album")
    album_name = album.get("name") if isinstance(album, dict) else None
    duration_seconds = item.get("duration_seconds")
    duration_text = item.get("duration") or item.get("length")
    if duration_seconds is None and isinstance(duration_text, str):
        parts = [int(p) for p in duration_text.split(":") if p.isdigit()]
        if len(parts) == 2:
            duration_seconds = parts[0] * 60 + parts[1]
        elif len(parts) == 3:
            duration_seconds = parts[0] * 3600 + parts[1] * 60 + parts[2]
    return {
        "id": video_id,
        "title": item.get("title", "Untitled"),
        "artist": artist_name or "Unknown",
        "album": album_name,
        "duration_seconds": float(duration_seconds) if duration_seconds else None,
        "artwork_url": _best_thumbnail(item),
    }


def _cache_get(video_id: str) -> Optional[tuple[str, dict[str, str], str]]:
    cached = _stream_cache.get(video_id)
    if not cached:
        return None
    if (time.monotonic() - cached[0]) >= STREAM_CACHE_TTL:
        _stream_cache.pop(video_id, None)
        return None
    _stream_cache.move_to_end(video_id)
    return cached[1], cached[2], cached[3]


def _cache_put(video_id: str, stream_url: str, headers: dict[str, str], media_type: str) -> None:
    _stream_cache[video_id] = (time.monotonic(), stream_url, headers, media_type)
    _stream_cache.move_to_end(video_id)
    while len(_stream_cache) > STREAM_CACHE_MAX_ITEMS:
        _stream_cache.popitem(last=False)


def _extract_stream_sync(video_id: str) -> tuple[str, dict[str, str], str]:
    try:
        import yt_dlp
    except ImportError as exc:
        raise HTTPException(status_code=500, detail="yt-dlp is not installed") from exc

    ydl_opts = {
        "format": "bestaudio[ext=m4a]/bestaudio[acodec^=mp4a]/bestaudio/best",
        "quiet": True,
        "no_warnings": True,
        "extract_flat": False,
        "noplaylist": True,
    }
    url = f"https://music.youtube.com/watch?v={video_id}"
    try:
        with yt_dlp.YoutubeDL(ydl_opts) as ydl:
            info = ydl.extract_info(url, download=False)
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"yt-dlp extraction failed: {exc}") from exc

    stream_url = info.get("url")
    if not stream_url:
        raise HTTPException(status_code=404, detail="Could not resolve audio stream")

    headers = dict(info.get("http_headers") or {})
    ext = (info.get("ext") or "m4a").lower()
    mime_map = {
        "m4a": "audio/mp4",
        "mp4": "audio/mp4",
        "mp3": "audio/mpeg",
        "webm": "audio/webm",
        "opus": "audio/ogg",
    }
    media_type = mime_map.get(ext, "audio/mp4")
    return stream_url, headers, media_type


async def _resolve_stream(video_id: str, force_refresh: bool = False) -> tuple[str, dict[str, str], str]:
    if not force_refresh:
        cached = _cache_get(video_id)
        if cached:
            return cached

    async with _lock_for(video_id):
        if not force_refresh:
            cached = _cache_get(video_id)
            if cached:
                return cached
        stream_url, headers, media_type = await asyncio.to_thread(_extract_stream_sync, video_id)
        _cache_put(video_id, stream_url, headers, media_type)
        return stream_url, headers, media_type


@app.get("/health")
def health():
    return {"status": "ok", "authenticated": Path(AUTH_FILE).exists()}


@app.get("/taste", dependencies=[Depends(verify_token)])
async def taste():
    def _load():
        ytm = _get_ytm()
        recent: list[dict] = []
        liked: list[dict] = []
        if Path(AUTH_FILE).exists():
            try:
                for item in ytm.get_history()[:20]:
                    t = _normalize_track(item)
                    if t:
                        recent.append(t)
            except Exception:
                pass
            try:
                liked_playlist = ytm.get_liked_songs(limit=25)
                for item in liked_playlist.get("tracks", []):
                    t = _normalize_track(item)
                    if t:
                        liked.append(t)
            except Exception:
                pass
        return {"recent": recent, "liked": liked}

    return await asyncio.to_thread(_load)


@app.get("/search", dependencies=[Depends(verify_token)])
async def search(q: str = Query(..., min_length=1, max_length=200), limit: int = Query(6, ge=1, le=15)):
    def _search():
        ytm = _get_ytm()
        raw = ytm.search(q, filter="songs", limit=min(20, limit * 2))
        tracks = [t for item in raw if (t := _normalize_track(item))]
        # Prefer real songs (45s..12m) over 1-hour meditation/mix uploads when available
        standard = [
            t for t in tracks
            if t["duration_seconds"] is None or (45.0 <= t["duration_seconds"] <= 720.0)
        ]
        chosen = standard if standard else tracks
        return {"tracks": chosen[:limit]}

    try:
        return await asyncio.to_thread(_search)
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"YTM search failed: {exc}") from exc


@app.get("/related/{video_id}", dependencies=[Depends(verify_token)])
async def related(video_id: str, limit: int = Query(6, ge=1, le=20)):
    _validate_video_id(video_id)

    def _related():
        ytm = _get_ytm()
        watch = ytm.get_watch_playlist(videoId=video_id, limit=limit + 2)
        tracks = [
            t
            for item in watch.get("tracks", [])
            if (t := _normalize_track(item)) and t["id"] != video_id
        ]
        return {"tracks": tracks[:limit]}

    try:
        return await asyncio.to_thread(_related)
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"YTM related failed: {exc}") from exc


@app.post("/like/{video_id}", dependencies=[Depends(verify_token)])
async def like_track(video_id: str):
    _validate_video_id(video_id)

    def _like():
        if not Path(AUTH_FILE).exists():
            return {"liked": False}
        ytm = _get_ytm()
        ytm.rate_song(video_id, "LIKE")
        return {"liked": True}

    try:
        return await asyncio.to_thread(_like)
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"YTM like failed: {exc}") from exc


@app.post("/prefetch/{video_id}", dependencies=[Depends(verify_token)])
async def prefetch_stream(video_id: str):
    """Pre-resolves and caches the signed audio URL so gapless next-track start has zero extraction delay."""
    _validate_video_id(video_id)
    _, _, media_type = await _resolve_stream(video_id)
    return {"cached": True, "media_type": media_type}


@app.api_route("/stream/{video_id}", methods=["GET", "HEAD"], dependencies=[Depends(verify_token)])
async def stream(video_id: str, request: Request):
    _validate_video_id(video_id)

    stream_url, upstream_headers, fallback_mime = await _resolve_stream(video_id)
    client = _get_http_client()
    method = request.method

    async def _open_upstream(url: str, base_headers: dict[str, str]) -> httpx.Response:
        req_headers = dict(base_headers)
        if "range" in request.headers:
            req_headers["Range"] = request.headers["range"]
        req = client.build_request(method, url, headers=req_headers)
        return await client.send(req, stream=True)

    upstream_resp = await _open_upstream(stream_url, upstream_headers)

    # Transparently re-resolve once if a cached signed URL expired during a long locked pause
    if upstream_resp.status_code in (401, 403):
        await upstream_resp.aclose()
        _stream_cache.pop(video_id, None)
        stream_url, upstream_headers, fallback_mime = await _resolve_stream(video_id, force_refresh=True)
        upstream_resp = await _open_upstream(stream_url, upstream_headers)

    response_headers: dict[str, str] = {"Accept-Ranges": "bytes"}
    for key in ("content-length", "content-range", "etag"):
        if key in upstream_resp.headers:
            response_headers[key.title()] = upstream_resp.headers[key]

    media_type = upstream_resp.headers.get("content-type") or fallback_mime

    if method == "HEAD":
        status = upstream_resp.status_code
        await upstream_resp.aclose()
        return Response(status_code=status, media_type=media_type, headers=response_headers)

    async def audio_chunks():
        try:
            async for chunk in upstream_resp.aiter_bytes(chunk_size=65536):
                yield chunk
        finally:
            await upstream_resp.aclose()

    return StreamingResponse(
        audio_chunks(),
        status_code=upstream_resp.status_code,
        media_type=media_type,
        headers=response_headers,
    )
