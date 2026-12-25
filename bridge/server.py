from __future__ import annotations

import asyncio
import concurrent.futures
import hashlib
import hmac
import importlib
import logging
import math
import os
import re
import secrets
import time
import unicodedata
from collections import OrderedDict
from contextlib import asynccontextmanager
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from typing import Callable, Optional

import httpx
from fastapi import Depends, FastAPI, Header, HTTPException, Query, Request, Response
from fastapi.responses import StreamingResponse

if __package__:
    from . import mp4_header, stream_window
else:
    import mp4_header
    import stream_window

AUTH_FILE = os.environ.get("YTM_AUTH_FILE", "browser.json")
BRIDGE_TOKEN = os.environ.get("MAI_BRIDGE_TOKEN", "").strip()
STREAM_TIMINGS = os.environ.get("MAI_STREAM_TIMINGS") == "1"
_timing_log = logging.getLogger("uvicorn.error")
VIDEO_ID_RE = re.compile(r"^[A-Za-z0-9_-]{11}$")
THUMB_SIZE_RE = re.compile(r"=w\d+-h\d+")
YEAR_RE = re.compile(r"(?<!\d)(\d{4})(?!\d)")
STREAM_CACHE_TTL = 1800.0  # 30 minutes (avoids re-extracting during long tracks or locked pauses)
STREAM_CACHE_MAX_ITEMS = 128
STREAM_RETRY_PAUSES = (0.0, 0.4)
SEARCH_CACHE_TTL = 300.0  # 5 minutes (catalog metadata only; never caches /taste)
SEARCH_CACHE_MAX_ITEMS = 128
RELATED_CACHE_TTL = 600.0  # 10 minutes
RELATED_CACHE_MAX_ITEMS = 128
CATALOG_MAX_INFLIGHT = 64
NEW_RELEASES_CACHE_TTL = 3600.0  # 1 hour
NEW_RELEASES_EMPTY_TTL = 300.0   # 5 minutes (negative cache on empty/failed upstream)
WARM_NEW_RELEASES_ON_STARTUP = os.environ.get("MAI_WARM_NEW_RELEASES", "1").strip().lower() not in {
    "0",
    "false",
    "no",
    "off",
}
_CATALOG_KEY_SECRET = secrets.token_bytes(32)


def _private_access_log(record: logging.LogRecord) -> bool:
    """Keep route and status diagnostics without logging the client's request target."""
    # Uvicorn emits the raw URL even for 401s and 404s. Drop unknown formats.
    if (record.msg != '%s - "%s %s HTTP/%s" %d'
            or not isinstance(record.args, tuple) or len(record.args) != 5):
        return False
    _, method, target, version, status = record.args
    path = target.partition("?")[0]
    if path in {"/health", "/taste", "/search", "/album", "/artist", "/explore/new"}:
        route = path
    elif match := re.fullmatch(r"/(stream|prefetch|related|like)/[^/]+", path):
        route = f"/{match[1]}/{{video_id}}"
    else:
        route = "/other"
    record.args = ("-", method, route, version, status)
    return True


def _canonical_search_query(query: str) -> str:
    normalized = unicodedata.normalize("NFC", query)
    collapsed = " ".join(normalized.split())
    return collapsed.casefold() if collapsed else normalized


_AuthRevision = Optional[tuple[int, int, int, int]]


def _auth_revision() -> _AuthRevision:
    """Distinguish guest, in-place updates and atomic credential replacements."""
    try:
        info = os.stat(AUTH_FILE)
    except FileNotFoundError:
        return None
    except OSError:
        raise HTTPException(status_code=503, detail="Bridge credentials unavailable") from None
    return info.st_dev, info.st_ino, info.st_mtime_ns, info.st_ctime_ns


def _catalog_cache_key(namespace: str, identifier: str, revision: _AuthRevision) -> str:
    payload = f"{revision}\x00{namespace}\x00{identifier}".encode("utf-8")
    return hmac.new(_CATALOG_KEY_SECRET, payload, hashlib.sha256).hexdigest()


async def _fetch_catalog(fetch: Callable[[], list[dict]], revision: _AuthRevision) -> list[dict]:
    tracks = await asyncio.to_thread(fetch)
    if revision != _auth_revision():
        raise HTTPException(status_code=503, detail="Bridge credentials changed. Retry.")
    return tracks


