from __future__ import annotations

import asyncio
import threading
import time
from datetime import datetime
from unittest.mock import MagicMock, patch

import httpx
import pytest
from fastapi import HTTPException
from fastapi.testclient import TestClient

import server


@pytest.fixture(autouse=True)
def reset_bridge_state(monkeypatch):
    server._stream_cache.clear()
    server._resolve_locks.clear()
    server._new_releases_cache = None
    server._new_releases_lock = None
    server._ytm_client = None
    server._ytm_mtime = None
    monkeypatch.setattr(server, "BRIDGE_TOKEN", "")
    yield
    server._stream_cache.clear()
    server._resolve_locks.clear()
    server._new_releases_cache = None
    server._new_releases_lock = None


def test_health_endpoint():
    with TestClient(server.app) as client:
        resp = client.get("/health")
        assert resp.status_code == 200
        body = resp.json()
        assert body["status"] == "ok"
        assert isinstance(body["authenticated"], bool)


def test_token_auth_enforced(monkeypatch):
    monkeypatch.setattr(server, "BRIDGE_TOKEN", "super-secret-mai-token")
    with TestClient(server.app) as client:
        # Health stays open for reachability probe; protected routes reject missing/wrong token
        assert client.get("/health").status_code == 200
        assert client.get("/search", params={"q": "daft punk"}).status_code == 401
        assert client.get("/search", params={"q": "daft punk"}, headers={"X-Mai-Token": "wrong"}).status_code == 401
        assert client.get("/related/dQw4w9WgXcQ").status_code == 401
        assert client.get("/stream/dQw4w9WgXcQ").status_code == 401
        assert client.get("/explore/new").status_code == 401
        assert client.get("/explore/new", headers={"X-Mai-Token": "wrong"}).status_code == 401


def test_video_id_validation_rejects_injection():
    with TestClient(server.app) as client:
        for bad_id in ["short", "too_long_video_id_123", "abc$1234567", "..123456789"]:
            assert client.get(f"/related/{bad_id}").status_code == 400
            assert client.get(f"/stream/{bad_id}").status_code == 400
            assert client.post(f"/like/{bad_id}").status_code == 400
            assert client.post(f"/prefetch/{bad_id}").status_code == 400


def test_normalize_track_upscales_googleusercontent_thumbnails():
    raw = {
        "videoId": "dQw4w9WgXcQ",
        "title": "Digital Love",
        "artists": [{"name": "Daft Punk"}],
        "album": {"name": "Discovery"},
        "duration": "4:58",
        "thumbnails": [
            {"url": "https://lh3.googleusercontent.com/abc=w60-h60-l90-rj", "width": 60},
            {"url": "https://lh3.googleusercontent.com/abc=w120-h120-l90-rj", "width": 120},
        ],
    }
    track = server._normalize_track(raw)
    assert track is not None
    assert track["id"] == "dQw4w9WgXcQ"
    assert track["artist"] == "Daft Punk"
    assert track["album"] == "Discovery"
    assert track["duration_seconds"] == 298.0
    assert track["artwork_url"] == "https://lh3.googleusercontent.com/abc=w544-h544-l90-rj"


def test_search_and_related_endpoints_with_mock_ytm():
    fake_ytm = MagicMock()
    fake_ytm.search.return_value = [
        {
            "videoId": "a1b2c3d4e5f",
            "title": "Veridis Quo",
            "artists": [{"name": "Daft Punk"}],
            "album": {"name": "Discovery"},
            "duration_seconds": 344,
            "thumbnails": [{"url": "https://lh3.googleusercontent.com/x=w120-h120-l90-rj", "width": 120}],
        }
    ]
    fake_ytm.get_watch_playlist.return_value = {
        "tracks": [
            {"videoId": "a1b2c3d4e5f", "title": "Veridis Quo", "artists": [{"name": "Daft Punk"}], "length": "5:44"},
            {"videoId": "z9y8x7w6v5u", "title": "Voyager", "artists": [{"name": "Daft Punk"}], "length": "3:47"},
        ]
    }

    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        s_resp = client.get("/search", params={"q": "R&B & chill", "limit": 4})
        assert s_resp.status_code == 200
        assert len(s_resp.json()["tracks"]) == 1
        fake_ytm.search.assert_called_once_with("R&B & chill", filter="songs", limit=8)

        r_resp = client.get("/related/a1b2c3d4e5f", params={"limit": 5})
        assert r_resp.status_code == 200
        # Seed track is excluded from related results and `length` parses into duration_seconds
        tracks = r_resp.json()["tracks"]
        assert [t["id"] for t in tracks] == ["z9y8x7w6v5u"]
        assert tracks[0]["duration_seconds"] == 227.0


