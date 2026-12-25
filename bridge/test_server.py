from __future__ import annotations

import asyncio
import logging
import threading
import time
from contextlib import contextmanager
from datetime import datetime
from unittest.mock import MagicMock, patch

import httpx
import pytest
from fastapi import HTTPException
from fastapi.routing import APIRoute
from fastapi.testclient import TestClient
from starlette.requests import ClientDisconnect

import server


def test_health_says_whether_somebody_is_signed_in(client, account):
    assert client.get("/health").json() == {"status": "ok", "authenticated": True}
    account.unlink()
    assert client.get("/health").json() == {"status": "ok", "authenticated": False}


def test_access_logs_omit_request_text_and_recording_ids(caplog):
    log = logging.getLogger("uvicorn.access")
    previous = log.filters[:]
    with TestClient(server.app), caplog.at_level(logging.INFO, logger=log.name):
        for path in [route.path.replace("{video_id}", "Private1234") for route in server.app.routes] + ["/Private1234"]:
            path += "?q=private-query"
            log.info('%s - "%s %s HTTP/%s" %d', "203.0.113.7:50123", "GET", path, "1.1", 401)
        log.info("Unexpected format: %s", "private-query")
    assert log.filters == previous
    for private in ("private-query", "Private1234", "203.0.113.7"):
        assert private not in caplog.text
    for path in [route.path for route in server.app.routes] + ["/other"]:
        assert f'GET {path} HTTP/1.1" 401' in caplog.text


def _calls():
    """Every request the bridge answers, but /health."""
    return [(method, route.path.replace("{video_id}", "dQw4w9WgXcQ")) for route in server.app.routes
            if isinstance(route, APIRoute) and route.path != "/health" for method in route.methods]


def test_upstream_errors_are_private(client, account, caplog, capsys):
    secret = "private-upstream-credential"
    with patch("ytmusicapi.YTMusic", side_effect=RuntimeError(secret)), patch("yt_dlp.YoutubeDL") as resolver:
        resolver.return_value.__enter__.return_value.extract_info.side_effect = RuntimeError(secret)
        for method, path in _calls():
            response = client.request(method, path, params={"q": "test"})
            assert response.status_code == 502 and secret not in response.text, (method, path)
        resolver.call_args.args[0]["logger"].error(secret)

    server._cache_put("Example1234", ("https://example.invalid/audio", {}, "audio/mp4"))
    with patch.object(server._http_client, "send", side_effect=httpx.ConnectError(secret)):
        response = client.get("/stream/Example1234")
        assert response.status_code == 502 and secret not in response.text
    assert secret not in caplog.text and secret not in capsys.readouterr().err


def test_everything_but_health_needs_the_token(client, monkeypatch):
    monkeypatch.setattr(server, "BRIDGE_TOKEN", "super-secret-mai-token")
    assert client.get("/health").status_code == 200
    for method, path in _calls():
        for headers in ({}, {"X-Mai-Token": "wrong"}):
            assert client.request(method, path, params={"q": "daft punk"}, headers=headers).status_code == 401, (method, path)


def test_every_account_has_a_client_of_its_own(account):
    with patch("ytmusicapi.YTMusic", side_effect=lambda *file: object()) as made:
        first = server._get_ytm()
        assert server._get_ytm() is first
        replacement = account.with_name("next.json")
        replacement.write_text("{}")
        replacement.replace(account)
        assert server._get_ytm() is not first
        account.unlink()
        server._get_ytm()
        assert [call.args for call in made.call_args_list] == [(str(account),), (str(account),), ()]

        # Signed out while the client was being made. Whose is it?
        account.write_text("{}")
        made.side_effect = lambda *file: account.unlink()
        with pytest.raises(HTTPException) as refused:
            server._get_ytm()
        assert refused.value.status_code == 503


def test_video_id_validation_rejects_injection():
    with TestClient(server.app) as client:
        for bad_id in ["short", "too_long_video_id_123", "abc$1234567", "..123456789", "dQw4w9WgXcQ%0A"]:
            assert client.get(f"/related/{bad_id}").status_code == 400
            assert client.get(f"/stream/{bad_id}").status_code == 400
            assert client.post(f"/like/{bad_id}").status_code == 400
            assert client.post(f"/prefetch/{bad_id}").status_code == 400
            assert client.get(f"/about/{bad_id}").status_code == 400