def _consume_task_exception(task: asyncio.Task) -> None:
    if not task.cancelled():
        task.exception()


@dataclass
class _CatalogCacheEntry:
    cached_at: float
    limit: int
    tracks: tuple[dict, ...]


@dataclass
class _InFlightCall:
    task: asyncio.Task[list[dict]]
    waiters: int = 0
    abandoned: bool = False


class _CatalogCache:
    """Bounded TTL+LRU metadata cache with opaque keyed digests and in-flight coalescing."""

    def __init__(
        self,
        *,
        namespace: str,
        ttl: float,
        max_items: int,
        max_inflight: int = CATALOG_MAX_INFLIGHT,
    ) -> None:
        self.namespace = namespace
        self.ttl = ttl
        self.max_items = max_items
        self.max_inflight = max_inflight
        self._entries: OrderedDict[str, _CatalogCacheEntry] = OrderedDict()
        self._inflight: dict[tuple[str, int], _InFlightCall] = {}
        self._hits = 0
        self._misses = 0
        self._coalesced = 0
        self._upstream_calls = 0
        self._upstream_errors = 0
        self._cancellations = 0
        self._evictions = 0
        self._expirations = 0
        self._inflight_bypasses = 0

    def _purge_expired(self, now: float) -> None:
        expired_keys = [
            key
            for key, entry in self._entries.items()
            if (now - entry.cached_at) >= self.ttl
        ]
        for key in expired_keys:
            self._entries.pop(key, None)
            self._expirations += 1

    def _get(self, base_key: str, limit: int) -> Optional[list[dict]]:
        entry = self._entries.get(base_key)
        if entry is None:
            return None
        if (time.monotonic() - entry.cached_at) >= self.ttl:
            self._entries.pop(base_key, None)
            self._expirations += 1
            return None
        if entry.limit < limit:
            return None
        self._entries.move_to_end(base_key)
        return [dict(t) for t in entry.tracks[:limit]]

    def _put(self, base_key: str, limit: int, tracks: list[dict]) -> None:
        if self.max_items <= 0 or self.ttl <= 0:
            return
        now = time.monotonic()
        existing = self._entries.get(base_key)
        if existing is not None:
            if (now - existing.cached_at) < self.ttl and existing.limit > limit:
                self._entries.move_to_end(base_key)
                return
            if (now - existing.cached_at) >= self.ttl:
                self._entries.pop(base_key, None)
                self._expirations += 1

        frozen = tuple(dict(t) for t in tracks)
        self._entries[base_key] = _CatalogCacheEntry(cached_at=now, limit=limit, tracks=frozen)
        self._entries.move_to_end(base_key)

        if len(self._entries) > self.max_items:
            self._purge_expired(now)
        while len(self._entries) > self.max_items:
            self._entries.popitem(last=False)
            self._evictions += 1

    def _prune_stale_inflight(self, loop: asyncio.AbstractEventLoop) -> None:
        stale_keys = [
            key
            for key, existing in self._inflight.items()
            if existing.task.done() or existing.task.get_loop() is not loop
        ]
        for key in stale_keys:
            self._inflight.pop(key, None)

    async def get_or_fetch(
        self,
        identifier: str,
        limit: int,
        fetch_fn: Callable[[], list[dict]],
    ) -> list[dict]:
        revision = _auth_revision()
        base_key = _catalog_cache_key(self.namespace, identifier, revision)
        cached = self._get(base_key, limit)
        if cached is not None:
            self._hits += 1
            return cached

        self._misses += 1
        loop = asyncio.get_running_loop()
        flight_key = (base_key, limit)
        flight = self._inflight.get(flight_key)
        if flight is not None and (flight.task.done() or flight.task.get_loop() is not loop):
            self._inflight.pop(flight_key, None)
            flight = None

        if flight is not None:
            self._coalesced += 1
        else:
            if len(self._inflight) >= self.max_inflight:
                self._prune_stale_inflight(loop)
            if len(self._inflight) >= self.max_inflight:
                self._inflight_bypasses += 1
                self._upstream_calls += 1
                try:
                    tracks = await _fetch_catalog(fetch_fn, revision)
                except asyncio.CancelledError:
                    self._cancellations += 1
                    raise
                except Exception:
                    self._upstream_errors += 1
                    raise
                if tracks:
                    self._put(base_key, limit, tracks)
                return [dict(t) for t in tracks[:limit]]

            self._upstream_calls += 1
            flight_ref: list[_InFlightCall] = []

            async def _run() -> list[dict]:
                current = asyncio.current_task()
                try:
                    tracks = await _fetch_catalog(fetch_fn, revision)
                    if tracks and (not flight_ref or not flight_ref[0].abandoned):
                        self._put(base_key, limit, tracks)
                    return tracks
                except Exception:
                    self._upstream_errors += 1
                    raise
                finally:
                    existing = self._inflight.get(flight_key)
                    if existing is not None and existing.task is current:
                        self._inflight.pop(flight_key, None)

            task = asyncio.create_task(_run())
            task.add_done_callback(_consume_task_exception)
            flight = _InFlightCall(task=task)
            flight_ref.append(flight)
            self._inflight[flight_key] = flight

        flight.waiters += 1
        try:
            tracks = await asyncio.shield(flight.task)
            return [dict(t) for t in tracks[:limit]]
        except asyncio.CancelledError:
            self._cancellations += 1
            raise
        finally:
            flight.waiters -= 1
            if flight.waiters <= 0 and not flight.task.done():
                flight.abandoned = True
                if self._inflight.get(flight_key) is flight:
                    self._inflight.pop(flight_key, None)
                flight.task.cancel()

    async def cancel_inflight(self) -> None:
        loop = asyncio.get_running_loop()
        tasks: list[asyncio.Task] = []
        for key, flight in list(self._inflight.items()):
            if flight.task.get_loop() is loop:
                self._inflight.pop(key, None)
                flight.abandoned = True
                if not flight.task.done():
                    flight.task.cancel()
                    tasks.append(flight.task)
        if tasks:
            await asyncio.gather(*tasks, return_exceptions=True)

    def clear(self) -> None:
        self._entries.clear()
        self._inflight.clear()
        self._hits = 0
        self._misses = 0
        self._coalesced = 0
        self._upstream_calls = 0
        self._upstream_errors = 0
        self._cancellations = 0
        self._evictions = 0
        self._expirations = 0
        self._inflight_bypasses = 0

    def stats(self) -> dict[str, int | float]:
        return {
            "hits": self._hits,
            "misses": self._misses,
            "coalesced": self._coalesced,
            "upstream_calls": self._upstream_calls,
            "upstream_errors": self._upstream_errors,
            "cancellations": self._cancellations,
            "evictions": self._evictions,
            "expirations": self._expirations,
            "inflight_bypasses": self._inflight_bypasses,
            "size": len(self._entries),
            "inflight": len(self._inflight),
            "max_items": self.max_items,
            "max_inflight": self.max_inflight,
            "ttl": self.ttl,
        }