def test_search_prefers_standard_song_durations_over_hour_long_meditations():
    fake_ytm = MagicMock()
    fake_ytm.search.return_value = [
        {"videoId": "long1234567", "title": "1 Hour 432hz Sleep", "artists": [{"name": "Spa"}], "duration_seconds": 3600},
        {"videoId": "song1234567", "title": "Instant Crush", "artists": [{"name": "Daft Punk"}], "duration_seconds": 338},
    ]
    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        resp = client.get("/search", params={"q": "daft punk", "limit": 2})
        assert resp.status_code == 200
        assert [t["id"] for t in resp.json()["tracks"]] == ["song1234567"]


def test_stream_forwards_range_206_head_and_retries_on_403_expiry():
    audio_bytes = b"0123456789abcdefghijklmnopqrstuvwxyz"
    calls = {"extract": 0, "upstream": 0}

    def fake_extract(video_id: str):
        calls["extract"] += 1
        version = calls["extract"]
        return f"https://cdn.example/audio-{video_id}-v{version}.m4a", {"User-Agent": "MaiTest"}, "audio/mp4"

    def handler(request: httpx.Request) -> httpx.Response:
        calls["upstream"] += 1
        # Simulate first cached URL expiring with 403 on v1, succeeding on v2
        if "v1.m4a" in str(request.url):
            return httpx.Response(403)

        if request.method == "HEAD":
            return httpx.Response(
                200,
                headers={
                    "Content-Length": str(len(audio_bytes)),
                    "Content-Type": "audio/mp4",
                    "Accept-Ranges": "bytes",
                },
            )

        range_hdr = request.headers.get("range")
        if range_hdr == "bytes=0-9":
            return httpx.Response(
                206,
                content=audio_bytes[:10],
                headers={
                    "Content-Type": "audio/mp4",
                    "Content-Length": "10",
                    "Content-Range": f"bytes 0-9/{len(audio_bytes)}",
                },
            )
        return httpx.Response(
            200,
            content=audio_bytes,
            headers={"Content-Type": "audio/mp4", "Content-Length": str(len(audio_bytes))},
        )

    mock_client = httpx.AsyncClient(transport=httpx.MockTransport(handler))

    with (
        patch.object(server, "_extract_stream_sync", side_effect=fake_extract),
        patch.object(server, "_get_http_client", return_value=mock_client),
        TestClient(server.app) as client,
    ):
        resp = client.get("/stream/dQw4w9WgXcQ", headers={"Range": "bytes=0-9"})
        assert resp.status_code == 206
        assert resp.content == b"0123456789"
        assert resp.headers["content-range"] == f"bytes 0-9/{len(audio_bytes)}"
        assert resp.headers["accept-ranges"] == "bytes"
        assert calls["extract"] == 2  # initial v1 + transparent re-resolve v2 after 403

        # Subsequent HEAD uses cached v2 without re-extracting
        head = client.head("/stream/dQw4w9WgXcQ")
        assert head.status_code == 200
        assert head.headers["content-length"] == str(len(audio_bytes))
        assert calls["extract"] == 2

    asyncio.run(mock_client.aclose())


def test_stream_cache_evicts_lru_over_capacity():
    for i in range(server.STREAM_CACHE_MAX_ITEMS + 10):
        server._cache_put(f"vid_{i:07d}", f"https://example/{i}", {}, "audio/mp4")
    assert len(server._stream_cache) == server.STREAM_CACHE_MAX_ITEMS
    assert server._cache_get("vid_0000000") is None
    assert server._cache_get(f"vid_{server.STREAM_CACHE_MAX_ITEMS + 9:07d}") is not None


