from __future__ import annotations

import asyncio
import concurrent.futures
import math
import os
import re
import time
from collections import OrderedDict
from contextlib import asynccontextmanager
from datetime import datetime
from pathlib import Path
from typing import Optional

import httpx
from fastapi import Depends, FastAPI, Header, HTTPException, Query, Request, Response
from fastapi.responses import StreamingResponse

AUTH_FILE = os.environ.get("YTM_AUTH_FILE", "browser.json")
BRIDGE_TOKEN = os.environ.get("MAI_BRIDGE_TOKEN", "").strip()
VIDEO_ID_RE = re.compile(r"^[A-Za-z0-9_-]{11}$")
THUMB_SIZE_RE = re.compile(r"=w\d+-h\d+")
YEAR_RE = re.compile(r"(?<!\d)(\d{4})(?!\d)")
STREAM_CACHE_TTL = 1800.0  # 30 minutes (avoids re-extracting during long tracks or locked pauses)
STREAM_CACHE_MAX_ITEMS = 128
NEW_RELEASES_CACHE_TTL = 3600.0  # 1 hour
NEW_RELEASES_EMPTY_TTL = 300.0   # 5 minutes (negative cache on empty/failed upstream)
WARM_NEW_RELEASES_ON_STARTUP = os.environ.get("MAI_WARM_NEW_RELEASES", "1").strip().lower() not in {
    "0",
    "false",
    "no",
    "off",
}

_ytm_client = None
_ytm_mtime: Optional[float] = None
_stream_cache: OrderedDict[str, tuple[float, str, dict[str, str], str]] = OrderedDict()
_resolve_locks: dict[str, asyncio.Lock] = {}
_new_releases_cache: Optional[tuple[float, list[dict]]] = None
_new_releases_lock: Optional[asyncio.Lock] = None
_http_client: Optional[httpx.AsyncClient] = None


def _build_http_client() -> httpx.AsyncClient:
    return httpx.AsyncClient(
        timeout=httpx.Timeout(connect=10.0, read=30.0, write=10.0, pool=10.0),
        follow_redirects=True,
        limits=httpx.Limits(max_connections=32, max_keepalive_connections=16),
    )


@asynccontextmanager
async def lifespan(_app: FastAPI):
    global _http_client
    _http_client = _build_http_client()
    warm_task: Optional[asyncio.Task] = None
    if WARM_NEW_RELEASES_ON_STARTUP and "PYTEST_CURRENT_TEST" not in os.environ:
        warm_task = asyncio.create_task(_warm_new_releases())
    try:
        yield
    finally:
        if warm_task is not None:
            if not warm_task.done():
                warm_task.cancel()
            try:
                await warm_task
            except asyncio.CancelledError:
                pass
            except Exception:
                pass
        if _http_client is not None:
            await _http_client.aclose()
            _http_client = None


app = FastAPI(title="Mai YouTube Music Bridge", version="0.3.0", lifespan=lifespan)


def _get_http_client() -> httpx.AsyncClient:
    global _http_client
    if _http_client is None:
        _http_client = _build_http_client()
    return _http_client


def _lock_for(video_id: str) -> asyncio.Lock:
    lock = _resolve_locks.get(video_id)
    if lock is None:
        if len(_resolve_locks) > 256:
            stale_keys = [k for k, existing in _resolve_locks.items() if not existing.locked()]
            for k in stale_keys:
                _resolve_locks.pop(k, None)
        lock = asyncio.Lock()
        _resolve_locks[video_id] = lock
    return lock


def _get_new_releases_lock() -> asyncio.Lock:
    global _new_releases_lock
    if _new_releases_lock is None:
        _new_releases_lock = asyncio.Lock()
    return _new_releases_lock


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
    if not isinstance(item, dict):
        return None
    thumbs = item.get("thumbnails") or item.get("thumbnail") or []
    if isinstance(thumbs, dict):
        thumbs = thumbs.get("thumbnails") or []
    if not isinstance(thumbs, list) or not thumbs:
        return None

    def _thumb_width(thumb: dict) -> int:
        raw_width = thumb.get("width")
        if isinstance(raw_width, bool) or raw_width is None:
            return 0
        try:
            width = float(raw_width)
            if not math.isfinite(width):
                return 0
            return int(width)
        except (ValueError, TypeError, OverflowError):
            return 0

    best = max(
        (t for t in thumbs if isinstance(t, dict) and isinstance(t.get("url"), str) and t["url"].strip()),
        key=_thumb_width,
        default=None,
    )
    if not best:
        return None
    url = best["url"]
    # Upscale Googleusercontent album sleeves (often 120x120) to crisp Retina 544x544
    if "googleusercontent.com" in url and THUMB_SIZE_RE.search(url):
        url = THUMB_SIZE_RE.sub("=w544-h544", url)
    return url


