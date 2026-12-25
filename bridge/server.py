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
from contextlib import asynccontextmanager, contextmanager, suppress
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from typing import Callable, Iterable, Optional
from weakref import WeakValueDictionary

import httpx
import ytmusicapi
from fastapi import Depends, FastAPI, Header, HTTPException, Query, Request, Response
from fastapi.responses import StreamingResponse

import mp4_header
import stream_window

AUTH_FILE = os.environ.get("YTM_AUTH_FILE", "browser.json")
BRIDGE_TOKEN = os.environ.get("MAI_BRIDGE_TOKEN", "").strip()
STREAM_TIMINGS = os.environ.get("MAI_STREAM_TIMINGS") == "1"
_timing_log = logging.getLogger("uvicorn.error")
VIDEO_ID_RE = re.compile(r"[A-Za-z0-9_-]{11}")
THUMB_SIZE_RE = re.compile(r"=w\d+-h\d+")
YEAR_RE = re.compile(r"(?<!\d)(\d{4})(?!\d)")
STREAM_CACHE_TTL = 1800.0  # 30 minutes (avoids re-extracting during long tracks or locked pauses)
STREAM_CACHE_MAX_ITEMS = 128
STREAM_RETRY_PAUSES = (0.0, 0.4)
SEARCH_CACHE_TTL = 300.0  # 5 minutes (catalog metadata only; never caches /taste)
SEARCH_CACHE_MAX_ITEMS = 128
RELATED_CACHE_TTL = 600.0  # 10 minutes
RELATED_CACHE_MAX_ITEMS = 128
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
    template = next((route.path for route in app.routes if route.path_regex.match(path)), "/other")
    record.args = ("-", method, template, version, status)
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


def _catalog_cache_key(identifier: str, revision: _AuthRevision) -> str:
    return hmac.new(_CATALOG_KEY_SECRET, f"{revision}\x00{identifier}".encode("utf-8"), hashlib.sha256).hexdigest()


@contextmanager
def _upstream(problem: str):
    """YouTube's own errors can hold account details, so an answer only says what went wrong."""
    try:
        yield
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=502, detail=problem) from None


def _consume_task_exception(task: asyncio.Task) -> None:
    if not task.cancelled():
        task.exception()


@dataclass
class _CatalogCacheEntry:
    cached_at: float
    limit: int
    tracks: list[dict]


@dataclass
class _InFlightCall:
    task: asyncio.Task[list[dict]]
    waiters: int = 0


class _CatalogCache:
    """Bounded TTL+LRU metadata cache with opaque keyed digests and in-flight coalescing."""

    def __init__(self, *, ttl: float, max_items: int, empty_ttl: float = 0.0) -> None:
        self.ttl = ttl
        self.empty_ttl = empty_ttl
        self.max_items = max_items
        self._entries: OrderedDict[str, _CatalogCacheEntry] = OrderedDict()
        self._inflight: dict[tuple[str, int], _InFlightCall] = {}

    def _expired(self, entry: _CatalogCacheEntry) -> bool:
        return time.monotonic() - entry.cached_at >= (self.ttl if entry.tracks else self.empty_ttl)

    def _get(self, key: str, limit: int) -> Optional[list[dict]]:
        entry = self._entries.get(key)
        if entry is None or entry.limit < limit or self._expired(entry):
            return None
        self._entries.move_to_end(key)
        return entry.tracks[:limit]

    def _put(self, key: str, limit: int, tracks: list[dict]) -> None:
        for expired in [k for k, entry in self._entries.items() if self._expired(entry)]:
            del self._entries[expired]
        # A longer answer that arrived in the meantime also serves shorter questions.
        if key not in self._entries or self._entries[key].limit <= limit:
            self._entries[key] = _CatalogCacheEntry(time.monotonic(), limit, tracks)
        self._entries.move_to_end(key)
        if len(self._entries) > self.max_items:
            self._entries.popitem(last=False)

    async def get_or_fetch(self, identifier: str, limit: int, fetch: Callable[[], list[dict]]) -> list[dict]:
        revision = _auth_revision()
        key = _catalog_cache_key(identifier, revision)
        cached = self._get(key, limit)
        if cached is not None:
            return cached

        flight = self._inflight.get((key, limit))
        if flight is None:
            async def run() -> list[dict]:
                tracks = await asyncio.to_thread(fetch)
                if revision != _auth_revision():
                    raise HTTPException(status_code=503, detail="Bridge credentials changed. Retry.")
                if tracks or self.empty_ttl:
                    self._put(key, limit, tracks)
                return tracks

            flight = self._inflight[key, limit] = _InFlightCall(asyncio.create_task(run()))
            flight.task.add_done_callback(_consume_task_exception)

        flight.waiters += 1
        try:
            return (await asyncio.shield(flight.task))[:limit]
        finally:
            flight.waiters -= 1
            if not flight.waiters:
                # Nobody wants the answer any more, or everybody has it.
                self._inflight.pop((key, limit), None)
                flight.task.cancel()

    async def cancel_inflight(self) -> None:
        tasks = [flight.task for flight in self._inflight.values()]
        for task in tasks:
            task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)

    def clear(self) -> None:
        self._entries.clear()
        self._inflight.clear()