def test_normalize_track_parses_release_year():
    base = {"videoId": "dQw4w9WgXcQ", "title": "Song", "artists": [{"name": "Artist"}]}

    # Direct year as string, date string, and integer
    assert server._normalize_track({**base, "year": "2024"})["release_year"] == 2024
    assert server._normalize_track({**base, "year": "Released 2023-08-15"})["release_year"] == 2023
    assert server._normalize_track({**base, "year": 2021})["release_year"] == 2021

    # Album dict year fallback when top-level year is absent or non-numeric
    assert (
        server._normalize_track({**base, "album": {"name": "Discovery", "year": "2001"}})["release_year"]
        == 2001
    )
    assert (
        server._normalize_track(
            {**base, "year": "Single", "album": {"name": "Discovery", "year": 2001}}
        )["release_year"]
        == 2001
    )

    # default_year fallback (including when album is a plain string as in ytmusicapi get_album)
    track = server._normalize_track({**base, "album": "Revival"}, default_year=2026)
    assert track["album"] == "Revival"
    assert track["release_year"] == 2026

    # Year range validation (1900..2100)
    assert server._normalize_track({**base, "year": 1900})["release_year"] == 1900
    assert server._normalize_track({**base, "year": 2100})["release_year"] == 2100
    assert server._normalize_track({**base, "year": 1899})["release_year"] is None
    assert server._normalize_track({**base, "year": "2101"})["release_year"] is None
    assert server._normalize_track({**base, "year": "1899"}, default_year=2025)["release_year"] == 2025
    assert server._normalize_track({**base, "year": True})["release_year"] is None
    assert server._normalize_track(base, default_year=1800)["release_year"] is None


def test_explore_new_resolves_albums_inherits_metadata_deduplicates_and_filters_duration():
    current_year = datetime.now().year
    fake_ytm = MagicMock()
    fake_ytm.get_explore.return_value = {
        "new_releases": [
            # 1. Direct playable item with videoId
            {
                "videoId": "direct00001",
                "title": "Direct Single",
                "artists": [{"name": "Solo Artist"}],
                "duration": "3:30",
                "thumbnails": [
                    {"url": "https://lh3.googleusercontent.com/direct=w120-h120-l90-rj", "width": 120}
                ],
            },
            # 2. Album release with browseId (should pick up to 2 unique valid tracks & inherit metadata)
            {
                "title": "Midnight Pulse",
                "browseId": "MPREb_album1",
                "audioPlaylistId": "OLAK_unused1",
                "artists": [{"name": "Synthwave Duo"}],
                "thumbnails": [
                    {"url": "https://lh3.googleusercontent.com/item1=w60-h60-l90-rj", "width": 60}
                ],
            },
            # 3. Album fetch raises -> falls back to audioPlaylistId
            {
                "title": "Fallback EP",
                "browseId": "MPREb_broken",
                "audioPlaylistId": "OLAK_fallback",
                "artists": [{"name": "Fallback Band"}],
                "thumbnails": [
                    {"url": "https://lh3.googleusercontent.com/ep=w120-h120-l90-rj", "width": 120}
                ],
            },
            # 4. Playlist-only release (no browseId)
            {
                "title": "Playlist Drop",
                "audioPlaylistId": "OLAK_only",
                "artists": [{"name": "DJ Nova"}],
            },
        ]
    }

    def fake_get_album(browse_id: str):
        if browse_id == "MPREb_broken":
            raise RuntimeError("album unavailable")
        assert browse_id == "MPREb_album1"
        return {
            "title": "Midnight Pulse",
            "year": "2025",
            "artists": [{"name": "Synthwave Duo"}],
            "thumbnails": [
                {"url": "https://lh3.googleusercontent.com/album1=w120-h120-l90-rj", "width": 120}
            ],
            "tracks": [
                # Invalid track (no videoId) should be skipped
                {"videoId": None, "title": "Unavailable"},
                # Duplicate of direct00001 should be deduplicated
                {"videoId": "direct00001", "title": "Direct Single", "duration": "3:30"},
                # Valid track 1: missing album, thumbnails, artists, year -> inherits all from album
                {"videoId": "alb1track01", "title": "Neon Drive", "duration": "4:05"},
                # Valid track 2: standard song
                {"videoId": "alb1track02", "title": "Nightfall", "artists": [{"name": "Synthwave Duo"}], "duration": "3:42"},
                # Valid track 3: exceeds per-album limit of 2
                {"videoId": "alb1track03", "title": "Third Track", "duration": "3:10"},
            ],
        }

    def fake_get_playlist(playlist_id: str, limit: int = 3):
        if playlist_id == "OLAK_fallback":
            return {
                "title": "Fallback EP",
                "tracks": [
                    {"videoId": "pl1track001", "title": "Rescue Song", "duration": "3:15"},
                    # Hour-long mix should be excluded by standard duration preference (45s..720s)
                    {"videoId": "longmix1234", "title": "1 Hour Mix", "duration_seconds": 3600},
                ],
            }
        assert playlist_id == "OLAK_only"
        return {
            "title": "Playlist Drop",
            "year": "2024",
            "tracks": [
                {
                    "videoId": "pl2track001",
                    "title": "Club Anthem",
                    "artists": [{"name": "DJ Nova"}],
                    "duration": "4:00",
                    "thumbnails": [
                        {"url": "https://lh3.googleusercontent.com/club=w120-h120-l90-rj", "width": 120}
                    ],
                }
            ],
        }

    fake_ytm.get_album.side_effect = fake_get_album
    fake_ytm.get_playlist.side_effect = fake_get_playlist

    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        resp = client.get("/explore/new", params={"limit": 12})
        assert resp.status_code == 200
        tracks = resp.json()["tracks"]

        assert [t["id"] for t in tracks] == [
            "direct00001",
            "alb1track01",
            "alb1track02",
            "pl1track001",
            "pl2track001",
        ]

        # Direct item defaults to current_year
        assert tracks[0]["release_year"] == current_year
        assert tracks[0]["artwork_url"] == "https://lh3.googleusercontent.com/direct=w544-h544-l90-rj"

        # Album track inherited title, upscaled 544x544 thumbnail, artist, and album year
        assert tracks[1]["album"] == "Midnight Pulse"
        assert tracks[1]["artist"] == "Synthwave Duo"
        assert tracks[1]["release_year"] == 2025
        assert tracks[1]["artwork_url"] == "https://lh3.googleusercontent.com/album1=w544-h544-l90-rj"

        # Fallback playlist track inherited item artwork (upscaled) and current_year
        assert tracks[3]["album"] == "Fallback EP"
        assert tracks[3]["release_year"] == current_year
        assert tracks[3]["artwork_url"] == "https://lh3.googleusercontent.com/ep=w544-h544-l90-rj"

        # Playlist-only release parsed playlist year
        assert tracks[4]["release_year"] == 2024

        # OLAK_unused1 was NOT fetched because get_album succeeded
        fake_ytm.get_playlist.assert_any_call("OLAK_fallback", limit=3)
        fake_ytm.get_playlist.assert_any_call("OLAK_only", limit=3)
        assert fake_ytm.get_playlist.call_count == 2

        # Limit slicing reuses cache cleanly
        limited = client.get("/explore/new", params={"limit": 2})
        assert limited.status_code == 200
        assert [t["id"] for t in limited.json()["tracks"]] == ["direct00001", "alb1track01"]
        assert fake_ytm.get_explore.call_count == 1


