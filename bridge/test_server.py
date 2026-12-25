from __future__ import annotations

import asyncio
import logging
import threading
import time
from datetime import datetime
from unittest.mock import MagicMock, patch

import httpx
import pytest
from fastapi import HTTPException
from fastapi.testclient import TestClient
from starlette.requests import ClientDisconnect

import server


@pytest.fixture(autouse=True)
def reset_bridge_state(monkeypatch, tmp_path):
    server._stream_cache.clear()
    server._resolve_locks.clear()
    server._search_cache.clear()
    server._related_cache.clear()
    server._new_releases_cache = None
    server._new_releases_lock = None
    server._ytm_client = None
    monkeypatch.setattr(server, "BRIDGE_TOKEN", "")
    monkeypatch.setattr(server, "AUTH_FILE", str(tmp_path / "no-auth.json"))
    yield
    server._stream_cache.clear()
    server._resolve_locks.clear()
    server._search_cache.clear()
    server._related_cache.clear()
    server._new_releases_cache = None
    server._new_releases_lock = None


def test_health_endpoint():
    with TestClient(server.app) as client:
        resp = client.get("/health")
        assert resp.status_code == 200
        body = resp.json()
        assert body["status"] == "ok"
        assert body["authenticated"] is False


def test_access_logs_omit_request_text_and_recording_ids(caplog):
    log = logging.getLogger("uvicorn.access")
    previous = log.filters[:]
    with TestClient(server.app), caplog.at_level(logging.INFO, logger=log.name):
        for path in ("/search?q=private-query", "/stream/Private1234", "/related/Private1234",
                     "/like/Private1234", "/prefetch/Private1234", "/Private1234?key=private-query"):
            log.info('%s - "%s %s HTTP/%s" %d', "local", "GET", path, "1.1", 401)
        log.info("Unexpected format: %s", "private-query")
    assert log.filters == previous
    assert "private-query" not in caplog.text and "Private1234" not in caplog.text
    assert 'GET /search HTTP/1.1" 401' in caplog.text
    assert caplog.text.count("/{video_id}") == 4


def test_upstream_errors_are_private(monkeypatch, tmp_path, caplog, capsys):
    auth_file = tmp_path / "fake.json"
    auth_file.write_text("{}")
    monkeypatch.setattr(server, "AUTH_FILE", str(auth_file))
    secret = "private-upstream-credential"
    with TestClient(server.app) as client, patch.object(server, "_get_ytm", side_effect=RuntimeError(secret)):
        for method, path in (("GET", "/search?q=test"), ("GET", "/taste"),
                             ("GET", "/related/Example1234"), ("POST", "/like/Example1234")):
            response = client.request(method, path)
            assert response.status_code == 502 and secret not in response.text

        with patch("yt_dlp.YoutubeDL") as resolver:
            resolver.return_value.__enter__.return_value.extract_info.side_effect = RuntimeError(secret)
            response = client.get("/stream/Example1234")
            assert response.status_code == 502 and secret not in response.text
            resolver.call_args.args[0]["logger"].error(secret)

        server._cache_put("Example1234", "https://example.invalid/audio", {}, "audio/mp4")
        with patch.object(server._get_http_client(), "send", side_effect=httpx.ConnectError(secret)):
            response = client.get("/stream/Example1234")
            assert response.status_code == 502 and secret not in response.text
    assert secret not in caplog.text and secret not in capsys.readouterr().err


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


def test_album_returns_its_songs_in_order_with_shared_details():
    fake_ytm = MagicMock()
    fake_ytm.search.return_value = [{"title": "A playlist"}, {"title": "Rumours", "browseId": "MPREb_1"}]
    fake_ytm.get_album.return_value = {
        "title": "Rumours", "year": "1977", "artists": [{"name": "Fleetwood Mac"}],
        "thumbnails": [{"url": "https://lh3.googleusercontent.com/x=w120-h120-l90-rj", "width": 120}],
        "tracks": [
            {"videoId": "a1b2c3d4e5f", "title": "Second Hand News", "artists": [{"name": "Fleetwood Mac"}], "album": "Rumours", "duration": "2:57"},
            {"videoId": None, "title": "Not available", "isAvailable": False},
            {"videoId": "z9y8x7w6v5u", "title": "Dreams", "artists": None, "duration_seconds": 258},
        ],
    }
    server._album_cache.clear()
    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        for _ in range(2):
            tracks = client.get("/album", params={"q": "Rumours Fleetwood Mac"}).json()["tracks"]
        assert [(t["title"], t["artist"], t["album"], t["release_year"]) for t in tracks] == [
            ("Second Hand News", "Fleetwood Mac", "Rumours", 1977), ("Dreams", "Fleetwood Mac", "Rumours", 1977)]
        assert all(t["artwork_url"] for t in tracks)
        fake_ytm.search.assert_called_once_with("Rumours Fleetwood Mac", filter="albums", limit=5)
        fake_ytm.search.return_value = []
        assert client.get("/album", params={"q": "nothing like it"}).json() == {"tracks": []}


def test_artist_returns_the_best_known_songs():
    def song(video_id, title):
        return {"videoId": video_id, "title": title, "artists": [{"name": "Brødrene Olsen"}], "duration_seconds": 184}

    fake_ytm = MagicMock()
    fake_ytm.search.return_value = [{"artist": "Brødrene Olsen", "browseId": "UC1"}]
    fake_ytm.get_artist.return_value = {"songs": {"browseId": "VLPL1", "results": [song("a1b2c3d4e5f", "One")]}}
    fake_ytm.get_playlist.return_value = {"tracks": [song("a1b2c3d4e5f", "One"), song("z9y8x7w6v5u", "Two"), {"title": "Gone"}]}
    server._artist_cache.clear()
    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        tracks = client.get("/artist", params={"q": "olsen brothers"}).json()["tracks"]
        assert [(t["title"], t["artist"]) for t in tracks] == [("One", "Brødrene Olsen"), ("Two", "Brødrene Olsen")]
        fake_ytm.get_playlist.assert_called_once_with("VLPL1", limit=30)
        fake_ytm.get_artist.return_value = {"songs": {"results": [song("a1b2c3d4e5f", "One")]}}
        assert len(client.get("/artist", params={"q": "someone else"}).json()["tracks"]) == 1
        fake_ytm.search.return_value = []
        assert client.get("/artist", params={"q": "nobody"}).json() == {"tracks": []}