_search_cache = _CatalogCache(
    namespace="search",
    ttl=SEARCH_CACHE_TTL,
    max_items=SEARCH_CACHE_MAX_ITEMS,
    max_inflight=CATALOG_MAX_INFLIGHT,
)
_related_cache = _CatalogCache(
    namespace="related",
    ttl=RELATED_CACHE_TTL,
    max_items=RELATED_CACHE_MAX_ITEMS,
    max_inflight=CATALOG_MAX_INFLIGHT,
)
_album_cache = _CatalogCache(namespace="album", ttl=RELATED_CACHE_TTL, max_items=32)
_artist_cache = _CatalogCache(namespace="artist", ttl=RELATED_CACHE_TTL, max_items=32)
_topic_cache = _CatalogCache(namespace="topic", ttl=RELATED_CACHE_TTL, max_items=64)
_about_cache = _CatalogCache(namespace="about", ttl=RELATED_CACHE_TTL, max_items=64)


def get_catalog_cache_stats() -> dict[str, dict[str, int | float]]:
    return {
        "search": _search_cache.stats(),
        "related": _related_cache.stats(),
    }

_ytm_client = None
_stream_cache: OrderedDict[str, tuple[float, str, dict[str, str], str]] = OrderedDict()
_resolve_locks: dict[str, asyncio.Lock] = {}
_new_releases_cache: Optional[tuple[float, list[dict], _AuthRevision]] = None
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
    # Import the resolver off the event loop while the app is still opening.
    # No song URL, account or media is requested by this warm-up.
    warm_tasks = [asyncio.create_task(asyncio.to_thread(importlib.import_module, "yt_dlp"))]
    if WARM_NEW_RELEASES_ON_STARTUP and "PYTEST_CURRENT_TEST" not in os.environ:
        warm_tasks.append(asyncio.create_task(_warm_new_releases()))
    access = logging.getLogger("uvicorn.access")
    access.addFilter(_private_access_log)
    try:
        yield
    finally:
        access.removeFilter(_private_access_log)
        for task in warm_tasks:
            task.cancel()
        await asyncio.gather(*warm_tasks, return_exceptions=True)
        await _search_cache.cancel_inflight()
        await _related_cache.cancel_inflight()
        await _album_cache.cancel_inflight()
        await _artist_cache.cancel_inflight()
        await _about_cache.cancel_inflight()
        await _topic_cache.cancel_inflight()
        await stream_window.shutdown()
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
    global _ytm_client
    try:
        from ytmusicapi import YTMusic
    except ImportError as exc:
        raise HTTPException(status_code=500, detail="ytmusicapi is not installed") from exc

    revision = _auth_revision()
    cached = _ytm_client
    if cached is not None and cached[0] == revision:
        return cached[1]
    client = YTMusic(str(AUTH_FILE)) if revision is not None else YTMusic()
    if revision != _auth_revision():
        raise HTTPException(status_code=503, detail="Bridge credentials changed. Retry.")
    # Publish both fields together, including when worker threads overlap.
    _ytm_client = (revision, client)
    return client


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
        **({"explicit": item["isExplicit"]} if type(item.get("isExplicit")) is bool else {}),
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
        # quiet alone still writes errors containing URLs and recording IDs to stderr.
        "logger": logging.Logger("mai.resolver", level=logging.CRITICAL + 1),
        "quiet": True,
        "no_warnings": True,
        "extract_flat": False,
        "noplaylist": True,
    }
    url = f"https://music.youtube.com/watch?v={video_id}"
    try:
        with yt_dlp.YoutubeDL(ydl_opts) as ydl:
            info = ydl.extract_info(url, download=False)
    except Exception:
        raise HTTPException(status_code=502, detail="Audio resolution failed") from None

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