def test_explore_new_enforces_token_and_caches_for_one_hour(monkeypatch):
    monkeypatch.setattr(server, "BRIDGE_TOKEN", "secret-new-token")
    fake_ytm = MagicMock()
    fake_ytm.get_explore.return_value = {
        "new_releases": [
            {"browseId": "MPREb_cached1", "title": "Cached Album"},
        ]
    }
    fake_ytm.get_album.return_value = {
        "title": "Cached Album",
        "year": "2026",
        "thumbnails": [{"url": "https://lh3.googleusercontent.com/c=w120-h120-l90-rj", "width": 120}],
        "tracks": [
            {"videoId": "cachetrack1", "title": "Track One", "artists": [{"name": "Artist"}], "duration": "3:20"},
            {"videoId": "cachetrack2", "title": "Track Two", "artists": [{"name": "Artist"}], "duration": "3:40"},
        ],
    }

    now = [1000.0]
    monkeypatch.setattr(server.time, "monotonic", lambda: now[0])

    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        # Missing / invalid token rejected
        assert client.get("/explore/new").status_code == 401
        assert client.get("/explore/new", headers={"X-Mai-Token": "bad"}).status_code == 401
        assert fake_ytm.get_explore.call_count == 0

        headers = {"X-Mai-Token": "secret-new-token"}
        r1 = client.get("/explore/new", params={"limit": 1}, headers=headers)
        assert r1.status_code == 200
        assert [t["id"] for t in r1.json()["tracks"]] == ["cachetrack1"]
        assert fake_ytm.get_explore.call_count == 1
        assert fake_ytm.get_album.call_count == 1

        # Within 1-hour TTL: serves from cache without upstream calls, even with higher limit
        now[0] += server.NEW_RELEASES_CACHE_TTL - 10.0
        r2 = client.get("/explore/new", params={"limit": 5}, headers=headers)
        assert r2.status_code == 200
        assert [t["id"] for t in r2.json()["tracks"]] == ["cachetrack1", "cachetrack2"]
        assert fake_ytm.get_explore.call_count == 1
        assert fake_ytm.get_album.call_count == 1

        # Past 1-hour TTL: refreshes from upstream
        now[0] += 20.0
        r3 = client.get("/explore/new", params={"limit": 5}, headers=headers)
        assert r3.status_code == 200
        assert fake_ytm.get_explore.call_count == 2
        assert fake_ytm.get_album.call_count == 2