def test_about_names_the_people_behind_a_song():
    fake_ytm = MagicMock()
    credits = {
        "MPTCa1b2c3d4e5f": {"performed_by": {"data": ["Fleetwood Mac"]}, "written_by": None, "produced_by": {"data": ["Ken Caillat"]},
                            "music_metadata_provided_by": {"data": ["Rhino"]}, "other_sections": [{"localized_title": "Drums", "data": ["Mick Fleetwood"]}]},
        "MPTCz9y8x7w6v5u": {"performed_by": {"data": ["Fleetwood Mac"]}, "written_by": {"data": ["Stevie Nicks"]}},
    }
    fake_ytm.get_song_credits.side_effect = lambda i: credits[i]
    songs = [{"videoId": "a1b2c3d4e5f", "title": "Dreams", "artists": [{"name": "Fleetwood Mac"}]},
             {"videoId": "ccccccccccc", "title": "Dreams", "artists": [{"name": "The Cranberries"}]},
             {"videoId": "z9y8x7w6v5u", "title": "DREAMS (Live)", "artists": [{"name": "Fleetwood Mac"}]}]
    fake_ytm.search.side_effect = lambda q, filter, limit: songs if filter == "songs" else [{"artist": "Fleetwood Mac", "browseId": "UC1"}]
    fake_ytm.get_artist.return_value = {"name": "Fleetwood Mac", "description": "Fleetwood Mac were a rock band." + "x" * 900, "songs": {"results": [{"title": "The Chain"}, {"title": None}]}}
    server._about_cache.clear()
    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        for _ in range(2):
            told = client.get("/about/a1b2c3d4e5f", params={"title": "Dreams (2004 Remaster)", "artist": "Fleetwood Mac"}).json()
        assert told["performers"] == ["Fleetwood Mac"] and told["writers"] == ["Stevie Nicks"] and told["producers"] == ["Ken Caillat"]
        assert told["others"] == [{"role": "Drums", "names": ["Mick Fleetwood"]}] and told["label"] == "Rhino"
        assert told["artist"]["songs"] == ["The Chain"] and len(told["artist"]["about"]) == 600
        fake_ytm.get_artist.assert_called_once()
        # A song without credits and an artist without a page still get an answer.
        fake_ytm.get_song_credits.side_effect = RuntimeError("no credits")
        fake_ytm.get_artist.side_effect = RuntimeError("no page")
        told = client.get("/about/z9y8x7w6v5u", params={"artist": "Fleetwood Mac"}).json()
        assert told["writers"] == [] and told["artist"] is None
        assert client.get("/about/not-an-id").status_code == 400


def test_artist_knows_what_is_new():
    fake_ytm = MagicMock()
    fake_ytm.search.return_value = [{"artist": "Taylor Swift", "browseId": "UC1"}]

    def page(single_year, album_year):
        return {"singles": {"results": [{"title": "Patient Zero", "year": single_year, "browseId": "single"}]},
                "albums": {"results": [{"title": "Encore", "year": album_year, "browseId": "album"}, {"title": "Old", "year": "1999", "browseId": "old"}]}}

    def record(browse_id):
        ids = {"single": ["a1b2c3d4e5f"], "album": ["b1b2c3d4e5f", "a1b2c3d4e5f"]}[browse_id]
        return {"title": browse_id, "year": "2026", "artists": [{"name": "Taylor Swift"}], "tracks": [{"videoId": i, "title": i[0]} for i in ids]}

    fake_ytm.get_artist.return_value = page("2026", "2026")
    fake_ytm.get_album.side_effect = record
    server._artist_cache.clear()
    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        def new(kind):
            return [t["title"] for t in client.get("/artist", params={"q": "taylor swift", "new": kind}).json()["tracks"]]

        assert new("any") == ["a", "b"] and new("song") == ["a"] and new("album") == ["b", "a"]
        server._artist_cache.clear()
        fake_ytm.get_artist.return_value = page("2026", "2024")
        assert new("any") == ["a"] and new("album") == ["b", "a"]
        assert client.get("/artist", params={"q": "x", "new": "everything"}).status_code == 422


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


def _make_raw_tracks(prefix: str, count: int) -> list[dict]:
    tracks = []
    for idx in range(count):
        vid = f"{prefix[:7]:0<7}{idx:04d}"[:11]
        tracks.append(
            {
                "videoId": vid,
                "title": f"{prefix} Track {idx}",
                "artists": [{"name": f"{prefix} Artist"}],
                "album": {"name": f"{prefix} Album"},
                "duration_seconds": 180 + idx * 10,
                "thumbnails": [
                    {"url": f"https://lh3.googleusercontent.com/{vid}=w120-h120-l90-rj", "width": 120}
                ],
                "year": "2024",
            }
        )
    return tracks