async def _resolve_stream(video_id: str, refused: Optional[str] = None) -> tuple[str, dict[str, str], str]:
    """Reuse a signed URL unless it is the one YouTube just refused."""
    cached = _cache_get(video_id)
    if cached and cached[0] != refused:
        return cached

    async with _lock_for(video_id):
        # Overlapping reads of one song fail together. Let the first replace the URL.
        cached = _cache_get(video_id)
        if cached and cached[0] != refused:
            return cached
        stream_url, headers, media_type = await asyncio.to_thread(_extract_stream_sync, video_id)
        _cache_put(video_id, stream_url, headers, media_type)
        return stream_url, headers, media_type


@app.get("/health")
async def health():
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

    try:
        return await asyncio.to_thread(_load)
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=502, detail="YTM library unavailable") from None


# Keep playlist searches separate from song searches and account history.
_PLAYLIST_PREFIX = "mai:playlist:"
_PLAYLIST_SPAM = re.compile(r"\b(karaoke|covers?|tribute|nightcore|slowed|sped up|full album|1 hour|dj mix|nonstop)\b", re.I)
_COVERS_WELCOME = re.compile(r"\b(karaoke|tribute|nightcore|slowed|sped up|full album|1 hour|dj mix|nonstop)\b", re.I)
# Up to three questions at once, with two lists each.
_playlist_workers = concurrent.futures.ThreadPoolExecutor(max_workers=8, thread_name_prefix="playlist")


def _playlist_terms(text: str) -> set[str]:
    text = unicodedata.normalize("NFKC", text).casefold()
    text = re.sub(r"\blo[\W_]*fi\b", "lofi", text)
    text = re.sub(r"\b(?:d(?:\s*&\s*|n)b|drum\s*(?:and|&|n)\s*bass)\b", "dnb", text)
    text = re.sub(r"\bhip[\W_]*hop\b", "hiphop", text)
    words = set(re.findall(r"[^\W_]+", text)) - {"songs", "song", "music", "hits", "the", "for", "and"}
    # “James Bond theme” and “James Bond Themes” are the same wish. Blues isn't blue.
    return {w[:-1] if len(w) > 4 and w.endswith("s") and not w.endswith(("ss", "us", "is", "as")) and w != "blues" else w for w in words}