def test_explore_new_coalesces_concurrent_requests():
    fake_ytm = MagicMock()

    def slow_explore():
        time.sleep(0.05)
        return {
            "new_releases": [
                {
                    "videoId": "concur00001",
                    "title": "Coalesced Track",
                    "artists": [{"name": "Artist"}],
                    "duration": "3:00",
                }
            ]
        }

    fake_ytm.get_explore.side_effect = slow_explore

    async def run_concurrent():
        with patch.object(server, "_get_ytm", return_value=fake_ytm):
            return await asyncio.gather(
                server.explore_new(limit=12),
                server.explore_new(limit=12),
                server.explore_new(limit=12),
            )

    results = asyncio.run(run_concurrent())
    assert len(results) == 3
    for res in results:
        assert [t["id"] for t in res["tracks"]] == ["concur00001"]
    assert fake_ytm.get_explore.call_count == 1


def test_explore_new_handles_upstream_failure_and_missing_ytmusicapi():
    fake_ytm = MagicMock()
    fake_ytm.get_explore.side_effect = RuntimeError("upstream error")

    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        resp = client.get("/explore/new")
        assert resp.status_code == 200
        assert resp.json() == {"tracks": []}
        assert server._new_releases_cache is not None
        assert server._new_releases_cache[1] == []

    # Empty response also returns cleanly and populates negative cache
    server._new_releases_cache = None
    fake_ytm.get_explore.side_effect = None
    fake_ytm.get_explore.return_value = {}
    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        resp = client.get("/explore/new")
        assert resp.status_code == 200
        assert resp.json() == {"tracks": []}
        assert server._new_releases_cache is not None
        assert server._new_releases_cache[1] == []

    # Missing ytmusicapi still returns 500 and is NOT cached as empty
    server._new_releases_cache = None
    with (
        patch.object(
            server,
            "_get_ytm",
            side_effect=HTTPException(status_code=500, detail="ytmusicapi is not installed"),
        ),
        TestClient(server.app) as client,
    ):
        resp = client.get("/explore/new")
        assert resp.status_code == 500
        assert server._new_releases_cache is None


def test_http_client_uses_shared_builder_with_30s_read_timeout():
    expected_timeout = httpx.Timeout(connect=10.0, read=30.0, write=10.0, pool=10.0)

    # Lifespan constructs _http_client via _build_http_client()
    with TestClient(server.app):
        assert server._http_client is not None
        assert server._http_client.timeout == expected_timeout
        assert server._http_client.follow_redirects is True
    assert server._http_client is None

    # Fallback _get_http_client() also constructs via _build_http_client()
    client = server._get_http_client()
    try:
        assert client.timeout == expected_timeout
        assert client.follow_redirects is True
    finally:
        asyncio.run(client.aclose())
        server._http_client = None


def test_lock_for_prunes_only_unlocked_entries_over_256():
    async def run():
        active_1 = server._lock_for("active00001")
        active_2 = server._lock_for("active00002")
        await active_1.acquire()
        await active_2.acquire()
        try:
            for i in range(255):
                server._lock_for(f"idle_{i:06d}")
            assert len(server._resolve_locks) == 257

            # Trigger pruning (> 256 locks): idle entries are dropped, actively held locks stay intact
            new_lock = server._lock_for("trigger0001")
            assert server._lock_for("active00001") is active_1
            assert server._lock_for("active00002") is active_2
            assert server._lock_for("trigger0001") is new_lock
            assert set(server._resolve_locks.keys()) == {"active00001", "active00002", "trigger0001"}
        finally:
            active_1.release()
            active_2.release()

    asyncio.run(run())