_search_cache = _CatalogCache(ttl=SEARCH_CACHE_TTL, max_items=SEARCH_CACHE_MAX_ITEMS)
_related_cache = _CatalogCache(ttl=RELATED_CACHE_TTL, max_items=RELATED_CACHE_MAX_ITEMS)
_album_cache = _CatalogCache(ttl=RELATED_CACHE_TTL, max_items=32)
_artist_cache = _CatalogCache(ttl=RELATED_CACHE_TTL, max_items=32)
_topic_cache = _CatalogCache(ttl=RELATED_CACHE_TTL, max_items=64)
_about_cache = _CatalogCache(ttl=RELATED_CACHE_TTL, max_items=64)
_new_releases_cache = _CatalogCache(ttl=NEW_RELEASES_CACHE_TTL, max_items=1, empty_ttl=NEW_RELEASES_EMPTY_TTL)
_catalog_caches = (_search_cache, _related_cache, _album_cache, _artist_cache, _topic_cache, _about_cache, _new_releases_cache)

_ytm_client: Optional[tuple[_AuthRevision, ytmusicapi.YTMusic]] = None
_Stream = tuple[str, dict[str, str], str]  # signed URL, headers, media type
_stream_cache: OrderedDict[str, tuple[float, _Stream]] = OrderedDict()
# A lock is gone as soon as nobody holds it or waits for it.
_resolve_locks: WeakValueDictionary[str, asyncio.Lock] = WeakValueDictionary()
_http_client: Optional[httpx.AsyncClient] = None


@asynccontextmanager
async def lifespan(_app: FastAPI):
    global _http_client
    _http_client = httpx.AsyncClient(
        timeout=httpx.Timeout(connect=10.0, read=30.0, write=10.0, pool=10.0),
        follow_redirects=True,
        limits=httpx.Limits(max_connections=32, max_keepalive_connections=16),
    )
    # Import the resolver off the event loop while the app is still opening.
    # No song URL, account or media is requested by this warm-up.
    warm_tasks = [asyncio.create_task(asyncio.to_thread(importlib.import_module, "yt_dlp"))]
    if WARM_NEW_RELEASES_ON_STARTUP:
        warm_tasks.append(asyncio.create_task(_new_releases()))
    access = logging.getLogger("uvicorn.access")
    access.addFilter(_private_access_log)
    try:
        yield
    finally:
        access.removeFilter(_private_access_log)
        for task in warm_tasks:
            task.cancel()
        await asyncio.gather(*warm_tasks, return_exceptions=True)
        for cache in _catalog_caches:
            await cache.cancel_inflight()
        await stream_window.shutdown()
        await _http_client.aclose()


app = FastAPI(title="Mai YouTube Music Bridge", version="0.3.0", lifespan=lifespan)


def verify_token(x_mai_token: Optional[str] = Header(default=None)):
    if BRIDGE_TOKEN and x_mai_token != BRIDGE_TOKEN:
        raise HTTPException(status_code=401, detail="Invalid or missing X-Mai-Token")


def _validate_video_id(video_id: str) -> None:
    if not VIDEO_ID_RE.fullmatch(video_id):
        raise HTTPException(status_code=400, detail="Invalid YouTube video ID")


def _get_ytm():
    global _ytm_client
    revision = _auth_revision()
    cached = _ytm_client
    if cached is not None and cached[0] == revision:
        return cached[1]
    client = ytmusicapi.YTMusic(AUTH_FILE) if revision is not None else ytmusicapi.YTMusic()
    if revision != _auth_revision():
        raise HTTPException(status_code=503, detail="Bridge credentials changed. Retry.")
    # Publish both fields together, including when worker threads overlap.
    _ytm_client = (revision, client)
    return client