def _playlist_tracks(query: str, limit: int) -> list[dict]:
    from ytmusicapi import YTMusic

    # Nobody wants covers, unless covers are what they ask for.
    spam = _COVERS_WELCOME if re.search(r"\bcovers?\b", query, re.I) else _PLAYLIST_SPAM

    # The generic search can be entirely radio streams and fan uploads.
    # Ask for curated lists first. Keep both searches account-free.
    ytm = YTMusic()
    words = _playlist_terms(query)
    if not words:
        return []
    core = words - {"classic", "beat", "best", "top", "mix"} or words
    choices = {}
    # Some curated categories use another label. Related lists can supply
    # candidates but can never count as an exact query match.
    neighbours = {"chillhop": {"jazzhop", "lofi"}, "jazzhop": {"chillhop", "lofi"}}
    related = neighbours.get(next(iter(core)), set()) if len(core) == 1 else set()
    answered = False
    for category in ("featured_playlists", "playlists"):
        try:
            hits = ytm.search(query, filter=category, limit=8) or []
        except Exception:
            if category == "playlists" and not choices:
                raise
            continue
        if not isinstance(hits, list):
            continue
        answered = answered or bool(hits)
        for hit in hits[:8]:
            if not isinstance(hit, dict):
                continue
            title = hit.get("title")
            key = hit.get("playlistId") or hit.get("browseId")
            if not isinstance(title, str) or not isinstance(key, str) or spam.search(title):
                continue
            key = key.removeprefix("VL")
            if not re.fullmatch(r"[a-zA-Z0-9_-]{8,100}", key):
                continue
            terms = _playlist_terms(title)
            matches = len(words & terms)
            curated = key.startswith("RDCL")
            # A descriptor like "beats" alone says nothing about the style.
            complete = core <= terms
            adjacent = not complete and curated and bool(terms & related) and not terms & {"christmas", "holiday", "vocals"}
            if not adjacent and (not core & terms or matches * 2 < len(words)):
                continue
            score = (complete, adjacent, matches, curated)
            choices[key] = max(score, choices.get(key, (False, False, 0, False)))
        if sum(complete or adjacent for complete, adjacent, _, _ in choices.values()) >= 2:
            break

    # Any words at all find some playlist. Finding none means that YouTube is busy.
    if not answered:
        raise RuntimeError("The search came back empty")

    def read(key: str) -> list[dict]:
        tracks = (ytm.get_playlist(key, limit=36) or {}).get("tracks")
        return tracks[:36] if isinstance(tracks, list) else []

    keys = sorted(choices, key=choices.get, reverse=True)[:2]
    futures = [_playlist_workers.submit(read, key) for key in keys]
    done, late = concurrent.futures.wait(futures, timeout=1.2)
    # The list that's called exactly this is worth waiting for. An empty answer would mean that nobody has made one.
    wanted = [job for job, key in zip(futures, keys) if choices[key][2] == len(words)] or futures
    until = time.monotonic() + 4
    while late and not any(job in done and not job.exception() for job in wanted) and (left := until - time.monotonic()) > 0:
        more, late = concurrent.futures.wait(late, timeout=left, return_when=concurrent.futures.FIRST_COMPLETED)
        done |= more
    if futures and (all(job.exception() for job in done) or not any(job in done for job in wanted)):
        for job in futures:
            job.cancel()
        raise TimeoutError("No playlist could be read")
    songs = {}
    for i, job in enumerate(futures):
        if job not in done or job.exception() is not None:
            job.cancel()
            continue
        seen = set()
        for rank, item in enumerate(job.result()):
            t = _normalize_track(item)
            if not t or t["artist"] == "Unknown" or t["title"] == "Untitled":
                continue
            if not 45 <= (t["duration_seconds"] or 0) <= 720 or spam.search(t["title"] + " " + t["artist"]):
                continue
            kind = item.get("videoType")
            if kind is not None and (not isinstance(kind, str) or kind in {"MUSIC_VIDEO_TYPE_UGC", "MUSIC_VIDEO_TYPE_PODCAST_EPISODE"}):
                continue
            # Do not pool an instrumental, live take or different featured credit with the original.
            identity = (_canonical_search_query(t["artist"]), _canonical_search_query(t["title"]))
            if identity in seen:
                continue
            seen.add(identity)
            score, song = songs.get(identity, (0, t))
            song["playlist_count"] = song.get("playlist_count", 0) + 1
            exact = choices[keys[i]][2] == len(words)
            song["playlist_exact_count"] = song.get("playlist_exact_count", 0) + int(exact)
            songs[identity] = (score + 1 / (40 + 2 * rank + i), song)
    return [song for _, song in sorted(songs.values(), key=lambda pair: -pair[0])[:limit]]