def test_is_available_false_tracks_filtered_out():
    base = {
        "videoId": "avail000001",
        "title": "Available Song",
        "artists": [{"name": "Artist"}],
        "duration": "3:15",
    }
    assert server._normalize_track({**base, "isAvailable": False}) is None
    assert server._normalize_track({**base, "isAvailable": True}) is not None
    assert server._normalize_track(base) is not None

    fake_ytm = MagicMock()
    fake_ytm.search.return_value = [
        {"videoId": "unavail0001", "title": "Greyed Out", "artists": [{"name": "A"}], "isAvailable": False},
        {"videoId": "avail000002", "title": "Playable", "artists": [{"name": "B"}], "isAvailable": True, "duration": "3:20"},
    ]
    fake_ytm.get_explore.return_value = {
        "new_releases": [
            {"videoId": "unavail0002", "title": "Direct Unavailable", "isAvailable": False},
            {"browseId": "MPREb_avail", "title": "Mixed Album"},
        ]
    }
    fake_ytm.get_album.return_value = {
        "title": "Mixed Album",
        "year": "2026",
        "tracks": [
            {"videoId": "unavail0003", "title": "Blocked Track", "isAvailable": False, "duration": "3:00"},
            {"videoId": "avail000003", "title": "Playable Album Track", "artists": [{"name": "C"}], "duration": "3:45"},
        ],
    }

    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        s_resp = client.get("/search", params={"q": "test", "limit": 6})
        assert s_resp.status_code == 200
        assert [t["id"] for t in s_resp.json()["tracks"]] == ["avail000002"]

        e_resp = client.get("/explore/new", params={"limit": 12})
        assert e_resp.status_code == 200
        assert [t["id"] for t in e_resp.json()["tracks"]] == ["avail000003"]