def _text(value: object) -> Optional[str]:
    return (value.strip() or None) if isinstance(value, str) else None


def _best_thumbnail(item: dict) -> Optional[str]:
    thumbs = item.get("thumbnails") or item.get("thumbnail")
    if isinstance(thumbs, dict):
        thumbs = thumbs.get("thumbnails")
    if not isinstance(thumbs, list):
        return None
    best = max(
        (t for t in thumbs if isinstance(t, dict) and _text(t.get("url"))),
        key=lambda t: t["width"] if isinstance(t.get("width"), (int, float)) else 0,
        default=None,
    )
    if not best:
        return None
    url = best["url"]
    # Upscale Googleusercontent album sleeves (often 120x120) to crisp Retina 544x544
    return THUMB_SIZE_RE.sub("=w544-h544", url) if "googleusercontent.com" in url else url


def _parse_year(value: object) -> Optional[int]:
    """The first year in a number or in words such as “Released 2023-08-15”."""
    return next((year for digits in YEAR_RE.findall(str(value)) if 1900 <= (year := int(digits)) <= 2100), None)


def _parse_duration_seconds(item: dict) -> Optional[float]:
    seconds = item.get("duration_seconds")
    if type(seconds) in (int, float) and 0 < seconds < math.inf:
        return float(seconds)
    text = item.get("duration") or item.get("length")
    if not isinstance(text, str) or not re.fullmatch(r"[0-9]+(:[0-9]+){1,2}", text):
        return None
    total = 0
    for part in text.split(":"):
        total = total * 60 + int(part)
    return float(total) or None


def _prefer_standard_duration(tracks: list[dict]) -> list[dict]:
    # Prefer real songs (45s..12m) over 1-hour meditation/mix uploads when available
    standard = [
        t for t in tracks
        if t["duration_seconds"] is None or (45.0 <= t["duration_seconds"] <= 720.0)
    ]
    return standard or tracks


def _artist_names(artists: object) -> str:
    if not isinstance(artists, list):
        return ""
    return ", ".join(name for a in artists if isinstance(a, dict) and (name := _text(a.get("name"))))


def _normalize_track(item: object, shared: dict = {}) -> Optional[dict]:
    """A song the way the app reads it. `shared` has what goes for the whole record it's on."""
    if not isinstance(item, dict) or item.get("isAvailable") is False:
        return None
    video_id = item.get("videoId")
    if not isinstance(video_id, str) or not VIDEO_ID_RE.fullmatch(video_id):
        return None
    album = item.get("album")
    if not isinstance(album, dict):
        album = {"name": album}
    title = item.get("title")
    return {
        "id": video_id,
        "title": title if isinstance(title, str) and title else "Untitled",
        "artist": _artist_names(item.get("artists") or shared.get("artists")) or "Unknown",
        "album": _text(album.get("name")) or shared.get("album"),
        "duration_seconds": _parse_duration_seconds(item),
        "artwork_url": _best_thumbnail(item) or shared.get("artwork_url"),
        "release_year": _parse_year(item.get("year")) or _parse_year(album.get("year")) or shared.get("release_year"),
        **({"explicit": item["isExplicit"]} if type(item.get("isExplicit")) is bool else {}),
    }


def _normalize_all(items: Iterable, shared: dict = {}) -> list[dict]:
    return [track for item in items if (track := _normalize_track(item, shared))]


def _record_songs(record: dict, found: dict = {}, year: Optional[int] = None) -> list[dict]:
    """The songs of an album or a playlist. What they don't say is taken from it, or from where it was found."""
    return _normalize_all(record.get("tracks") or [], {
        "artists": record.get("artists") or found.get("artists"),
        "album": _text(record.get("title")) or _text(found.get("title")),
        "artwork_url": _best_thumbnail(record) or _best_thumbnail(found),
        "release_year": _parse_year(record.get("year")) or _parse_year(found.get("year")) or year,
    })


def _cache_get(video_id: str) -> Optional[_Stream]:
    cached = _stream_cache.get(video_id)
    if not cached or time.monotonic() - cached[0] >= STREAM_CACHE_TTL:
        return None
    _stream_cache.move_to_end(video_id)
    return cached[1]