def test_a_song_has_the_biggest_picture_there_is():
    def picture(*urls):
        return server._normalize_track({"videoId": "dQw4w9WgXcQ", "thumbnails": [
            {"url": url, "width": width} for width, url in urls]})["artwork_url"]

    assert picture((120, "https://i.ytimg.com/small.jpg"), (640, "https://i.ytimg.com/big.jpg"), (320, "https://i.ytimg.com/mid.jpg")) == "https://i.ytimg.com/big.jpg"
    # YouTube only lists small covers, and makes them in any size.
    assert picture((120, "https://lh3.googleusercontent.com/abc=w120-h120-l90-rj")) == "https://lh3.googleusercontent.com/abc=w544-h544-l90-rj"


def test_search_asks_for_the_words_as_they_are(client, ytm):
    ytm.search.return_value = [{"videoId": "a1b2c3d4e5f", "title": "Veridis Quo", "artists": [{"name": "Daft Punk"}, {"name": "Somebody"}],
                                "album": {"name": "Discovery"}, "duration": "1:05:44"}]
    assert client.get("/search", params={"q": "R&B & chill", "limit": 4}).json() == {"tracks": [
        {"id": "a1b2c3d4e5f", "title": "Veridis Quo", "artist": "Daft Punk, Somebody", "album": "Discovery",
         "duration_seconds": 3944.0, "artwork_url": None, "release_year": None}]}
    assert ytm.search.call_args.args == ("R&B & chill",)


def test_related_gives_as_many_as_asked_for_without_the_song_itself(client, ytm):
    ytm.get_watch_playlist.side_effect = lambda videoId, limit: {"tracks": [
        {"videoId": videoId, "length": "5:44"}, *({"videoId": f"related{i:04d}", "length": "3:47"} for i in range(20))][:limit]}
    tracks = client.get("/related/a1b2c3d4e5f", params={"limit": 5}).json()["tracks"]
    assert [t["id"] for t in tracks] == [f"related{i:04d}" for i in range(5)]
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
        "MPTCccccccccccc": {"written_by": {"data": ["Dolores O'Riordan"]}},
        "MPTCz9y8x7w6v5u": {"performed_by": {"data": ["Fleetwood Mac"]}, "written_by": {"data": ["Stevie Nicks"]}},
    }
    fake_ytm.get_song_credits.side_effect = lambda i: credits[i]
    songs = [{"videoId": "a1b2c3d4e5f", "title": "Dreams", "artists": [{"name": "Fleetwood Mac"}]},
             {"videoId": "ccccccccccc", "title": "Dreams", "artists": [{"name": "The Cranberries"}]},
             {"videoId": "z9y8x7w6v5u", "title": "DREAMS (Live)", "artists": [{"name": "Fleetwood Mac"}]}]
    fake_ytm.search.side_effect = lambda q, filter, limit: songs if filter == "songs" else [{"artist": "Fleetwood Mac", "browseId": "UC1"}]
    fake_ytm.get_artist.return_value = {"name": "Fleetwood Mac", "description": "Fleetwood Mac were a rock band." + "x" * 900, "songs": {"results": [{"title": "The Chain"}, {"title": None}]}}
    with patch.object(server, "_get_ytm", return_value=fake_ytm), TestClient(server.app) as client:
        # Without a title or an artist there's less to find, and that isn't the answer to the whole question.
        for less in ({}, {"title": "Dreams"}, {"artist": "Fleetwood Mac"}):
            told = client.get("/about/a1b2c3d4e5f", params=less).json()
            assert told["writers"] == [] and bool(told["artist"]) == ("artist" in less)
        fake_ytm.get_artist.reset_mock()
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
        # Whoever asks for an hour of rain gets it.
        fake_ytm.search.return_value = fake_ytm.search.return_value[:1]
        assert [t["id"] for t in client.get("/search", params={"q": "sleep"}).json()["tracks"]] == ["long1234567"]