def _parse_year(value: object) -> Optional[int]:
    if isinstance(value, bool) or value is None:
        return None
    if isinstance(value, int):
        return value if 1900 <= value <= 2100 else None
    if isinstance(value, str):
        for match in YEAR_RE.finditer(value):
            year = int(match.group(1))
            if 1900 <= year <= 2100:
                return year
    return None


def _parse_duration_seconds(item: dict) -> Optional[float]:
    raw_seconds = item.get("duration_seconds")
    if raw_seconds is not None and not isinstance(raw_seconds, bool):
        try:
            parsed = float(raw_seconds)
            if math.isfinite(parsed) and parsed > 0:
                return parsed
        except (ValueError, TypeError):
            pass

    duration_text = item.get("duration") or item.get("length")
    if isinstance(duration_text, str):
        raw_parts = [p.strip() for p in duration_text.split(":")]
        if len(raw_parts) in (2, 3) and all(p.isascii() and p.isdigit() for p in raw_parts):
            try:
                parts = [int(p) for p in raw_parts]
            except (ValueError, TypeError):
                return None
            if len(parts) == 2:
                total = float(parts[0] * 60 + parts[1])
                return total if total > 0 else None
            if len(parts) == 3:
                total = float(parts[0] * 3600 + parts[1] * 60 + parts[2])
                return total if total > 0 else None
    return None


def _prefer_standard_duration(tracks: list[dict]) -> list[dict]:
    # Prefer real songs (45s..12m) over 1-hour meditation/mix uploads when available
    standard = [
        t for t in tracks
        if t["duration_seconds"] is None or (45.0 <= t["duration_seconds"] <= 720.0)
    ]
    return standard if standard else tracks


def _normalize_track(item: dict, default_year: Optional[int] = None) -> Optional[dict]:
    if not isinstance(item, dict):
        return None
    if item.get("isAvailable") is False:
        return None
    video_id = item.get("videoId")
    if not isinstance(video_id, str) or not VIDEO_ID_RE.match(video_id):
        return None
    raw_artists = item.get("artists")
    artists = raw_artists if isinstance(raw_artists, list) else []
    artist_name = ", ".join(
        a["name"].strip()
        for a in artists
        if isinstance(a, dict) and isinstance(a.get("name"), str) and a["name"].strip()
    )
    album = item.get("album")
    if isinstance(album, dict):
        raw_album_name = album.get("name")
        album_name = (
            raw_album_name.strip()
            if isinstance(raw_album_name, str) and raw_album_name.strip()
            else None
        )
        album_year = album.get("year")
    else:
        album_name = album.strip() if isinstance(album, str) and album.strip() else None
        album_year = None
    duration_seconds = _parse_duration_seconds(item)
    release_year = (
        _parse_year(item.get("year"))
        or _parse_year(album_year)
        or _parse_year(default_year)
    )
    raw_title = item.get("title")
    title = raw_title if isinstance(raw_title, str) and raw_title else "Untitled"
    return {
        "id": video_id,
        "title": title,
        "artist": artist_name or "Unknown",
        "album": album_name,
        "duration_seconds": duration_seconds,
        "artwork_url": _best_thumbnail(item),
        "release_year": release_year,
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
        raw = ytm.search(q, filter="songs", limit=min(20, limit * 2)) or []
        tracks = [t for item in raw if (t := _normalize_track(item))]
        chosen = _prefer_standard_duration(tracks)
        return {"tracks": chosen[:limit]}

    try:
        return await asyncio.to_thread(_search)
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"YTM search failed: {exc}") from exc


def _extract_thumbs(item: dict) -> object:
    if _best_thumbnail(item):
        return item.get("thumbnails") or item.get("thumbnail")
    return None


def _enrich_and_normalize(
    raw_track: dict,
    *,
    fallback_album: Optional[str] = None,
    fallback_thumbs: object = None,
    fallback_artists: object = None,
    default_year: Optional[int] = None,
) -> Optional[dict]:
    if not isinstance(raw_track, dict):
        return None
    enriched = dict(raw_track)
    raw_album = enriched.get("album")
    has_album = (
        (
            isinstance(raw_album, dict)
            and isinstance(raw_album.get("name"), str)
            and bool(raw_album["name"].strip())
        )
        or (isinstance(raw_album, str) and bool(raw_album.strip()))
    )
    if not has_album and isinstance(fallback_album, str) and fallback_album.strip():
        enriched["album"] = {"name": fallback_album.strip()}
    if not _best_thumbnail(enriched) and fallback_thumbs:
        enriched["thumbnails"] = fallback_thumbs
    if not enriched.get("artists") and fallback_artists:
        enriched["artists"] = fallback_artists
    return _normalize_track(enriched, default_year=default_year)