def test_malformed_duration_and_items_isolated_in_search_and_explore():
    # Direct unit checks for malformed inputs in _normalize_track
    assert server._normalize_track(None) is None  # type: ignore[arg-type]
    assert server._normalize_track("not-a-dict") is None  # type: ignore[arg-type]

    for bad_dur in ["bad", -10, 0, float("nan"), float("inf"), float("-inf"), {"x": 1}, True]:
        t = server._normalize_track(
            {
                "videoId": "maldur00001",
                "title": "Bad Dur",
                "artists": [{"name": "Artist"}],
                "duration_seconds": bad_dur,
                "thumbnails": [
                    None,
                    {"url": "https://example.com/badw.jpg", "width": "wide"},
                    {"url": "https://example.com/nanw.jpg", "width": float("nan")},
                    {"url": 123, "width": 500},
                ],
            }
        )
        assert t is not None
        assert t["duration_seconds"] is None
        assert t["artwork_url"] in {"https://example.com/badw.jpg", "https://example.com/nanw.jpg"}

    fake_ytm = MagicMock()
    fake_ytm.search.return_value = [
        None,
        "corrupt-entry",
        {
            "videoId": "badsearch01",
            "title": "Malformed Duration & Thumb",
            "artists": [{"name": "Artist 1"}],
            "duration_seconds": "bad",
            "thumbnails": [{"url": "https://example.com/thumb.jpg", "width": "not-an-int"}],
        },
        {
            "videoId": "nansearch01",
            "title": "NaN Duration",
            "artists": "not-a-list",
            "duration_seconds": float("nan"),
            "thumbnails": 12345,
        },
        {
            "videoId": "negsearch01",
            "title": "Negative Duration",
            "artists": [{"name": "Artist 2"}],
            "duration_seconds": -42,
        },
        {
            "videoId": "goodsrch001",
            "title": "Clean Sibling",
            "artists": [{"name": "Good Artist"}],
            "duration_seconds": 215,
        },
    ]
    fake_ytm.get_explore.return_value = {
        "new_releases": [
            "corrupt-release",
            None,
            {
                "videoId": "baddir00001",
                "title": "Malformed Direct",
                "artists": [{"name": "Direct Artist"}],
                "duration_seconds": "bad",
                "thumbnails": [{"url": "https://example.com/d.jpg", "width": "bad"}],
            },
            {"browseId": "MPREb_mixed", "title": "Mixed Quality Album"},
            {"browseId": "MPREb_badtracks", "title": "Corrupt Tracks Field"},
            {"browseId": "MPREb_clean", "title": "Clean Sibling Album"},
        ]
    }

    def fake_get_album(browse_id: str):
        if browse_id == "MPREb_mixed":
            return {
                "title": "Mixed Quality Album",
                "year": "2026",
                "tracks": [
                    None,
                    "bad-track",
                    {"videoId": "unavail0009", "title": "Unavailable", "isAvailable": False},
                    {"videoId": "mixedbad001", "title": "NaN Track", "duration_seconds": float("nan")},
                    {"videoId": "mixedgood01", "title": "Good Track", "artists": [{"name": "Band"}], "duration": "3:30"},
                ],
            }
        if browse_id == "MPREb_badtracks":
            return {"title": "Corrupt Tracks Field", "tracks": 12345}
        assert browse_id == "MPREb_clean"
        return {
            "title": "Clean Sibling Album",
            "year": "2026",
            "tracks": [
                {"videoId": "cleansib001", "title": "Clean Sibling Track", "artists": [{"name": "Clean"}], "duration": "4:00"},
            ],
        }

    fake_ytm.get_album.side_effect = fake_get_album

    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        s_resp = client.get("/search", params={"q": "malformed", "limit": 6})
        assert s_resp.status_code == 200
        s_tracks = s_resp.json()["tracks"]
        assert [t["id"] for t in s_tracks] == ["badsearch01", "nansearch01", "negsearch01", "goodsrch001"]
        assert s_tracks[0]["duration_seconds"] is None
        assert s_tracks[1]["duration_seconds"] is None
        assert s_tracks[1]["artist"] == "Unknown"
        assert s_tracks[2]["duration_seconds"] is None
        assert s_tracks[3]["duration_seconds"] == 215.0

        e_resp = client.get("/explore/new", params={"limit": 12})
        assert e_resp.status_code == 200
        e_tracks = e_resp.json()["tracks"]
        assert [t["id"] for t in e_tracks] == ["baddir00001", "mixedbad001", "mixedgood01", "cleansib001"]
        assert e_tracks[0]["duration_seconds"] is None
        assert e_tracks[1]["duration_seconds"] is None
        assert e_tracks[2]["duration_seconds"] == 210.0
        assert e_tracks[3]["duration_seconds"] == 240.0


def test_explore_new_negative_caches_failed_and_empty_responses(monkeypatch):
    now = [2000.0]
    monkeypatch.setattr(server.time, "monotonic", lambda: now[0])

    # 1. Upstream failure: 3 concurrent calls trigger only 1 upstream attempt and cache for NEW_RELEASES_EMPTY_TTL
    fake_ytm = MagicMock()

    def slow_fail():
        time.sleep(0.05)
        raise RuntimeError("upstream 503")

    fake_ytm.get_explore.side_effect = slow_fail

    async def run_three_concurrent():
        with patch.object(server, "_get_ytm", return_value=fake_ytm):
            return await asyncio.gather(
                server.explore_new(limit=12),
                server.explore_new(limit=12),
                server.explore_new(limit=12),
            )

    results = asyncio.run(run_three_concurrent())
    assert results == [{"tracks": []}, {"tracks": []}, {"tracks": []}]
    assert fake_ytm.get_explore.call_count == 1

    # Repeated call within NEW_RELEASES_EMPTY_TTL hits negative cache without hammering YouTube
    now[0] += server.NEW_RELEASES_EMPTY_TTL - 10.0
    with patch.object(server, "_get_ytm", return_value=fake_ytm):
        cached_empty = asyncio.run(server.explore_new(limit=12))
    assert cached_empty == {"tracks": []}
    assert fake_ytm.get_explore.call_count == 1

    # Past NEW_RELEASES_EMPTY_TTL: retries upstream and caches recovered tracks for NEW_RELEASES_CACHE_TTL
    now[0] += 20.0
    fake_ytm.get_explore.side_effect = None
    fake_ytm.get_explore.return_value = {
        "new_releases": [
            {"videoId": "recov000001", "title": "Recovered", "artists": [{"name": "Artist"}], "duration": "3:10"},
        ]
    }
    with patch.object(server, "_get_ytm", return_value=fake_ytm):
        recovered = asyncio.run(server.explore_new(limit=12))
    assert [t["id"] for t in recovered["tracks"]] == ["recov000001"]
    assert fake_ytm.get_explore.call_count == 2

    # 2. Empty response: 3 concurrent calls also trigger only 1 upstream attempt and respect NEW_RELEASES_EMPTY_TTL
    server._new_releases_cache = None
    server._new_releases_lock = None
    empty_ytm = MagicMock()

    def slow_empty():
        time.sleep(0.05)
        return {"new_releases": []}

    empty_ytm.get_explore.side_effect = slow_empty

    async def run_three_empty():
        with patch.object(server, "_get_ytm", return_value=empty_ytm):
            return await asyncio.gather(
                server.explore_new(limit=12),
                server.explore_new(limit=12),
                server.explore_new(limit=12),
            )

    empty_results = asyncio.run(run_three_empty())
    assert empty_results == [{"tracks": []}, {"tracks": []}, {"tracks": []}]
    assert empty_ytm.get_explore.call_count == 1

    now[0] += server.NEW_RELEASES_EMPTY_TTL - 5.0
    with patch.object(server, "_get_ytm", return_value=empty_ytm):
        still_empty = asyncio.run(server.explore_new(limit=12))
    assert still_empty == {"tracks": []}
    assert empty_ytm.get_explore.call_count == 1