@contextmanager
def _playing(respond, address=lambda video_id: ("https://cdn.example/a", {}, "audio/mp4")):
    """A bridge that gets its sound from this function instead of the internet."""
    async def answer(transport, request):
        return respond(request)

    with (patch.object(httpx.AsyncHTTPTransport, "handle_async_request", answer),
          patch.object(server, "_extract_stream_sync", side_effect=address),
          TestClient(server.app) as client):
        yield client


def test_stream_forwards_ranges_and_head():
    audio = b"0123456789abcdefghijklmnopqrstuvwxyz"

    def respond(request):
        if request.method == "HEAD":
            return httpx.Response(200, headers={"Content-Length": str(len(audio)), "Content-Type": "audio/mp4"})
        assert request.headers["range"] == "bytes=0-9"
        return httpx.Response(206, content=audio[:10], headers={"Content-Range": f"bytes 0-9/{len(audio)}"})

    with _playing(respond) as client:
        part = client.get("/stream/dQw4w9WgXcQ", headers={"Range": "bytes=0-9"})
        assert part.status_code == 206 and part.content == audio[:10]
        assert part.headers["content-range"] == f"bytes 0-9/{len(audio)}"
        assert part.headers["accept-ranges"] == "bytes" and part.headers["content-type"] == "audio/mp4"
        head = client.head("/stream/dQw4w9WgXcQ")
        assert head.status_code == 200 and head.headers["content-length"] == str(len(audio))
        server._extract_stream_sync.assert_called_once()


def test_the_song_is_fetched_as_youtube_wants_it():
    found = {"url": "https://cdn.example/a", "ext": "webm", "http_headers": {"User-Agent": "What YouTube expects"}}
    resolve = server._extract_stream_sync

    def respond(request):
        assert request.headers["user-agent"] == "What YouTube expects"
        # Without an end, a connection that says nothing would hold the player for ever.
        assert request.extensions["timeout"]["read"]
        if request.url.path == "/a":
            return httpx.Response(302, headers={"Location": "https://other.example/b"})
        return httpx.Response(200, content=b"sound")

    with patch("yt_dlp.YoutubeDL") as resolver, _playing(respond, resolve) as client:
        resolver.return_value.__enter__.return_value.extract_info.side_effect = [found, {}]
        song = client.get("/stream/Example1234")
        assert (song.status_code, song.content, song.headers["content-type"]) == (200, b"sound", "audio/webm")
        assert client.get("/stream/Nothing1234").status_code == 404


def test_a_song_that_breaks_off_is_no_finished_song():
    class BreaksOff(httpx.AsyncByteStream):
        async def __aiter__(self):
            yield b"half"
            raise httpx.ReadError("https://cdn.example/private")

    with _playing(lambda request: httpx.Response(200, stream=BreaksOff())) as client:
        with pytest.raises(IOError, match="Interrupted audio stream"):
            client.get("/stream/Example1234")


def test_an_address_is_used_until_it_runs_out(monkeypatch):
    now = [1000.0]
    monkeypatch.setattr(server.time, "monotonic", lambda: now[0])
    with _playing(lambda request: httpx.Response(200, content=b"sound")) as client:
        for later, found in ((0, 1), (server.STREAM_CACHE_TTL - 1, 1), (2, 2)):
            now[0] += later
            assert client.get("/stream/Example1234").status_code == 200
            assert server._extract_stream_sync.call_count == found


def test_only_so_many_addresses_are_kept(monkeypatch):
    monkeypatch.setattr(server, "STREAM_CACHE_MAX_ITEMS", 2)
    for name in ("first", "second"):
        server._cache_put(name, (name, {}, "audio/mp4"))
    assert server._cache_get("first")
    server._cache_put("third", ("third", {}, "audio/mp4"))
    # The one that wasn't used for longest makes room.
    assert [name for name in ("first", "second", "third") if server._cache_get(name)] == ["first", "third"]