@app.get("/search", dependencies=[Depends(verify_token)])
async def search(q: str = Query(..., min_length=1, max_length=200), limit: int = Query(6, ge=1, le=15)):
    def _search() -> list[dict]:
        if q.casefold().startswith(_PLAYLIST_PREFIX):
            return _playlist_tracks(q[len(_PLAYLIST_PREFIX):], limit)
        ytm = _get_ytm()
        raw = ytm.search(q, filter="songs", limit=min(20, limit * 2)) or []
        tracks = [t for item in raw if (t := _normalize_track(item))]
        chosen = _prefer_standard_duration(tracks)
        return chosen[:limit]

    try:
        tracks = await _search_cache.get_or_fetch(_canonical_search_query(q), limit, _search)
        return {"tracks": tracks}
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=502, detail="YTM search failed") from None


@app.get("/topic", dependencies=[Depends(verify_token)])
async def topic(q: str = Query(..., min_length=2, max_length=80), limit: int = Query(40, ge=1, le=60)):
    """Songs from public playlists named after exactly this: “James Bond themes”, “fredagsbar”."""

    def _topic() -> list[dict]:
        return [t for t in _playlist_tracks(q, 72) if t.get("playlist_exact_count")]

    try:
        return {"tracks": await _topic_cache.get_or_fetch(_canonical_search_query(q), limit, _topic)}
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=502, detail="YTM topic lookup failed") from None


def _album_songs(ytm, browse_id: str) -> list[dict]:
    record = ytm.get_album(browse_id) or {}
    songs = (
        _enrich_and_normalize(
            song,
            fallback_album=record.get("title"),
            fallback_thumbs=record.get("thumbnails"),
            fallback_artists=record.get("artists"),
            default_year=_parse_year(record.get("year")),
        )
        for song in record.get("tracks") or []
    )
    return [song for song in songs if song]


def _latest(ytm, page: dict, kind: str) -> list[dict]:
    """The newest single, then the newest album if it came out in the same year or later."""

    def newest(section: str) -> Optional[dict]:
        return next((r for r in (page.get(section) or {}).get("results") or [] if r.get("browseId")), None)

    single = newest("singles") if kind != "album" else None
    album = newest("albums") if kind != "song" or not single else None
    if single and album and (_parse_year(album.get("year")) or 0) < (_parse_year(single.get("year")) or 0):
        album = None
    songs: dict[str, dict] = {}
    for record in filter(None, (single, album)):
        for song in _album_songs(ytm, record["browseId"]):
            songs.setdefault(song["id"], song)
    return list(songs.values())


@app.get("/album", dependencies=[Depends(verify_token)])
async def album(q: str = Query(..., min_length=1, max_length=200)):
    """The songs of the best matching album, in order. The app checks that it is the right one."""

    def _album() -> list[dict]:
        ytm = _get_ytm()
        found = next((a for a in ytm.search(q, filter="albums", limit=5) or [] if a.get("browseId")), None)
        return _album_songs(ytm, found["browseId"]) if found else []

    try:
        return {"tracks": await _album_cache.get_or_fetch(_canonical_search_query(q), 100, _album)}
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=502, detail="YTM album lookup failed") from None