def _cache_put(video_id: str, stream: _Stream) -> None:
    _stream_cache[video_id] = (time.monotonic(), stream)
    _stream_cache.move_to_end(video_id)
    if len(_stream_cache) > STREAM_CACHE_MAX_ITEMS:
        _stream_cache.popitem(last=False)


def _extract_stream_sync(video_id: str) -> _Stream:
    import yt_dlp  # slow, so it's loaded beside the start

    ydl_opts = {
        "format": "bestaudio[ext=m4a]/bestaudio[acodec^=mp4a]/bestaudio/best",
        # quiet alone still writes errors containing URLs and recording IDs to stderr.
        "logger": logging.Logger("mai.resolver", level=logging.CRITICAL + 1),
        "quiet": True,
        "no_warnings": True,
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

    media_types = {"mp3": "audio/mpeg", "webm": "audio/webm", "opus": "audio/ogg"}
    return stream_url, dict(info.get("http_headers") or {}), media_types.get((info.get("ext") or "").lower(), "audio/mp4")


async def _resolve_stream(video_id: str, refused: Optional[str] = None) -> _Stream:
    """Reuse a signed URL unless it is the one YouTube just refused."""
    cached = _cache_get(video_id)
    if cached and cached[0] != refused:
        return cached

    async with _resolve_locks.setdefault(video_id, asyncio.Lock()):
        # Overlapping reads of one song fail together. Let the first replace the URL.
        cached = _cache_get(video_id)
        if cached and cached[0] != refused:
            return cached
        stream = await asyncio.to_thread(_extract_stream_sync, video_id)
        _cache_put(video_id, stream)
        return stream


@app.get("/health")
async def health():
    return {"status": "ok", "authenticated": Path(AUTH_FILE).exists()}


@app.get("/taste", dependencies=[Depends(verify_token)])
async def taste():
    def _load():
        ytm = _get_ytm()
        found = {"recent": [], "liked": []}
        if Path(AUTH_FILE).exists():
            # One of the two is better than none.
            with suppress(Exception):
                found["recent"] = _normalize_all(ytm.get_history()[:20])
            with suppress(Exception):
                found["liked"] = _normalize_all(ytm.get_liked_songs(limit=25).get("tracks", []))
        return found

    with _upstream("YTM library unavailable"):
        return await asyncio.to_thread(_load)


# Keep playlist searches separate from song searches and account history.
_PLAYLIST_PREFIX = "mai:playlist:"
_PLAYLIST_SPAM = re.compile(r"\b(karaoke|tribute|nightcore|slowed|sped up|full album|1 hour|dj mix|nonstop)\b", re.I)
_COVERS = re.compile(r"\bcovers?\b", re.I)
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
    def spam(text: str) -> bool:
        # Nobody wants covers, unless covers are what they ask for.
        return bool(_PLAYLIST_SPAM.search(text) or _COVERS.search(text) and not _COVERS.search(query))

    # The generic search can be entirely radio streams and fan uploads.
    # Ask for curated lists first. Keep both searches account-free.
    ytm = ytmusicapi.YTMusic()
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
            if not isinstance(title, str) or not isinstance(key, str) or spam(title):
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
            if not 45 <= (t["duration_seconds"] or 0) <= 720 or spam(t["title"] + " " + t["artist"]):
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
        return _prefer_standard_duration(_normalize_all(raw))[:limit]

    with _upstream("YTM search failed"):
        return {"tracks": await _search_cache.get_or_fetch(_canonical_search_query(q), limit, _search)}


@app.get("/topic", dependencies=[Depends(verify_token)])
async def topic(q: str = Query(..., min_length=2, max_length=80), limit: int = Query(40, ge=1, le=60)):
    """Songs from public playlists named after exactly this: “James Bond themes”, “fredagsbar”."""

    def _topic() -> list[dict]:
        return [t for t in _playlist_tracks(q, 72) if t.get("playlist_exact_count")]

    with _upstream("YTM topic lookup failed"):
        return {"tracks": await _topic_cache.get_or_fetch(_canonical_search_query(q), limit, _topic)}


def _find_page(ytm, q: str, kind: str, limit: int) -> Optional[str]:
    return next((hit["browseId"] for hit in ytm.search(q, filter=kind, limit=limit) or [] if hit.get("browseId")), None)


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
        for song in _record_songs(ytm.get_album(record["browseId"]) or {}):
            songs.setdefault(song["id"], song)
    return list(songs.values())


@app.get("/album", dependencies=[Depends(verify_token)])
async def album(q: str = Query(..., min_length=1, max_length=200)):
    """The songs of the best matching album, in order. The app checks that it is the right one."""

    def _album() -> list[dict]:
        ytm = _get_ytm()
        page = _find_page(ytm, q, "albums", limit=5)
        return _record_songs(ytm.get_album(page) or {}) if page else []

    with _upstream("YTM album lookup failed"):
        return {"tracks": await _album_cache.get_or_fetch(_canonical_search_query(q), 100, _album)}


@app.get("/artist", dependencies=[Depends(verify_token)])
async def artist(
    q: str = Query(..., min_length=1, max_length=200),
    new: Optional[str] = Query(None, pattern="^(any|song|album)$"),
):
    """The best known songs of the artist people mean, or the latest ones."""

    def _artist() -> list[dict]:
        ytm = _get_ytm()
        found = _find_page(ytm, q, "artists", limit=3)
        if not found:
            return []
        page = ytm.get_artist(found) or {}
        if new:
            return _latest(ytm, page, new)
        songs = page.get("songs") or {}
        listed = songs.get("results") or []
        if songs.get("browseId"):
            listed = (ytm.get_playlist(songs["browseId"], limit=30) or {}).get("tracks") or listed
        return _normalize_all(listed)

    with _upstream("YTM artist lookup failed"):
        return {"tracks": await _artist_cache.get_or_fetch(f"{new or ''}|{_canonical_search_query(q)}", 100, _artist)}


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
        found = _find_page(ytm, artist, "artists", limit=3) if artist else None
        page = ytm.get_artist(found) if found else None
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

    with _upstream("YTM credits failed"):
        return (await _about_cache.get_or_fetch(f"{video_id}|{_plain(title)}|{_plain(artist)}", 1, _both))[0]


def _release_songs(ytm, item: object, current_year: int) -> list[dict]:
    """The songs of a new release. One that can't be read doesn't cost the others."""
    if not isinstance(item, dict):
        return []
    video_id = item.get("videoId")
    if isinstance(video_id, str) and VIDEO_ID_RE.fullmatch(video_id):
        return _normalize_all([item], {"release_year": current_year})
    with suppress(Exception):
        if item.get("browseId") and (songs := _record_songs(ytm.get_album(item["browseId"]), item, current_year)):
            return songs
    with suppress(Exception):
        if item.get("audioPlaylistId"):
            # What a playlist calls its artists are words from its subtitle.
            playlist = {**ytm.get_playlist(item["audioPlaylistId"], limit=3), "artists": None}
            return _record_songs(playlist, item, current_year)
    return []


def _load_new_releases_sync() -> list[dict]:
    ytm = _get_ytm()
    try:
        releases = ytm.get_explore().get("new_releases")
    except Exception:
        return []
    if not isinstance(releases, list):
        return []

    current_year = datetime.now().year
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as executor:
        by_release = list(executor.map(lambda item: _release_songs(ytm, item, current_year), releases[:10]))

    tracks: dict[str, dict] = {}
    for songs in by_release:
        # Two songs of each, at most.
        enough = len(tracks) + 2
        for song in songs:
            if len(tracks) < enough:
                tracks.setdefault(song["id"], song)
    return _prefer_standard_duration(list(tracks.values()))


async def _new_releases() -> list[dict]:
    with _upstream("YTM new releases unavailable"):
        return await _new_releases_cache.get_or_fetch("", 25, _load_new_releases_sync)


@app.get("/explore/new", dependencies=[Depends(verify_token)])
async def explore_new(limit: int = Query(12, ge=1, le=25)):
    return {"tracks": (await _new_releases())[:limit]}


@app.get("/related/{video_id}", dependencies=[Depends(verify_token)])
async def related(video_id: str, limit: int = Query(6, ge=1, le=20)):
    _validate_video_id(video_id)

    def _related() -> list[dict]:
        ytm = _get_ytm()
        watch = ytm.get_watch_playlist(videoId=video_id, limit=limit + 2) or {}
        return [t for t in _normalize_all(watch.get("tracks") or []) if t["id"] != video_id][:limit]

    with _upstream("YTM related failed"):
        return {"tracks": await _related_cache.get_or_fetch(video_id, limit, _related)}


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

    with _upstream("YTM like failed"):
        return await asyncio.to_thread(_rate)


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
            req = _http_client.build_request(method, url, headers=req_headers)
            return await _http_client.send(req, stream=True)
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