@pytest.mark.parametrize("said, year", [
    ({"year": "2024"}, 2024), ({"year": "Released 2023-08-15"}, 2023), ({"year": 2021}, 2021),
    ({"year": 1900}, 1900), ({"year": 1899}, None), ({"year": 2100}, 2100), ({"year": "2101"}, None), ({"year": True}, None),
    # The song's own year, then its album's, then what the record says.
    ({"year": "Single", "album": {"name": "Discovery", "year": 2001}}, 2001),
    ({"year": "2002", "album": {"name": "Discovery", "year": 2001}}, 2002),
])
def test_release_year(said, year):
    song = {"videoId": "dQw4w9WgXcQ", "title": "Song", **said}
    assert server._normalize_track(song)["release_year"] == year
    assert server._normalize_track(song, {"release_year": 1999})["release_year"] == (year or 1999)


def test_new_releases_come_from_songs_albums_and_playlists(client, ytm):
    def art(name):
        return [{"url": f"https://lh3.googleusercontent.com/{name}=w120-h120-l90-rj", "width": 120}]

    def song(video_id, **extra):
        return {"videoId": video_id, "title": video_id, "duration": "3:30", **extra}

    ytm.get_explore.return_value = {"new_releases": [
        song("direct00001", artists=[{"name": "Solo Artist"}], thumbnails=art("direct")),
        {"title": "Midnight Pulse", "browseId": "album", "audioPlaylistId": "unused", "artists": [{"name": "Synthwave Duo"}], "thumbnails": art("item")},
        {"title": "Fallback EP", "browseId": "broken", "audioPlaylistId": "fallback", "artists": [{"name": "Fallback Band"}], "thumbnails": art("ep")},
        {"title": "Greyed Out", "browseId": "greyed", "audioPlaylistId": "open", "artists": [{"name": "Patient Band"}]},
        {"title": "Playlist Drop", "audioPlaylistId": "only", "artists": [{"name": "DJ Nova"}]},
    ]}
    albums = {"album": {"title": "Midnight Pulse", "year": "2025", "thumbnails": art("album"), "tracks": [
        song(None), song("direct00001"), song("alb1track01"), song("alb1track02"), song("alb1track03")]},
              "greyed": {"title": "Greyed Out", "tracks": [song("greyedout01", isAvailable=False)]}}
    playlists = {
        # What a playlist calls its artists are words from its subtitle.
        "fallback": {"title": "Fallback EP", "artists": [{"name": "12 songs"}], "tracks": [song("pl1track001"), song("longmix1234", duration="1:00:00")]},
        "open": {"title": "Greyed Out", "tracks": [song("pl3track001")]},
        "only": {"title": "Playlist Drop", "year": "2024", "tracks": [song("pl2track001")]},
    }
    ytm.get_album.side_effect = lambda key: albums[key]
    ytm.get_playlist.side_effect = lambda key, limit: playlists[key]

    tracks = client.get("/explore/new").json()["tracks"]
    this_year, sleeve = datetime.now().year, "https://lh3.googleusercontent.com/{}=w544-h544-l90-rj".format
    # No song twice, two of each release, and nothing as long as an hour.
    assert [(t["id"], t["artist"], t["album"], t["release_year"], t["artwork_url"]) for t in tracks] == [
        ("direct00001", "Solo Artist", None, this_year, sleeve("direct")),
        ("alb1track01", "Synthwave Duo", "Midnight Pulse", 2025, sleeve("album")),
        ("alb1track02", "Synthwave Duo", "Midnight Pulse", 2025, sleeve("album")),
        ("pl1track001", "Fallback Band", "Fallback EP", this_year, sleeve("ep")),
        ("pl3track001", "Patient Band", "Greyed Out", this_year, None),
        ("pl2track001", "DJ Nova", "Playlist Drop", 2024, None),
    ]
    assert client.get("/explore/new", params={"limit": 2}).json()["tracks"] == tracks[:2]
    ytm.get_explore.assert_called_once()


@pytest.mark.parametrize("answer, kept", [
    ({"new_releases": [{"videoId": "cachetrack1", "title": "Track One"}]}, server.NEW_RELEASES_CACHE_TTL),
    ({"new_releases": []}, server.NEW_RELEASES_EMPTY_TTL),
    (RuntimeError("busy"), server.NEW_RELEASES_EMPTY_TTL),
])
def test_new_releases_are_kept_and_an_empty_answer_not_as_long(client, ytm, monkeypatch, answer, kept):
    now = [1000.0]
    monkeypatch.setattr(server.time, "monotonic", lambda: now[0])
    ytm.get_explore.side_effect = [answer, answer]
    first = client.get("/explore/new").json()
    assert [t["id"] for t in first["tracks"]] == (["cachetrack1"] if kept == server.NEW_RELEASES_CACHE_TTL else [])
    for later, asked in ((kept - 1, 1), (2, 2)):
        now[0] += later
        assert client.get("/explore/new").json() == first
        assert ytm.get_explore.call_count == asked