def test_catalog_cache_preserves_auth_and_does_not_leak_cached_data(monkeypatch):
    monkeypatch.setattr(server, "BRIDGE_TOKEN", "catalog-secret-token")
    fake_ytm = MagicMock()
    fake_ytm.search.return_value = _make_raw_tracks("srch", 3)
    fake_ytm.get_watch_playlist.return_value = {"tracks": _make_raw_tracks("rela", 3)}

    headers = {"X-Mai-Token": "catalog-secret-token"}
    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        # Unauthenticated calls before cache prime fail with 401 and never hit upstream
        assert client.get("/search", params={"q": "daft punk", "limit": 2}).status_code == 401
        assert client.get("/related/dQw4w9WgXcQ", params={"limit": 2}).status_code == 401
        assert fake_ytm.search.call_count == 0
        assert fake_ytm.get_watch_playlist.call_count == 0

        # Authorized calls prime both caches
        assert client.get("/search", params={"q": "daft punk", "limit": 2}, headers=headers).status_code == 200
        assert client.get("/related/dQw4w9WgXcQ", params={"limit": 2}, headers=headers).status_code == 200
        assert fake_ytm.search.call_count == 1
        assert fake_ytm.get_watch_playlist.call_count == 1

        # Unauthenticated / wrong-token calls after cache prime STILL fail with 401
        assert client.get("/search", params={"q": "daft punk", "limit": 2}).status_code == 401
        assert client.get("/search", params={"q": "daft punk", "limit": 2}, headers={"X-Mai-Token": "wrong"}).status_code == 401
        assert client.get("/related/dQw4w9WgXcQ", params={"limit": 2}).status_code == 401
        assert client.get("/related/dQw4w9WgXcQ", params={"limit": 2}, headers={"X-Mai-Token": "wrong"}).status_code == 401

        # Authorized repeat hits cache cleanly
        assert client.get("/search", params={"q": "daft punk", "limit": 2}, headers=headers).status_code == 200
        assert client.get("/related/dQw4w9WgXcQ", params={"limit": 2}, headers=headers).status_code == 200
        assert fake_ytm.search.call_count == 1
        assert fake_ytm.get_watch_playlist.call_count == 1


def test_catalog_cache_follows_auth_replacement_and_removal(tmp_path, monkeypatch):
    auth_file = tmp_path / "browser.json"
    monkeypatch.setattr(server, "AUTH_FILE", str(auth_file))
    fake = MagicMock()
    with patch.object(server, "_get_ytm", return_value=fake), \
            patch.object(server, "_load_new_releases_sync") as releases, TestClient(server.app) as client:
        for label in ("one1", "two2", "free"):
            if label == "free":
                auth_file.unlink()
            else:
                replacement = tmp_path / "next.json"
                replacement.write_text("{}")
                replacement.replace(auth_file)
            fake.search.return_value = _make_raw_tracks(label, 1)
            fake.get_watch_playlist.return_value = {"tracks": _make_raw_tracks(label, 1)}
            releases.return_value = [{"id": label}]
            for path in ("/search?q=test", "/related/Example1234", "/explore/new"):
                assert client.get(path).json()["tracks"][0]["id"].startswith(label)


def test_catalog_discards_results_if_account_changes_during_lookup(tmp_path, monkeypatch):
    auth_file = tmp_path / "browser.json"
    auth_file.write_text("{}")
    monkeypatch.setattr(server, "AUTH_FILE", str(auth_file))
    fake = MagicMock()

    def search(*args, **kwargs):
        auth_file.unlink()
        return _make_raw_tracks("old", 1)

    fake.search.side_effect = search
    with patch.object(server, "_get_ytm", return_value=fake), TestClient(server.app) as client:
        response = client.get("/search?q=test")
        assert response.status_code == 503
        assert "old" not in response.text
        assert server._search_cache.stats()["size"] == 0


def test_catalog_cache_opaque_keys_no_query_leak_and_ttl_expiry(monkeypatch):
    now = [5000.0]
    monkeypatch.setattr(server.time, "monotonic", lambda: now[0])

    fake_ytm = MagicMock()

    def fake_search(q: str, filter: str = "songs", limit: int = 12):
        tag = "priv" if "therapy" in q.lower() else ("vidq" if q == "dQw4w9WgXcQ" else "othr")
        return _make_raw_tracks(tag, limit)

    fake_ytm.search.side_effect = fake_search
    fake_ytm.get_watch_playlist.side_effect = lambda videoId, limit: {
        "tracks": _make_raw_tracks("wrel" if videoId == "dQw4w9WgXcQ" else "orel", limit)
    }

    sensitive_query = "My Private Therapy Journal Playlist"
    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        r1 = client.get("/search", params={"q": sensitive_query, "limit": 3})
        assert r1.status_code == 200
        assert all(t["id"].startswith("priv") for t in r1.json()["tracks"])

        # Keys in cache must be opaque 64-char hex HMAC digests, never raw query strings
        search_keys = list(server._search_cache._entries.keys())
        assert len(search_keys) == 1
        assert len(search_keys[0]) == 64
        assert all(c in "0123456789abcdef" for c in search_keys[0])
        assert "therapy" not in search_keys[0].lower()
        assert "private" not in search_keys[0].lower()

        # Case / whitespace variant hits the same cached entry
        r1_variant = client.get("/search", params={"q": "  my   private therapy journal playlist ", "limit": 3})
        assert r1_variant.status_code == 200
        assert r1_variant.json() == r1.json()
        assert fake_ytm.search.call_count == 1

        # Distinct query never leaks metadata from the first query
        r2 = client.get("/search", params={"q": "completely different artist", "limit": 3})
        assert r2.status_code == 200
        assert all(t["id"].startswith("othr") for t in r2.json()["tracks"])
        assert fake_ytm.search.call_count == 2

        # Search query matching a video ID never collides with /related/{video_id}
        r_vid_search = client.get("/search", params={"q": "dQw4w9WgXcQ", "limit": 3})
        r_vid_related = client.get("/related/dQw4w9WgXcQ", params={"limit": 3})
        assert all(t["id"].startswith("vidq") for t in r_vid_search.json()["tracks"])
        assert all(t["id"].startswith("wrel") for t in r_vid_related.json()["tracks"])

        # Advance time past SEARCH_CACHE_TTL -> search expires & refreshes, related still cached
        now[0] += server.SEARCH_CACHE_TTL + 1.0
        r1_refreshed = client.get("/search", params={"q": sensitive_query, "limit": 3})
        assert r1_refreshed.status_code == 200
        assert fake_ytm.search.call_count == 4

        r_vid_related_hit = client.get("/related/dQw4w9WgXcQ", params={"limit": 3})
        assert r_vid_related_hit.status_code == 200
        assert fake_ytm.get_watch_playlist.call_count == 1

        # Advance past RELATED_CACHE_TTL -> related expires & refreshes
        now[0] += server.RELATED_CACHE_TTL + 1.0
        r_vid_related_refreshed = client.get("/related/dQw4w9WgXcQ", params={"limit": 3})
        assert r_vid_related_refreshed.status_code == 200
        assert fake_ytm.get_watch_playlist.call_count == 2

    stats = server.get_catalog_cache_stats()
    assert stats["search"]["hits"] == 1
    assert stats["search"]["expirations"] >= 1
    assert stats["related"]["hits"] == 1
    assert stats["related"]["expirations"] >= 1


