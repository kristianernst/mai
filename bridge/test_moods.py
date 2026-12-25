import time
from unittest.mock import patch, MagicMock

import pytest
import server
from fastapi.testclient import TestClient


def song(name, id="0123456789A", **extra):
    return {"videoId": id, "title": name, "artists": [{"name": "Artist"}],
            "duration_seconds": 200, **extra}


@pytest.fixture
def catalog(monkeypatch, tmp_path):
    server._search_cache.clear()
    monkeypatch.setattr(server, "BRIDGE_TOKEN", "test")
    monkeypatch.setattr(server, "AUTH_FILE", str(tmp_path / "nothing"))
    with patch("ytmusicapi.YTMusic") as guest:
        with TestClient(server.app) as client:
            yield client, guest.return_value
    server._search_cache.clear()


def test_votes_and_filters(catalog):
    client, guest = catalog
    guest.search.return_value = [
        {"title": "Jazz for cooking", "browseId": "VL12345678"},
        {"title": "Jazz for cooking", "playlistId": "12345678"},
        {"title": "Terrible covers cooking jazz", "playlistId": "skipthis"},
        {"title": "Hip hop", "playlistId": "unrelated"},
        {"title": "Cooking with jazz", "playlistId": "87654321"}]
    lists = {"12345678": [song("First"), song("Together", "BBBBBBBBBBB"), song("First"),
                          song("Fake Cover"), song("Big", duration_seconds=5000), song("Gone", isAvailable=False)],
             "87654321": [song("Other", "CCCCCCCCCCC"), song("Together", "DDDDDDDDDDD"), song("Small", duration_seconds=3)]}
    guest.get_playlist.side_effect = lambda key, limit: {"tracks": lists[key]}
    path = "/search?q=mai:playlist:cooking+jazz"
    assert client.get(path).status_code == 401
    headers = {"X-Mai-Token": "test"}
    result = client.get(path, headers=headers).json()["tracks"]
    assert [t["title"] for t in result] == ["Together", "First", "Other"]
    assert client.get(path, headers=headers).json()["tracks"] == result
    assert guest.search.call_count == 1
    assert guest.get_playlist.call_count == 2


def test_bad_lists_and_no_hits(catalog):
    client, guest = catalog
    guest.search.return_value = [{"title": "dance", "playlistId": "12345678"},
                                 {"title": "dance", "playlistId": "abcdefgh"}]
    def playlists(key, limit):
        if key == "12345678":
            raise ValueError("private")
        return {"tracks": [song("Beat")]}
    guest.get_playlist.side_effect = playlists
    def tracks(query):
        return client.get("/search?q=mai:playlist:"+query, headers={"X-Mai-Token":"test"}).json()["tracks"]
    assert tracks("dance")[0]["title"] == "Beat"
    assert not tracks("indie")
    guest.search.return_value = [{}, None, {"title": "pop", "playlistId": "../bad/key"}]
    assert not tracks("pop")


def test_a_topic_only_takes_lists_named_after_it(catalog):
    client, guest = catalog
    server._topic_cache.clear()
    guest.search.return_value = [
        {"title": "James Bond Themes", "playlistId": "bondbond1"},
        {"title": "Bond and friends", "playlistId": "otherlist"}]
    lists = {"bondbond1": [song("Goldfinger"), song("Skyfall", "BBBBBBBBBBB")], "otherlist": [song("Something Else", "CCCCCCCCCCC")]}
    guest.get_playlist.side_effect = lambda key, limit: {"tracks": lists[key]}
    headers = {"X-Mai-Token": "test"}
    assert client.get("/topic?q=james+bond+themes").status_code == 401
    for _ in range(2):
        found = client.get("/topic?q=james+bond+themes", headers=headers).json()["tracks"]
        assert [t["title"] for t in found] == ["Goldfinger", "Skyfall"]
    guest.get_playlist.assert_called_once()
    assert client.get("/topic?q=x", headers=headers).status_code == 422
    server._topic_cache.clear()


def test_covers_are_welcome_when_someone_asks_for_covers(catalog):
    client, guest = catalog
    server._topic_cache.clear()
    guest.search.return_value = [{"title": "Reggae covers of pop songs", "playlistId": "reggaereggae"}]
    guest.get_playlist.side_effect = lambda key, limit: {"tracks": [song("Hello (Reggae Cover)")]}
    headers = {"X-Mai-Token": "test"}
    assert len(client.get("/topic?q=reggae+covers+of+pop+songs", headers=headers).json()["tracks"]) == 1
    server._topic_cache.clear()
    guest.search.return_value = [{"title": "Reggae pop covers", "playlistId": "reggaereggae"}]
    assert client.get("/topic?q=reggae+pop", headers=headers).json()["tracks"] == []
    server._topic_cache.clear()


def test_a_slow_list_is_not_an_empty_one(catalog, monkeypatch):
    client, guest = catalog
    server._topic_cache.clear()
    guest.search.return_value = [{"title": "rainy day", "playlistId": "12345678"}]
    asked = []

    def slowly(key, limit):
        asked.append(key)
        time.sleep(1.5)
        return {"tracks": [song("Drizzle")]}

    guest.get_playlist.side_effect = slowly
    headers = {"X-Mai-Token": "test"}
    assert [t["title"] for t in client.get("/topic?q=rainy+day", headers=headers).json()["tracks"]] == ["Drizzle"]
    # Nobody could read it. That's no reason to say that it doesn't exist.
    server._topic_cache.clear()
    guest.get_playlist.side_effect = ValueError("busy")
    assert client.get("/topic?q=rainy+day", headers=headers).status_code == 502
    guest.get_playlist.side_effect = lambda key, limit: {"tracks": [song("Drizzle")]}
    assert client.get("/topic?q=rainy+day", headers=headers).json()["tracks"]
    assert len(asked) == 1
    server._topic_cache.clear()
    guest.search.return_value = []
    assert client.get("/topic?q=rainy+day", headers=headers).status_code == 502


def test_the_right_list_is_worth_waiting_for(catalog):
    client, guest = catalog
    server._topic_cache.clear()
    guest.search.return_value = [{"title": "Walk Out Songs", "playlistId": "12345678"},
                                 {"title": "A walk in the park", "playlistId": "87654321"}]

    def lists(key, limit):
        if key == "12345678":
            time.sleep(1.5)
            return {"tracks": [song("Thunderstruck")]}
        return {"tracks": [song("Shape of You", "BBBBBBBBBBB")]}

    guest.get_playlist.side_effect = lists
    answer = client.get("/topic?q=walk+out+songs", headers={"X-Mai-Token": "test"})
    assert [t["title"] for t in answer.json()["tracks"]] == ["Thunderstruck"]