def test_malformed_songs_do_not_cost_the_others(client, ytm):
    for bad in ["bad", -10, 0, float("nan"), float("inf"), {"x": 1}, True]:
        track = server._normalize_track({"videoId": "maldur00001", "duration_seconds": bad, "artists": "x", "thumbnails": [
            None, {"url": 123, "width": 500}, {"url": "https://example.com/a.jpg", "width": "wide"}]})
        assert track["duration_seconds"] is None and track["artist"] == "Unknown"
        assert track["artwork_url"] == "https://example.com/a.jpg"

    good = {"videoId": "goodsong001", "title": "Good", "duration": "3:30"}
    ytm.search.return_value = [None, "corrupt", {**good, "thumbnails": 12345}]
    assert [t["duration_seconds"] for t in client.get("/search", params={"q": "x"}).json()["tracks"]] == [210.0]
    ytm.get_explore.return_value = {"new_releases": ["corrupt", None, {"browseId": "bad"}, {"browseId": "mixed"}]}
    ytm.get_album.side_effect = {"bad": {"tracks": 12345}, "mixed": {"tracks": [None, "corrupt", good]}}.get
    assert [t["id"] for t in client.get("/explore/new").json()["tracks"]] == ["goodsong001"]


def test_new_albums_are_read_side_by_side_and_stay_in_order(client, ytm):
    together = threading.Barrier(6)
    ytm.get_explore.return_value = {"new_releases": [{"browseId": str(i)} for i in range(6)]}

    def album(key):
        together.wait(timeout=3)
        time.sleep(0.03 - int(key) * 0.005)
        return {"tracks": [{"videoId": f"partrk0000{key}"}]}

    ytm.get_album.side_effect = album
    assert [t["id"] for t in client.get("/explore/new").json()["tracks"]] == [f"partrk0000{i}" for i in range(6)]


def test_new_releases_are_ready_before_anybody_asks(ytm, monkeypatch):
    monkeypatch.setattr(server, "WARM_NEW_RELEASES_ON_STARTUP", True)
    warmed = threading.Event()
    ytm.get_explore.side_effect = lambda: warmed.set() or {"new_releases": [{"videoId": "warmtrk0001"}]}
    with TestClient(server.app) as client:
        assert warmed.wait(timeout=2)
        assert [t["id"] for t in client.get("/explore/new").json()["tracks"]] == ["warmtrk0001"]
    ytm.get_explore.assert_called_once()

    # Closing doesn't wait for a warm-up that hangs.
    cancelled = threading.Event()

    async def hang():
        try:
            await asyncio.sleep(10)
        except asyncio.CancelledError:
            cancelled.set()
            raise

    monkeypatch.setattr(server, "_new_releases", hang)
    with TestClient(server.app) as client:
        assert client.get("/health").status_code == 200
    assert cancelled.is_set()


def _make_raw_tracks(prefix: str, count: int) -> list[dict]:
    return [{"videoId": f"{prefix:0<7}{i:04d}", "title": f"{prefix} {i}", "duration_seconds": 180} for i in range(count)]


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


def test_catalog_discards_results_if_account_changes_during_lookup(account):
    fake = MagicMock()

    def search(*args, **kwargs):
        account.unlink()
        return _make_raw_tracks("old", 1)

    fake.search.side_effect = search
    with patch.object(server, "_get_ytm", return_value=fake), TestClient(server.app) as client:
        response = client.get("/search?q=test")
        assert response.status_code == 503
        assert "old" not in response.text
        assert not server._search_cache._entries