def _resolve_release_item(ytm, item: object, current_year: int) -> list[dict]:
    if not isinstance(item, dict):
        return []
    try:
        video_id = item.get("videoId")
        if isinstance(video_id, str) and VIDEO_ID_RE.match(video_id):
            t = _normalize_track(item, default_year=current_year)
            return [t] if t else []

        album_yielded = False
        browse_id = item.get("browseId")
        if isinstance(browse_id, str) and browse_id:
            try:
                album = ytm.get_album(browse_id)
            except Exception:
                album = None
            if isinstance(album, dict):
                album_title = album.get("title") or item.get("title")
                album_thumbs = _extract_thumbs(album) or _extract_thumbs(item)
                album_artists = album.get("artists") or item.get("artists")
                album_year = _parse_year(album.get("year")) or _parse_year(item.get("year")) or current_year
                album_tracks: list[dict] = []
                raw_tracks = album.get("tracks")
                if isinstance(raw_tracks, list):
                    for raw_track in raw_tracks:
                        try:
                            t = _enrich_and_normalize(
                                raw_track,
                                fallback_album=album_title,
                                fallback_thumbs=album_thumbs,
                                fallback_artists=album_artists,
                                default_year=album_year,
                            )
                        except Exception:
                            t = None
                        if t:
                            album_yielded = True
                            album_tracks.append(t)
                if album_yielded:
                    return album_tracks

        audio_playlist_id = item.get("audioPlaylistId")
        if not album_yielded and isinstance(audio_playlist_id, str) and audio_playlist_id:
            try:
                playlist = ytm.get_playlist(audio_playlist_id, limit=3)
            except Exception:
                playlist = None
            if isinstance(playlist, dict):
                playlist_title = playlist.get("title") or item.get("title")
                playlist_thumbs = _extract_thumbs(playlist) or _extract_thumbs(item)
                playlist_artists = item.get("artists")
                playlist_year = (
                    _parse_year(playlist.get("year"))
                    or _parse_year(item.get("year"))
                    or current_year
                )
                playlist_tracks: list[dict] = []
                raw_tracks = playlist.get("tracks")
                if isinstance(raw_tracks, list):
                    for raw_track in raw_tracks:
                        try:
                            t = _enrich_and_normalize(
                                raw_track,
                                fallback_album=playlist_title,
                                fallback_thumbs=playlist_thumbs,
                                fallback_artists=playlist_artists,
                                default_year=playlist_year,
                            )
                        except Exception:
                            t = None
                        if t:
                            playlist_tracks.append(t)
                return playlist_tracks

        return []
    except Exception:
        return []


def _load_new_releases_sync() -> list[dict]:
    ytm = _get_ytm()
    try:
        explore = ytm.get_explore()
    except HTTPException:
        raise
    except Exception:
        return []

    if not isinstance(explore, dict):
        return []

    raw_releases = explore.get("new_releases") or []
    if not isinstance(raw_releases, list):
        return []

    items = raw_releases[:10]
    if not items:
        return []

    current_year = datetime.now().year
    candidates_by_release: list[list[dict]] = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as executor:
        futures = [
            executor.submit(_resolve_release_item, ytm, item, current_year)
            for item in items
        ]
        for fut in futures:
            try:
                candidates_by_release.append(fut.result())
            except Exception:
                candidates_by_release.append([])

    seen_ids: set[str] = set()
    tracks: list[dict] = []
    for candidates in candidates_by_release:
        picked = 0
        for t in candidates:
            if picked >= 2:
                break
            if t["id"] not in seen_ids:
                seen_ids.add(t["id"])
                tracks.append(t)
                picked += 1

    return _prefer_standard_duration(tracks)


def _new_releases_cache_valid(now: float) -> bool:
    if _new_releases_cache is None:
        return False
    cached_at, cached_tracks = _new_releases_cache
    ttl = NEW_RELEASES_CACHE_TTL if cached_tracks else NEW_RELEASES_EMPTY_TTL
    return (now - cached_at) < ttl


async def _refresh_new_releases_cache() -> list[dict]:
    global _new_releases_cache

    now = time.monotonic()
    if _new_releases_cache_valid(now):
        assert _new_releases_cache is not None
        return _new_releases_cache[1]

    async with _get_new_releases_lock():
        now = time.monotonic()
        if _new_releases_cache_valid(now):
            assert _new_releases_cache is not None
            return _new_releases_cache[1]

        tracks = await asyncio.to_thread(_load_new_releases_sync)
        _new_releases_cache = (time.monotonic(), tracks)
        return tracks


async def _warm_new_releases() -> None:
    try:
        await _refresh_new_releases_cache()
    except asyncio.CancelledError:
        raise
    except Exception:
        pass


@app.get("/explore/new", dependencies=[Depends(verify_token)])
async def explore_new(limit: int = Query(12, ge=1, le=25)):
    tracks = await _refresh_new_releases_cache()
    return {"tracks": tracks[:limit]}


@app.get("/related/{video_id}", dependencies=[Depends(verify_token)])
async def related(video_id: str, limit: int = Query(6, ge=1, le=20)):
    _validate_video_id(video_id)

    def _related():
        ytm = _get_ytm()
        watch = ytm.get_watch_playlist(videoId=video_id, limit=limit + 2) or {}
        tracks = [
            t
            for item in (watch.get("tracks") or [])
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