@app.get("/artist", dependencies=[Depends(verify_token)])
async def artist(
    q: str = Query(..., min_length=1, max_length=200),
    new: Optional[str] = Query(None, pattern="^(any|song|album)$"),
):
    """The best known songs of the artist people mean, or the latest ones."""

    def _artist() -> list[dict]:
        ytm = _get_ytm()
        found = next((a for a in ytm.search(q, filter="artists", limit=3) or [] if a.get("browseId")), None)
        if not found:
            return []
        page = ytm.get_artist(found["browseId"]) or {}
        if new:
            return _latest(ytm, page, new)
        songs = page.get("songs") or {}
        listed = songs.get("results") or []
        if songs.get("browseId"):
            listed = (ytm.get_playlist(songs["browseId"], limit=30) or {}).get("tracks") or listed
        return [song for item in listed if (song := _normalize_track(item))]

    try:
        return {"tracks": await _artist_cache.get_or_fetch(f"{new or ''}|{_canonical_search_query(q)}", 100, _artist)}
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=502, detail="YTM artist lookup failed") from None


def _plain(text: object) -> str:
    """“Dreams (2004 Remaster)” and “DREAMS” are the same song."""
    return re.sub(r"[\W_]+", " ", re.sub(r"\s*[(\[].*", "", str(text or "").casefold())).strip()


def _song_credits(ytm, video_id: str) -> dict:
    """Empty when the label hasn't handed any in."""
    try:
        return ytm.get_song_credits("MPTC" + video_id) or {}
    except Exception:
        return {}


def _credited(credits: dict, part: str) -> list[str]:
    return [str(name) for name in (credits.get(part) or {}).get("data") or [] if name]


@app.get("/about/{video_id}", dependencies=[Depends(verify_token)])
async def about(video_id: str, title: str = Query("", max_length=200), artist: str = Query("", max_length=200)):
    """Who sang, wrote and produced a song, and what is written about the artist."""
    _validate_video_id(video_id)

    def _song() -> dict:
        ytm = _get_ytm()
        credits = _song_credits(ytm, video_id)
        writers = _credited(credits, "written_by")
        if not writers and title and artist:
            # Another release of the same song often names who wrote it.
            found = ytm.search(f"{title} {artist}", filter="songs", limit=12) or []
            others = [s["videoId"] for s in found
                      if s.get("videoId") not in (None, video_id) and _plain(s.get("title")) == _plain(title)
                      and any(_plain(a.get("name")) == _plain(artist) for a in s.get("artists") or [])][:4]
            with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
                writers = next(filter(None, pool.map(lambda i: _credited(_song_credits(ytm, i), "written_by"), others)), [])
        return {
            "performers": _credited(credits, "performed_by"), "writers": writers, "producers": _credited(credits, "produced_by"),
            "others": [{"role": s["localized_title"], "names": [str(n) for n in s.get("data") or []]}
                       for s in credits.get("other_sections") or [] if s.get("localized_title")],
            "label": next(iter(_credited(credits, "music_metadata_provided_by")), None),
        }

    def _artist() -> Optional[dict]:
        ytm = _get_ytm()
        found = next((a for a in ytm.search(artist, filter="artists", limit=3) or [] if a.get("browseId")), None) if artist else None
        page = ytm.get_artist(found["browseId"]) if found else None
        if not page:
            return None
        songs = [s["title"] for s in (page.get("songs") or {}).get("results") or [] if s.get("title")]
        return {"name": page.get("name"), "about": (page.get("description") or "")[:600], "songs": songs[:6]}

    def _both() -> list[dict]:
        # Half an answer is better than none.
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            song, page = pool.submit(_song), pool.submit(_artist)
            result = song.result()
            try:
                result["artist"] = page.result()
            except Exception:
                result["artist"] = None
        return [result]

    try:
        return (await _about_cache.get_or_fetch(f"{video_id}|{_plain(artist)}", 1, _both))[0]
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=502, detail="YTM credits failed") from None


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
    cached_at, cached_tracks, revision = _new_releases_cache
    ttl = NEW_RELEASES_CACHE_TTL if cached_tracks else NEW_RELEASES_EMPTY_TTL
    return (now - cached_at) < ttl and revision == _auth_revision()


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

        revision = _auth_revision()
        try:
            tracks = await _fetch_catalog(_load_new_releases_sync, revision)
        except HTTPException:
            raise
        except Exception:
            raise HTTPException(status_code=502, detail="YTM new releases unavailable") from None
        _new_releases_cache = (time.monotonic(), tracks, revision)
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

    def _related() -> list[dict]:
        ytm = _get_ytm()
        watch = ytm.get_watch_playlist(videoId=video_id, limit=limit + 2) or {}
        tracks = [
            t
            for item in (watch.get("tracks") or [])
            if (t := _normalize_track(item)) and t["id"] != video_id
        ]
        return tracks[:limit]

    try:
        tracks = await _related_cache.get_or_fetch(video_id, limit, _related)
        return {"tracks": tracks}
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=502, detail="YTM related failed") from None