def test_cached_answers_run_out_and_their_keys_say_nothing(client, ytm, monkeypatch):
    now = [5000.0]
    monkeypatch.setattr(server.time, "monotonic", lambda: now[0])
    ytm.search.side_effect = lambda q, filter, limit: _make_raw_tracks("priv" if "therapy" in q.lower() else "othr", limit)

    def ids(q):
        return [t["id"][:4] for t in client.get("/search", params={"q": q, "limit": 2}).json()["tracks"]]

    assert ids("My Private Therapy Journal") == ["priv", "priv"]
    key, = server._search_cache._entries
    assert len(key) == 64 and set(key) <= set("0123456789abcdef")
    assert ids("  my   private therapy journal ") == ["priv", "priv"]
    assert ytm.search.call_count == 1
    assert ids("something else") == ["othr", "othr"]
    now[0] += server.SEARCH_CACHE_TTL + 1
    assert ids("My Private Therapy Journal") == ["priv", "priv"]
    assert ytm.search.call_count == 3


@pytest.fixture
def search(client, ytm, monkeypatch):
    """Searches at a time the test sets, and checks how often YouTube was asked by then."""
    ytm.search.side_effect = lambda q, filter, limit: _make_raw_tracks(q, limit)
    now = [5000.0]
    monkeypatch.setattr(server.time, "monotonic", lambda: now[0])

    def search(q, limit, asked, after=0.0):
        now[0] += after
        tracks = client.get("/search", params={"q": q, "limit": limit}).json()["tracks"]
        assert [t["title"] for t in tracks] == [f"{q} {i}" for i in range(limit)]
        assert ytm.search.call_count == asked, (q, limit)
    return search


def test_a_longer_list_is_fetched_and_a_shorter_one_is_part_of_it(search):
    search("one", 2, asked=1)
    search("one", 6, asked=2)
    search("one", 3, asked=2)


def test_the_answer_nobody_used_for_longest_makes_room(search, monkeypatch):
    monkeypatch.setattr(server._search_cache, "max_items", 3)
    search("one", 2, asked=1)
    search("two", 2, asked=2)
    search("three", 2, asked=3)
    search("one", 2, asked=3)
    search("four", 2, asked=4)
    assert len(server._search_cache._entries) == 3
    search("one", 2, asked=4)
    search("two", 2, asked=5)


def test_an_expired_answer_makes_room_before_a_good_one(search, monkeypatch):
    monkeypatch.setattr(server._search_cache, "max_items", 2)
    search("old", 2, asked=1)
    search("good", 2, asked=2, after=server.SEARCH_CACHE_TTL - 10)
    # The old one was used last. That doesn't make it last longer.
    search("old", 2, asked=2)
    search("new", 2, asked=3, after=20)
    search("good", 2, asked=3)


def test_an_expired_long_answer_does_not_keep_a_short_one_out(search):
    search("one", 6, asked=1)
    search("one", 2, asked=2, after=server.SEARCH_CACHE_TTL + 1)
    search("one", 2, asked=2)


def test_a_short_answer_that_comes_late_does_not_replace_a_longer_one(ytm):
    entered, release = threading.Event(), threading.Event()

    def answer(q, filter, limit):
        if limit == 4:
            entered.set()
            assert release.wait(timeout=3)
        return _make_raw_tracks(q, limit)

    ytm.search.side_effect = answer

    async def run():
        short = asyncio.create_task(server.search(q="one", limit=2))
        await asyncio.to_thread(entered.wait, 3)
        await server.search(q="one", limit=6)
        release.set()
        await short
        return await server.search(q="one", limit=6)

    assert len(asyncio.run(run())["tracks"]) == 6
    assert ytm.search.call_count == 2


def test_the_same_words_are_another_question_elsewhere(client, ytm):
    ytm.search.side_effect = lambda q, filter, limit: _make_raw_tracks("song", 1) if filter == "songs" else [{"browseId": filter}]
    ytm.get_album.return_value = {"tracks": _make_raw_tracks("album", 1)}
    ytm.get_artist.return_value = {"songs": {"results": _make_raw_tracks("artist", 1)}}
    ytm.get_watch_playlist.return_value = {"tracks": _make_raw_tracks("related", 1)}
    for _ in range(2):
        assert [client.get(path).json()["tracks"][0]["title"] for path in (
            "/search?q=a1b2c3d4e5f", "/album?q=a1b2c3d4e5f", "/artist?q=a1b2c3d4e5f", "/related/a1b2c3d4e5f")] == [
            "song 0", "album 0", "artist 0", "related 0"]
    assert ytm.search.call_count == 3