def test_catalog_cache_defensive_copy_prevents_mutation():
    fake_ytm = MagicMock()
    fake_ytm.search.return_value = _make_raw_tracks("muta", 2)

    async def run():
        with patch.object(server, "_get_ytm", return_value=fake_ytm):
            first = await server.search(q="immutable check", limit=2)
            first["tracks"][0]["title"] = "CORRUPTED"
            second = await server.search(q="immutable check", limit=2)
            return second

    second = asyncio.run(run())
    assert second["tracks"][0]["title"] == "muta Track 0"
    assert fake_ytm.search.call_count == 1


def test_catalog_cache_query_limits_and_lru_capacity_bounds(monkeypatch):
    fake_ytm = MagicMock()
    fake_ytm.search.side_effect = lambda q, filter="songs", limit=12: _make_raw_tracks(q[:4], limit)
    fake_ytm.get_watch_playlist.side_effect = lambda videoId, limit: {
        "tracks": _make_raw_tracks(videoId[:4], limit)
    }

    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        # Small limit followed by larger limit MUST miss and refetch so results are never truncated
        s2 = client.get("/search", params={"q": "alph", "limit": 2})
        assert len(s2.json()["tracks"]) == 2
        assert fake_ytm.search.call_count == 1

        s6 = client.get("/search", params={"q": "alph", "limit": 6})
        assert len(s6.json()["tracks"]) == 6
        assert fake_ytm.search.call_count == 2

        # Smaller limit after larger limit hits cache cleanly without hitting upstream
        s3 = client.get("/search", params={"q": "alph", "limit": 3})
        assert len(s3.json()["tracks"]) == 3
        assert [t["id"] for t in s3.json()["tracks"]] == [t["id"] for t in s6.json()["tracks"][:3]]
        assert fake_ytm.search.call_count == 2

        # Same upgrade/downgrade semantics for /related/{video_id}
        r2 = client.get("/related/aaaa0000001", params={"limit": 2})
        assert len(r2.json()["tracks"]) == 2
        assert fake_ytm.get_watch_playlist.call_count == 1

        r7 = client.get("/related/aaaa0000001", params={"limit": 7})
        assert len(r7.json()["tracks"]) == 7
        assert fake_ytm.get_watch_playlist.call_count == 2

        r5 = client.get("/related/aaaa0000001", params={"limit": 5})
        assert len(r5.json()["tracks"]) == 5
        assert [t["id"] for t in r5.json()["tracks"]] == [t["id"] for t in r7.json()["tracks"][:5]]
        assert fake_ytm.get_watch_playlist.call_count == 2

    # LRU capacity bound test with small max_items
    server._search_cache.clear()
    monkeypatch.setattr(server._search_cache, "max_items", 3)
    fake_ytm.search.reset_mock()

    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        assert client.get("/search", params={"q": "q111", "limit": 2}).status_code == 200
        assert client.get("/search", params={"q": "q222", "limit": 2}).status_code == 200
        assert client.get("/search", params={"q": "q333", "limit": 2}).status_code == 200
        # Touch q111 so q222 becomes least-recently-used
        assert client.get("/search", params={"q": "q111", "limit": 2}).status_code == 200
        assert fake_ytm.search.call_count == 3

        # Inserting q444 evicts q222, preserving q111, q333, q444
        assert client.get("/search", params={"q": "q444", "limit": 2}).status_code == 200
        assert len(server._search_cache._entries) == 3
        assert server._search_cache.stats()["evictions"] == 1
        assert fake_ytm.search.call_count == 4

        # q111 still cached (no new upstream call); q222 evicted (triggers new upstream call)
        assert client.get("/search", params={"q": "q111", "limit": 2}).status_code == 200
        assert fake_ytm.search.call_count == 4
        assert client.get("/search", params={"q": "q222", "limit": 2}).status_code == 200
        assert fake_ytm.search.call_count == 5


def test_catalog_coalescing_deterministic_search_and_related():
    search_entered = threading.Event()
    search_release = threading.Event()
    related_entered = threading.Event()
    related_release = threading.Event()

    fake_ytm = MagicMock()

    def gated_search(q: str, filter: str = "songs", limit: int = 12):
        search_entered.set()
        assert search_release.wait(timeout=3.0)
        return _make_raw_tracks("coal", limit)

    def gated_related(videoId: str, limit: int = 8):
        related_entered.set()
        assert related_release.wait(timeout=3.0)
        return {"tracks": _make_raw_tracks("rcoa", limit)}

    fake_ytm.search.side_effect = gated_search
    fake_ytm.get_watch_playlist.side_effect = gated_related

    async def run():
        with patch.object(server, "_get_ytm", return_value=fake_ytm):
            search_tasks = [
                asyncio.create_task(server.search(q="Daft Punk", limit=4)),
                asyncio.create_task(server.search(q="daft punk", limit=4)),
                asyncio.create_task(server.search(q="  DAFT   PUNK ", limit=4)),
                asyncio.create_task(server.search(q="daft punk", limit=4)),
            ]
            while not search_entered.is_set() or server._search_cache.stats()["coalesced"] < 3:
                await asyncio.sleep(0.002)
            assert server._search_cache.stats()["inflight"] == 1
            search_release.set()
            search_results = await asyncio.gather(*search_tasks)

            related_tasks = [
                asyncio.create_task(server.related(video_id="dQw4w9WgXcQ", limit=5)),
                asyncio.create_task(server.related(video_id="dQw4w9WgXcQ", limit=5)),
                asyncio.create_task(server.related(video_id="dQw4w9WgXcQ", limit=5)),
            ]
            while not related_entered.is_set() or server._related_cache.stats()["coalesced"] < 2:
                await asyncio.sleep(0.002)
            assert server._related_cache.stats()["inflight"] == 1
            related_release.set()
            related_results = await asyncio.gather(*related_tasks)
            return search_results, related_results

    search_results, related_results = asyncio.run(run())
    assert fake_ytm.search.call_count == 1
    assert fake_ytm.get_watch_playlist.call_count == 1
    assert len(search_results) == 4
    assert all(res == search_results[0] for res in search_results)
    assert len(related_results) == 3
    assert all(res == related_results[0] for res in related_results)

    s_stats = server._search_cache.stats()
    assert s_stats["upstream_calls"] == 1
    assert s_stats["coalesced"] == 3
    assert s_stats["inflight"] == 0

    r_stats = server._related_cache.stats()
    assert r_stats["upstream_calls"] == 1
    assert r_stats["coalesced"] == 2
    assert r_stats["inflight"] == 0