@app.api_route("/like/{video_id}", methods=["POST", "DELETE"], dependencies=[Depends(verify_token)])
async def like_track(video_id: str, request: Request):
    """`saved` is false for a guest bridge, where there is no account to update."""
    _validate_video_id(video_id)
    liked = request.method == "POST"

    def _rate():
        if not Path(AUTH_FILE).exists():
            return {"liked": False, "saved": False}
        _get_ytm().rate_song(video_id, "LIKE" if liked else "INDIFFERENT")
        return {"liked": liked, "saved": True}

    try:
        return await asyncio.to_thread(_rate)
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=502, detail="YTM like failed") from None


@app.post("/prefetch/{video_id}", dependencies=[Depends(verify_token)])
async def prefetch_stream(video_id: str):
    """Resolve the upcoming track's signed URL while the current track plays."""
    _validate_video_id(video_id)
    _, _, media_type = await _resolve_stream(video_id)
    return {"cached": True, "media_type": media_type}


@app.api_route("/stream/{video_id}", methods=["GET", "HEAD"], dependencies=[Depends(verify_token)])
async def stream(video_id: str, request: Request):
    _validate_video_id(video_id)

    started = time.monotonic()
    stream_url, upstream_headers, fallback_mime = await _resolve_stream(video_id)
    resolved = time.monotonic()
    client = _get_http_client()
    method = request.method
    byte_range = request.headers.get("range", "") if method == "GET" and "if-range" not in request.headers else ""
    if byte_range:
        shared = stream_window.join((video_id, stream_url), byte_range)
        if shared is not None:
            if STREAM_TIMINGS:
                _timing_log.info("stream joined active read")
            return shared

    async def _open_upstream(url: str, base_headers: dict[str, str]) -> httpx.Response:
        req_headers = dict(base_headers)
        if "range" in request.headers:
            req_headers["Range"] = request.headers["range"]
        try:
            req = client.build_request(method, url, headers=req_headers)
            return await client.send(req, stream=True)
        except (httpx.HTTPError, httpx.InvalidURL):
            raise HTTPException(status_code=502, detail="Audio source unavailable") from None

    upstream_resp = await _open_upstream(stream_url, upstream_headers)

    # A signed URL can expire during a long pause, and YouTube sometimes turns
    # away a new one for a moment. Ask again before the listener loses the song.
    for pause in STREAM_RETRY_PAUSES:
        if upstream_resp.status_code not in (401, 403):
            break
        await upstream_resp.aclose()
        await asyncio.sleep(pause)
        stream_url, upstream_headers, fallback_mime = await _resolve_stream(video_id, refused=stream_url)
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

    if byte_range:
        shared = stream_window.begin((video_id, stream_url), byte_range, upstream_resp, media_type)
        if shared is not None:
            if STREAM_TIMINGS:
                _timing_log.info("stream started shared read")
            return shared

    async def audio_chunks():
        first = True
        chunks = upstream_resp.aiter_bytes(chunk_size=65536)
        if upstream_resp.headers.get("content-range", "bytes 0-").startswith("bytes 0-"):
            chunks = mp4_header.from_start(chunks)
        try:
            async for chunk in chunks:
                if first and STREAM_TIMINGS:
                    first = False
                    _timing_log.info(
                        "stream resolve_ms=%.1f first_chunk_ms=%.1f status=%d bytes=%d offset=%s",
                        (resolved - started) * 1000, (time.monotonic() - started) * 1000,
                        upstream_resp.status_code, len(chunk), upstream_resp.headers.get("content-range"),
                    )
                yield chunk
        except httpx.HTTPError:
            # Headers are already sent. Fail the read so the player can retry.
            raise IOError("Interrupted audio stream") from None
        finally:
            await upstream_resp.aclose()

    return StreamingResponse(
        audio_chunks(),
        status_code=upstream_resp.status_code,
        media_type=media_type,
        headers=response_headers,
    )