class _SlowSearch:
    """A search that only answers when the test says so."""

    def __init__(self, ytm):
        self.entered, self.release = threading.Event(), threading.Event()
        self.answer = _make_raw_tracks("slow", 3)
        ytm.search.side_effect = self

    def __call__(self, q, filter, limit):
        self.entered.set()
        assert self.release.wait(timeout=3)
        if isinstance(self.answer, Exception):
            raise self.answer
        return self.answer

    async def asked_by(self, *queries):
        """The questions, once all of them wait for the same search."""
        tasks = [asyncio.create_task(server.search(q=q, limit=3)) for q in queries]
        for _ in range(1000):
            if self.entered.is_set() and [f.waiters for f in server._search_cache._inflight.values()] == [len(queries)]:
                return tasks
            await asyncio.sleep(0.002)
        self.release.set()
        pytest.fail("They don't wait for the same search")


def test_the_same_question_at_the_same_time_is_asked_once(ytm):
    slow = _SlowSearch(ytm)

    async def run():
        tasks = await slow.asked_by("Daft Punk", "daft punk", "  DAFT   PUNK ")
        slow.release.set()
        return await asyncio.gather(*tasks)

    results = asyncio.run(run())
    assert len(results[0]["tracks"]) == 3 and results == [results[0]] * 3
    assert ytm.search.call_count == 1
    assert not server._search_cache._inflight


def test_catalog_failures_and_empty_responses_are_not_cached(ytm):
    slow = _SlowSearch(ytm)
    slow.answer = RuntimeError("upstream 503")

    async def run():
        tasks = await slow.asked_by("flaky", "flaky")
        slow.release.set()
        return await asyncio.gather(*tasks, return_exceptions=True)

    assert [error.status_code for error in asyncio.run(run())] == [502, 502]
    assert ytm.search.call_count == 1
    for answer in ([], _make_raw_tracks("fine", 3)):
        slow.answer = answer
        assert len(asyncio.run(server.search(q="flaky", limit=3))["tracks"]) == len(answer)


def test_whoever_leaves_does_not_take_the_search_from_the_others(ytm):
    slow = _SlowSearch(ytm)

    async def run():
        leaving, staying = await slow.asked_by("partial cancel", "partial cancel")
        leaving.cancel()
        with pytest.raises(asyncio.CancelledError):
            await leaving
        slow.release.set()
        return await staying

    assert len(asyncio.run(run())["tracks"]) == 3
    assert ytm.search.call_count == 1


def test_a_search_nobody_waits_for_leaves_nothing_behind(ytm):
    slow = _SlowSearch(ytm)

    async def run():
        tasks = await slow.asked_by("full cancel", "full cancel")
        for task in tasks:
            task.cancel()
        assert all(isinstance(r, asyncio.CancelledError) for r in await asyncio.gather(*tasks, return_exceptions=True))
        assert not server._search_cache._inflight
        slow.release.set()
        await asyncio.sleep(0.02)
        assert not server._search_cache._entries
        return await server.search(q="full cancel", limit=3)

    assert len(asyncio.run(run())["tracks"]) == 3
    assert ytm.search.call_count == 2


def test_taste_endpoint_is_never_cached(client, ytm, account):
    ytm.get_history.side_effect = [_make_raw_tracks("his1", 1), _make_raw_tracks("his2", 1), RuntimeError("busy")]
    ytm.get_liked_songs.side_effect = lambda limit: {"tracks": _make_raw_tracks("like", 1)}
    # The third time the history can't be read. The liked songs still come.
    for recent in (["his1"], ["his2"], []):
        taste = client.get("/taste").json()
        assert [t["id"][:4] for t in taste["recent"]] == recent
        assert [t["id"][:4] for t in taste["liked"]] == ["like"]
    assert not any(cache._entries for cache in server._catalog_caches)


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

    with _playing(respond) as client:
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


def _box(kind, *content):
    body = b"".join(content)
    return (len(body) + 8).to_bytes(4, "big") + kind + body