def test_catalog_failures_and_empty_responses_are_not_cached():
    entered = threading.Event()
    release = threading.Event()
    fail_mode = [True]

    fake_ytm = MagicMock()

    def flaky_search(q: str, filter: str = "songs", limit: int = 12):
        entered.set()
        assert release.wait(timeout=3.0)
        if fail_mode[0]:
            raise RuntimeError("upstream 503")
        return _make_raw_tracks("recov", limit)

    fake_ytm.search.side_effect = flaky_search

    async def run_coalesced_failure():
        with patch.object(server, "_get_ytm", return_value=fake_ytm):
            t1 = asyncio.create_task(server.search(q="flaky query", limit=3))
            t2 = asyncio.create_task(server.search(q="flaky query", limit=3))
            while not entered.is_set() or server._search_cache.stats()["coalesced"] < 1:
                await asyncio.sleep(0.002)
            release.set()
            return await asyncio.gather(t1, t2, return_exceptions=True)

    outcomes = asyncio.run(run_coalesced_failure())
    assert len(outcomes) == 2
    assert all(isinstance(exc, HTTPException) and exc.status_code == 502 for exc in outcomes)
    assert fake_ytm.search.call_count == 1
    assert server._search_cache.stats()["size"] == 0
    assert server._search_cache.stats()["inflight"] == 0
    assert server._search_cache.stats()["upstream_errors"] == 1

    # Next request retries immediately (failure was not cached) and succeeds
    fail_mode[0] = False
    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        ok = client.get("/search", params={"q": "flaky query", "limit": 3})
        assert ok.status_code == 200
        assert len(ok.json()["tracks"]) == 3
        assert fake_ytm.search.call_count == 2

    # Related upstream failure -> 502, not cached, recovers on retry
    fake_ytm.get_watch_playlist.side_effect = [
        RuntimeError("related down"),
        {"tracks": _make_raw_tracks("rrec", 4)},
    ]
    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        assert client.get("/related/dQw4w9WgXcQ", params={"limit": 3}).status_code == 502
        assert server._related_cache.stats()["size"] == 0
        ok_rel = client.get("/related/dQw4w9WgXcQ", params={"limit": 3})
        assert ok_rel.status_code == 200
        assert len(ok_rel.json()["tracks"]) == 3
        assert fake_ytm.get_watch_playlist.call_count == 2

    # Empty upstream response is not persisted in cache (subsequent call retries)
    server._search_cache.clear()
    fake_ytm.search.side_effect = [[], _make_raw_tracks("fill", 2)]
    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        empty = client.get("/search", params={"q": "transient empty", "limit": 2})
        assert empty.status_code == 200
        assert empty.json() == {"tracks": []}
        assert server._search_cache.stats()["size"] == 0
        filled = client.get("/search", params={"q": "transient empty", "limit": 2})
        assert filled.status_code == 200
        assert len(filled.json()["tracks"]) == 2

    # HTTPException (e.g. missing ytmusicapi -> 500) is preserved and not cached
    server._search_cache.clear()
    with (
        patch.object(
            server,
            "_get_ytm",
            side_effect=HTTPException(status_code=500, detail="ytmusicapi is not installed"),
        ),
        TestClient(server.app) as client,
    ):
        err = client.get("/search", params={"q": "missing dep", "limit": 2})
        assert err.status_code == 500
        assert server._search_cache.stats()["size"] == 0


def test_catalog_cache_purges_expired_entries_before_evicting_live(monkeypatch):
    now = [8000.0]
    monkeypatch.setattr(server.time, "monotonic", lambda: now[0])
    monkeypatch.setattr(server._search_cache, "max_items", 2)

    fake_ytm = MagicMock()
    fake_ytm.search.side_effect = lambda q, filter="songs", limit=12: _make_raw_tracks(q[:4], limit)

    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        assert client.get("/search", params={"q": "old1", "limit": 2}).status_code == 200
        now[0] += server.SEARCH_CACHE_TTL - 10.0
        assert client.get("/search", params={"q": "live", "limit": 2}).status_code == 200

        # Advance so old1 expires while live stays valid; inserting new1 purges old1 without LRU eviction
        now[0] += 15.0
        assert client.get("/search", params={"q": "new1", "limit": 2}).status_code == 200
        assert server._search_cache.stats()["size"] == 2
        assert server._search_cache.stats()["expirations"] == 1
        assert server._search_cache.stats()["evictions"] == 0

        # live is still cached (no new upstream call)
        assert client.get("/search", params={"q": "live", "limit": 2}).status_code == 200
        assert fake_ytm.search.call_count == 3