def test_explore_new_parallelizes_albums_and_preserves_order():
    fake_ytm = MagicMock()
    album_ids = [f"MPREb_par{i}" for i in range(6)]
    fake_ytm.get_explore.return_value = {
        "new_releases": [{"browseId": bid, "title": f"Album {i}"} for i, bid in enumerate(album_ids)]
    }

    lock = threading.Lock()
    in_flight = [0]
    max_in_flight = [0]

    def fake_get_album(browse_id: str):
        idx = int(browse_id[-1])
        with lock:
            in_flight[0] += 1
            max_in_flight[0] = max(max_in_flight[0], in_flight[0])
        try:
            # Earlier items sleep longer so out-of-order completion would scramble order if not preserved
            time.sleep(0.06 - idx * 0.008)
            return {
                "title": f"Album {idx}",
                "year": "2026",
                "tracks": [
                    {
                        "videoId": f"partrk0000{idx}",
                        "title": f"Track {idx}",
                        "artists": [{"name": f"Artist {idx}"}],
                        "duration": "3:30",
                    }
                ],
            }
        finally:
            with lock:
                in_flight[0] -= 1

    fake_ytm.get_album.side_effect = fake_get_album

    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        resp = client.get("/explore/new", params={"limit": 12})
        assert resp.status_code == 200
        assert [t["id"] for t in resp.json()["tracks"]] == [f"partrk0000{i}" for i in range(6)]
        assert max_in_flight[0] >= 2


def test_lifespan_warms_new_releases_and_cancels_cleanly_on_shutdown(monkeypatch):
    monkeypatch.delenv("PYTEST_CURRENT_TEST", raising=False)

    # 1. Fast warm-up populates cache on startup before first /explore/new request
    warmed = threading.Event()
    fake_ytm = MagicMock()

    def fast_explore():
        warmed.set()
        return {
            "new_releases": [
                {"videoId": "warmtrk0001", "title": "Prewarmed", "artists": [{"name": "Artist"}], "duration": "3:20"},
            ]
        }

    fake_ytm.get_explore.side_effect = fast_explore

    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        assert warmed.wait(timeout=2.0)
        resp = client.get("/explore/new", params={"limit": 12})
        assert resp.status_code == 200
        assert [t["id"] for t in resp.json()["tracks"]] == ["warmtrk0001"]
        assert fake_ytm.get_explore.call_count == 1

    # 2. Slow warm-up is cancelled cleanly when lifespan shuts down
    server._new_releases_cache = None
    server._new_releases_lock = None
    started = threading.Event()
    cancelled = threading.Event()

    async def blocking_refresh():
        started.set()
        try:
            await asyncio.sleep(10.0)
        except asyncio.CancelledError:
            cancelled.set()
            raise
        return []

    with patch.object(server, "_refresh_new_releases_cache", side_effect=blocking_refresh):
        with TestClient(server.app) as client:
            assert started.wait(timeout=2.0)
            assert client.get("/health").status_code == 200
        assert cancelled.is_set()
