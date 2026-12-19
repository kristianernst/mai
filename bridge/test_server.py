from __future__ import annotations

import asyncio
from unittest.mock import MagicMock, patch

import httpx
import pytest
from fastapi.testclient import TestClient

import server


@pytest.fixture(autouse=True)
def reset_bridge_state(monkeypatch):
    server._stream_cache.clear()
    server._resolve_locks.clear()
    server._ytm_client = None
    server._ytm_mtime = None
    monkeypatch.setattr(server, "BRIDGE_TOKEN", "")
    yield
    server._stream_cache.clear()
    server._resolve_locks.clear()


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