def test_catalog_cancellation_partial_and_full():
    # 1. Partial cancellation: cancelling one waiter does NOT abort sibling waiter
    entered_1 = threading.Event()
    release_1 = threading.Event()
    fake_ytm = MagicMock()

    def gated_search_1(q: str, filter: str = "songs", limit: int = 12):
        entered_1.set()
        assert release_1.wait(timeout=3.0)
        return _make_raw_tracks("part", limit)

    fake_ytm.search.side_effect = gated_search_1

    async def run_partial_cancel():
        with patch.object(server, "_get_ytm", return_value=fake_ytm):
            t1 = asyncio.create_task(server.search(q="partial cancel", limit=3))
            t2 = asyncio.create_task(server.search(q="partial cancel", limit=3))
            while not entered_1.is_set() or server._search_cache.stats()["coalesced"] < 1:
                await asyncio.sleep(0.002)

            t1.cancel()
            with pytest.raises(asyncio.CancelledError):
                await t1

            # In-flight task must remain active for sibling waiter t2
            assert server._search_cache.stats()["inflight"] == 1
            release_1.set()
            return await t2

    res_t2 = asyncio.run(run_partial_cancel())
    assert len(res_t2["tracks"]) == 3
    assert fake_ytm.search.call_count == 1
    assert server._search_cache.stats()["size"] == 1
    assert server._search_cache.stats()["inflight"] == 0
    assert server._search_cache.stats()["cancellations"] == 1

    # 2. Full cancellation: cancelling all waiters cancels in-flight task, clears table, skips caching
    server._search_cache.clear()
    entered_2 = threading.Event()
    release_2 = threading.Event()
    calls_2 = [0]

    def gated_search_2(q: str, filter: str = "songs", limit: int = 12):
        calls_2[0] += 1
        if calls_2[0] == 1:
            entered_2.set()
            assert release_2.wait(timeout=3.0)
            return _make_raw_tracks("aban", limit)
        return _make_raw_tracks("frsh", limit)

    fake_ytm.search.side_effect = gated_search_2

    async def run_full_cancel():
        with patch.object(server, "_get_ytm", return_value=fake_ytm):
            t1 = asyncio.create_task(server.search(q="full cancel", limit=2))
            t2 = asyncio.create_task(server.search(q="full cancel", limit=2))
            while not entered_2.is_set() or server._search_cache.stats()["coalesced"] < 1:
                await asyncio.sleep(0.002)

            t1.cancel()
            t2.cancel()
            res = await asyncio.gather(t1, t2, return_exceptions=True)
            assert all(isinstance(r, asyncio.CancelledError) for r in res)

            # In-flight table cleared immediately on full cancellation
            assert server._search_cache.stats()["inflight"] == 0

            # Even after the orphaned thread unblocks, abandoned flight must NOT populate cache
            release_2.set()
            await asyncio.sleep(0.02)
            assert server._search_cache.stats()["size"] == 0

            # Subsequent caller starts a fresh upstream call and succeeds
            return await server.search(q="full cancel", limit=2)

    fresh = asyncio.run(run_full_cancel())
    assert all(t["id"].startswith("frsh") for t in fresh["tracks"])
    assert calls_2[0] == 2
    assert server._search_cache.stats()["size"] == 1
    assert server._search_cache.stats()["cancellations"] == 2


def test_catalog_max_inflight_bound_caps_tracking_and_still_serves(monkeypatch):
    monkeypatch.setattr(server._search_cache, "max_inflight", 2)
    entered = [threading.Event(), threading.Event(), threading.Event()]
    release = threading.Event()
    peak_inflight_map = [0]

    fake_ytm = MagicMock()

    def gated_search(q: str, filter: str = "songs", limit: int = 12):
        idx = int(q[-1])
        entered[idx].set()
        peak_inflight_map[0] = max(peak_inflight_map[0], len(server._search_cache._inflight))
        assert release.wait(timeout=3.0)
        return _make_raw_tracks(f"inf{idx}", limit)

    fake_ytm.search.side_effect = gated_search

    async def run():
        with patch.object(server, "_get_ytm", return_value=fake_ytm):
            t0 = asyncio.create_task(server.search(q="query0", limit=2))
            t1 = asyncio.create_task(server.search(q="query1", limit=2))
            while not (entered[0].is_set() and entered[1].is_set()):
                await asyncio.sleep(0.002)
            t2 = asyncio.create_task(server.search(q="query2", limit=2))
            while not entered[2].is_set():
                await asyncio.sleep(0.002)
            assert len(server._search_cache._inflight) <= 2
            release.set()
            return await asyncio.gather(t0, t1, t2)

    results = asyncio.run(run())
    assert [r["tracks"][0]["id"][:4] for r in results] == ["inf0", "inf1", "inf2"]
    assert peak_inflight_map[0] <= 2
    assert server._search_cache.stats()["inflight_bypasses"] == 1
    assert server._search_cache.stats()["inflight"] == 0
    assert server._search_cache.stats()["size"] == 3


def test_taste_endpoint_is_never_cached(tmp_path, monkeypatch):
    auth_file = tmp_path / "browser.json"
    auth_file.write_text("{}")
    monkeypatch.setattr(server, "AUTH_FILE", str(auth_file))

    fake_ytm = MagicMock()
    fake_ytm.get_history.side_effect = [
        _make_raw_tracks("his1", 1),
        _make_raw_tracks("his2", 1),
    ]
    fake_ytm.get_liked_songs.side_effect = [
        {"tracks": _make_raw_tracks("lik1", 1)},
        {"tracks": _make_raw_tracks("lik2", 1)},
    ]

    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        r1 = client.get("/taste")
        r2 = client.get("/taste")
        assert r1.status_code == 200
        assert r2.status_code == 200
        assert r1.json()["recent"][0]["id"] != r2.json()["recent"][0]["id"]
        assert r1.json()["liked"][0]["id"] != r2.json()["liked"][0]["id"]
        assert fake_ytm.get_history.call_count == 2
        assert fake_ytm.get_liked_songs.call_count == 2
        assert server._search_cache.stats()["size"] == 0
        assert server._related_cache.stats()["size"] == 0