def _song(samples_in_header=0, wide=False, fragmented=True, edits=1):
    """The start of a song as YouTube sends it, and the same with no length in its header."""
    def header(length):
        n = lambda *values: b"".join(v.to_bytes(4, "big") for v in values)
        long = length.to_bytes(8 if wide else 4, "big")
        version, dates = (n(1 << 24), b"d" * 16) if wide else (n(0), b"d" * 8)
        movie = _box(b"mvhd", version, dates, n(44100), long, b"m" * 80)
        track = _box(b"trak", _box(b"tkhd", version, dates, n(1, 0), long, b"t" * 60),
                     _box(b"edts", _box(b"elst", version, n(edits), long if edits == 1 else b"e" * len(long), (1600).to_bytes(8 if wide else 4, "big"), n(1 << 16))),
                     _box(b"mdia", _box(b"mdhd", version, dates, n(44100), long, n(0)),
                          _box(b"minf", _box(b"stbl", _box(b"stts", n(0, 0)), _box(b"stsz", n(0, 0, samples_in_header))))))
        fragments = _box(b"mvex", _box(b"trex", bytes(24))) if fragmented else b""
        return _box(b"ftyp", b"dash", bytes(12)) + _box(b"moov", movie, fragments, track)
    rest = _box(b"moof", bytes(1808)) + (200_000).to_bytes(4, "big") + b"mdat" + bytes(range(251)) * 800
    return header(3_891_384) + rest, header(0) + rest


@pytest.mark.parametrize("wide", [False, True])
def test_a_song_in_pieces_claims_its_length_only_once(wide):
    # Several edits are no plain length, so they stay.
    for edits in (1, 2):
        sent, honest = _song(wide=wide, edits=edits)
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
    with _playing(respond) as client:
        for start, end in [(0, 1), (0, len(sent) - 1), (4096, len(sent) - 1), (90_000, 120_000)]:
            response = client.get("/stream/khnokW3Mw24", headers={"Range": f"bytes={start}-{end}"})
            assert response.content == honest[start:end + 1]
            assert response.headers["content-length"] == str(end + 1 - start)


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


def _open_audio_window(body, key=("id", "url"), size=131072):
    upstream = httpx.Response(206, headers={
        "Content-Length": str(size), "Content-Range": f"bytes 0-{size - 1}/{size}"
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


def test_a_range_goes_its_own_way_when_waiting_would_take_longer():
    windows, key = server.stream_window, ("id", "url")

    async def run():
        first = _open_audio_window(_HeldAudio(), size=1 << 20)
        try:
            await anext(first.body_iterator)
            assert windows.join(key, f"bytes={5 * 65536}-")
            assert windows.join(key, f"bytes={5 * 65536 + 1}-") is None
            # A read that has gone on for a while isn't AVPlayer's burst at the start.
            first.window.created -= 5
            assert windows.join(key, "bytes=0-1") is None
        finally:
            await windows.shutdown()

    asyncio.run(run())


def test_a_slow_listener_gets_the_whole_song(monkeypatch):
    monkeypatch.setattr(server.stream_window, "IDLE_SECONDS", 0.02)
    heard = []

    async def run():
        body = _HeldAudio()

        async def send(message):
            heard.append(message.get("body", b""))
            await asyncio.sleep(0.05)
            body.release.set()

        response = _open_audio_window(body)
        await response({"type": "http", "asgi": {"spec_version": "2.4"}}, None, send)
        await asyncio.sleep(0.05)
        assert not server.stream_window._windows

    asyncio.run(run())
    assert b"".join(heard) == b"a" * 65536 + b"b" * 65536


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


@pytest.mark.parametrize("refusals, expected", [(1, 206), (2, 206), (3, 403)])
def test_stream_outlasts_a_brief_refusal_but_not_a_lasting_one(refusals, expected):
    extracted = []

    def extract(video_id):
        extracted.append(video_id)
        return f"https://media.example/{len(extracted)}", {}, "audio/mp4"

    def upstream(request):
        if int(request.url.path.strip("/")) <= refusals:
            return httpx.Response(403)
        return httpx.Response(206, content=b"ab", headers={"Content-Range": "bytes 0-1/2"})

    with _playing(upstream, extract) as client:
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
    assert not server._resolve_locks