def test_avplayer_ranges_share_one_read_and_keep_exact_offsets():
    # AVPlayer first probes 0-1, opens the file, jumps ahead through MP4
    # fragments and then fills gaps. Every slice must be byte-exact.
    content = bytes(range(251)) * 2200
    requests = []

    def respond(request):
        requests.append(request.headers["range"])
        start, end = request.headers["range"].removeprefix("bytes=").split("-")
        a, b = int(start), int(end or len(content) - 1)
        return httpx.Response(206, content=content[a:b + 1], headers={
            "Content-Type": "audio/mp4", "ETag": '"track-one"',
            "Content-Range": f"bytes {a}-{b}/{len(content)}",
        })

    upstream = httpx.AsyncClient(transport=httpx.MockTransport(respond))
    with (patch.object(server, "_get_http_client", return_value=upstream),
          patch.object(server, "_extract_stream_sync", return_value=("https://cdn.example/a", {}, "audio/mp4")),
          TestClient(server.app) as client):
        for start, end in [(0, 1), (0, len(content)-1), (147456, None), (65328, 147455), (311296, 475135)]:
            last = len(content) - 1 if end is None else end
            response = client.get("/stream/khnokW3Mw24", headers={"Range": f"bytes={start}-{end or ''}"})
            assert response.status_code == 206
            assert response.content == content[start:last + 1]
            assert response.headers["etag"] == '"track-one"'
            assert response.headers["content-length"] == str(last - start + 1)
            assert response.headers["content-range"] == f"bytes {start}-{last}/{len(content)}"
        assert requests == ["bytes=0-1", f"bytes=0-{len(content)-1}"]
        client.get("/stream/khnokW3Mw24", headers={"Range": "bytes=0-16", "If-Range": '"different"'})
        assert requests[-1] == "bytes=0-16"
    assert not server.stream_window._windows
    asyncio.run(upstream.aclose())


def _box(kind, *content):
    body = b"".join(content)
    return (len(body) + 8).to_bytes(4, "big") + kind + body


def _song(samples_in_header=0, wide=False, fragmented=True):
    """The start of a song as YouTube sends it, and the same with no length in its header."""
    def header(length):
        n = lambda *values: b"".join(v.to_bytes(4, "big") for v in values)
        long = length.to_bytes(8 if wide else 4, "big")
        version, dates = (n(1 << 24), bytes(16)) if wide else (n(0), bytes(8))
        movie = _box(b"mvhd", version, dates, n(44100), long, bytes(80))
        track = _box(b"trak", _box(b"tkhd", version, dates, n(1, 0), long, bytes(60)),
                     _box(b"edts", _box(b"elst", version, n(1), long, (1600).to_bytes(8 if wide else 4, "big"), n(1 << 16))),
                     _box(b"mdia", _box(b"mdhd", version, dates, n(44100), long, n(0)),
                          _box(b"minf", _box(b"stbl", _box(b"stts", n(0, 0)), _box(b"stsz", n(0, 0, samples_in_header))))))
        fragments = _box(b"mvex", _box(b"trex", bytes(24))) if fragmented else b""
        return _box(b"ftyp", b"dash", bytes(12)) + _box(b"moov", movie, fragments, track)
    rest = _box(b"moof", bytes(1808)) + (200_000).to_bytes(4, "big") + b"mdat" + bytes(range(251)) * 800
    return header(3_891_384) + rest, header(0) + rest


@pytest.mark.parametrize("wide", [False, True])
def test_a_song_in_pieces_no_longer_claims_its_length_twice(wide):
    sent, honest = _song(wide=wide)
    assert len(sent) == len(honest) and sent != honest
    assert server.mp4_header.honest_length(sent) == honest
    # A cut-off header, an ordinary file and anything else pass through untouched.
    assert server.mp4_header.honest_length(sent[:200]) == sent[:200]
    for other in (_song(samples_in_header=9)[0], _song(fragmented=False)[0], b"", b"ab", bytes(range(251)) * 9):
        assert server.mp4_header.honest_length(other) == other


@pytest.mark.parametrize("shared", [True, False])
def test_player_gets_the_honest_length_and_exact_bytes_everywhere_else(monkeypatch, shared):
    sent, honest = _song()

    def respond(request):
        start, end = request.headers["range"].removeprefix("bytes=").split("-")
        a, b = int(start), int(end or len(sent) - 1)
        return httpx.Response(206, content=sent[a:b + 1], headers={
            "Content-Type": "audio/mp4", "Content-Range": f"bytes {a}-{b}/{len(sent)}"})

    if not shared:
        monkeypatch.setattr(server.stream_window, "MAX_WINDOWS", 0)
    upstream = httpx.AsyncClient(transport=httpx.MockTransport(respond))
    with (patch.object(server, "_get_http_client", return_value=upstream),
          patch.object(server, "_extract_stream_sync", return_value=("https://cdn.example/a", {}, "audio/mp4")),
          TestClient(server.app) as client):
        for start, end in [(0, 1), (0, len(sent) - 1), (4096, len(sent) - 1), (90_000, 120_000)]:
            response = client.get("/stream/khnokW3Mw24", headers={"Range": f"bytes={start}-{end}"})
            assert response.content == honest[start:end + 1]
            assert response.headers["content-length"] == str(end + 1 - start)
    asyncio.run(upstream.aclose())


class _HeldAudio(httpx.AsyncByteStream):
    def __init__(self):
        self.release = asyncio.Event()
        self.closed = asyncio.Event()

    async def __aiter__(self):
        yield b"a" * 65536
        await self.release.wait()
        yield b"b" * 65536

    async def aclose(self):
        self.closed.set()


def _open_audio_window(body, key=("id", "url")):
    upstream = httpx.Response(206, headers={
        "Content-Length": "131072", "Content-Range": "bytes 0-131071/131072"
    }, stream=body)
    return server.stream_window.begin(key, "bytes=0-", upstream, "audio/mp4")


def test_range_join_while_streaming_disconnect_and_clock_expiry():
    windows = server.stream_window

    async def run():
        body = _HeldAudio()
        first = _open_audio_window(body)
        try:
            assert await asyncio.wait_for(anext(first.body_iterator), 1) == b"a" * 65536
            key = ("id", "url")
            assert windows.join(("id", "refreshed"), "bytes=0-1") is None
            for invalid in ("bytes=-10", "bytes=0-3,7-9", "bytes=8-1", "bytes=131072-"):
                assert windows.join(key, invalid) is None
            overlapping = windows.join(key, "bytes=65534-65537")
            first.window.last_progress -= 5
            assert windows.join(key, "bytes=65536-") is None
            await first.body_iterator.aclose()
            body.release.set()
            result = b"".join([part async for part in overlapping.body_iterator])
            assert result == b"aabb"
            await asyncio.wait_for(body.closed.wait(), 1)
            # Exercise the actual response lifetime on a disconnect between yields.
            async def disconnect(message):
                if message["type"] == "http.response.body":
                    raise asyncio.CancelledError
            response = windows.join(key, "bytes=0-15")
            with pytest.raises(asyncio.CancelledError):
                await response({"type": "http", "asgi": {"spec_version": "2.4"}}, None, disconnect)
            assert first.window.readers == 0
            assert not first.window.expiry.cancelled()
            first.window.close()
            assert windows.join(key, "bytes=0-1") is None
        finally:
            await windows.shutdown()

    asyncio.run(run())


def test_range_windows_bound_memory_and_release_unstarted_reads(monkeypatch):
    windows = server.stream_window
    monkeypatch.setattr(windows, "MAX_WINDOWS", 1)

    async def run():
        first = _HeldAudio()
        assert _open_audio_window(first)
        assert _open_audio_window(_HeldAudio(), ("other", "url")) is None
        await windows.shutdown()
        assert first.closed.is_set()
        assert not windows._windows
        monkeypatch.setattr(windows, "MAX_BYTES", 100000)
        assert _open_audio_window(_HeldAudio()) is None

    asyncio.run(run())


def test_truncated_or_stalled_stream_allows_retry(monkeypatch):
    windows = server.stream_window
    monkeypatch.setattr(windows, "PROGRESS_TIMEOUT", 0.1)

    async def run():
        body = _HeldAudio()
        response = _open_audio_window(body)
        try:
            assert len(await anext(response.body_iterator)) == 65536
            with pytest.raises(IOError, match="Interrupted"):
                await asyncio.wait_for(anext(response.body_iterator), 1)
            assert body.closed.is_set()
            assert windows.join(("id", "url"), "bytes=65536-") is None
            assert _open_audio_window(_HeldAudio())
        finally:
            await windows.shutdown()

    asyncio.run(run())


def test_short_read_keeps_memory_slot_until_the_last_slow_response_exits(monkeypatch):
    windows = server.stream_window
    monkeypatch.setattr(windows, "MAX_WINDOWS", 1)

    async def run():
        sending = asyncio.Event()
        resume = asyncio.Event()

        class Interrupted(_HeldAudio):
            async def __aiter__(self):
                yield b"a" * 65536
                await sending.wait()
                raise httpx.ReadError("interrupted")

        async def send(message):
            if message["type"] == "http.response.body":
                sending.set()
                await resume.wait()

        body = Interrupted()
        response = _open_audio_window(body)
        reader = asyncio.create_task(response({"type": "http", "asgi": {"spec_version": "2.4"}}, None, send))
        try:
            await asyncio.wait_for(body.closed.wait(), 1)
            assert windows.join(("id", "url"), "bytes=0-15") is None
            assert _open_audio_window(_HeldAudio(), ("other", "url")) is None
            resume.set()
            with pytest.raises(ClientDisconnect):
                await asyncio.wait_for(reader, 1)
            assert not windows._windows
        finally:
            reader.cancel()
            await asyncio.gather(reader, return_exceptions=True)
            await windows.shutdown()

    asyncio.run(run())


def test_hearts_can_be_added_and_removed_and_guest_mode_says_so(monkeypatch, tmp_path):
    song = "Example1234"
    with TestClient(server.app) as client:
        assert client.post(f"/like/{song}").json() == {"liked": False, "saved": False}
        assert client.delete(f"/like/{song}").json() == {"liked": False, "saved": False}

        account = tmp_path / "browser.json"
        account.write_text("{}")
        monkeypatch.setattr(server, "AUTH_FILE", str(account))
        ytm = MagicMock()
        monkeypatch.setattr(server, "_get_ytm", lambda: ytm)
        assert client.post(f"/like/{song}").json() == {"liked": True, "saved": True}
        assert client.delete(f"/like/{song}").json() == {"liked": False, "saved": True}
        assert [call.args for call in ytm.rate_song.call_args_list] == [(song, "LIKE"), (song, "INDIFFERENT")]

        # A failure must reach the app, which keeps the heart and tries again.
        ytm.rate_song.side_effect = RuntimeError("private account detail")
        failed = client.delete(f"/like/{song}")
        assert failed.status_code == 502
        assert "private" not in failed.text
        monkeypatch.setattr(server, "BRIDGE_TOKEN", "secret")
        assert client.delete(f"/like/{song}").status_code == 401


@pytest.mark.parametrize("refusals, expected", [(1, 206), (2, 206), (3, 403)])
def test_stream_outlasts_a_brief_refusal_but_not_a_lasting_one(monkeypatch, refusals, expected):
    monkeypatch.setattr(server, "STREAM_RETRY_PAUSES", (0.0, 0.0))
    extracted = []

    def extract(video_id):
        extracted.append(video_id)
        return f"https://media.example/{len(extracted)}", {}, "audio/mp4"

    def upstream(request):
        if int(request.url.path.strip("/")) <= refusals:
            return httpx.Response(403)
        return httpx.Response(206, content=b"ab", headers={"Content-Range": "bytes 0-1/2"})

    monkeypatch.setattr(server, "_extract_stream_sync", extract)
    with TestClient(server.app) as client:
        server._http_client = httpx.AsyncClient(transport=httpx.MockTransport(upstream))
        assert client.get("/stream/Example1234", headers={"Range": "bytes=0-1"}).status_code == expected
    assert len(extracted) == min(refusals, 2) + 1


def test_overlapping_refused_reads_share_one_new_url(monkeypatch):
    extracted = []

    def extract(video_id):
        extracted.append(video_id)
        time.sleep(0.02)
        return f"https://media.example/{len(extracted)}", {}, "audio/mp4"

    monkeypatch.setattr(server, "_extract_stream_sync", extract)

    async def scenario():
        first = await server._resolve_stream("Example1234")
        return first, await asyncio.gather(*(server._resolve_stream("Example1234", refused=first[0]) for _ in range(6)))

    first, retried = asyncio.run(scenario())
    assert len(extracted) == 2
    assert {url for url, _, _ in retried} == {"https://media.example/2"}
    assert first[0] == "https://media.example/1"
