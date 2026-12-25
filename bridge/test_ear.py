from unittest.mock import patch

import pytest
import server

from test_moods import song


@pytest.fixture
def guest():
    with patch("ytmusicapi.YTMusic") as ctor:
        yield ctor.return_value
        ctor.assert_called_once_with()


def test_lofi_featured_before_uploads(guest):
    def results(query, filter, limit):
        assert filter == "featured_playlists"
        return [{"title": "Lo-Fi Loft", "browseId": "VLRDCLxxxx"},
                {"title": "Living Room Lofi", "browseId": "VLRDCLyyyy"},
                {"title": "Unrelated beats", "playlistId": "RDCLzzzz"}]
    guest.search.side_effect = results
    guest.get_playlist.return_value = {"tracks": [
        song("Short", duration_seconds=49), song("Short"), song("Upload", videoType="MUSIC_VIDEO_TYPE_UGC"), song("Talk", videoType="MUSIC_VIDEO_TYPE_PODCAST_EPISODE"),
        song("Too short", duration_seconds=44), song("Over", duration_seconds=721), song("Unavailable", isAvailable=False)
    ]}
    rows = server._playlist_tracks("lofi beats", 15)
    assert [(r["title"], r["playlist_count"], r["playlist_exact_count"]) for r in rows] == [("Short", 2, 0)]
    assert guest.search.call_count == 1
    assert guest.get_playlist.call_count == 2


def test_fallback_keeps_exact_votes_separate_and_distinct(guest):
    guest.search.side_effect = [
        [{"title": "Liquid DnB", "browseId": "VLRDCLxxxx"}],
        [{"title": "Liquid Drum & Bass", "playlistId": "RDCLxxxx"},
         {"title": "Liquid Drum and Bass", "playlistId": "PLyyyyyy"},
         {"title": "Liquid drum and bass", "playlistId": "PLzzzzzz"}]]
    guest.get_playlist.side_effect = lambda key, limit: {"tracks": [
        song("Tune"), song("Tune"), song("Tune (Instrumental)", "bbbbbbbbbbb") if key == "PLyyyyyy" else None]}
    rows = server._playlist_tracks("liquid drum and bass", 15)
    assert [(r["title"], r["playlist_exact_count"]) for r in rows] == [("Tune", 2), ("Tune (Instrumental)", 1)]
    assert guest.get_playlist.call_count == 2


def test_featured_error_and_malformed_community_list(guest):
    guest.search.side_effect = [ValueError(), [{"title": "Hip Hop", "browseId": "VLPLxxxxxx"},
                                                {"title": "HIP-HOP", "playlistId": "PLyyyyyy"}]]
    guest.get_playlist.side_effect = lambda key, limit: {"tracks": None if key == "PLxxxxxx" else [song("Beat")]}
    assert server._playlist_tracks("hiphop", 15)[0]["playlist_exact_count"] == 1


def test_no_credit_for_generic_beats(guest):
    guest.search.return_value = [{"title": "Party Beats", "playlistId": "RDCLxxxx"}]
    assert server._playlist_tracks("lo-fi beats", 10) == []
    guest.get_playlist.assert_not_called()


def test_blue_is_not_the_blues(guest):
    guest.search.return_value = [{"title": "Blues", "playlistId": "RDCLxxxx"}]
    assert server._playlist_tracks("blue", 10) == []
    guest.get_playlist.assert_not_called()


def test_related_curated_beats_never_claim_exact_votes(guest):
    guest.search.return_value = [{"title": "Lofi Loft", "browseId": "VLRDCLxxxx"},
                                 {"title": "Lofi Christmas", "browseId": "VLRDCLzzzz"},
                                 {"title": "Jazzhop Studies", "browseId": "VLRDCLyyyy"}]
    guest.get_playlist.return_value = {"tracks": [song("Beat")]}
    rows = server._playlist_tracks("chillhop", 15)
    assert rows[0]["playlist_count"] == 2
    assert rows[0]["playlist_exact_count"] == 0
    assert {c.args[0] for c in guest.get_playlist.call_args_list} == {"RDCLxxxx", "RDCLyyyy"}


def test_bad_public_payload_does_not_discard_the_other_list(guest):
    guest.search.side_effect = [{"error": True}, [{"title": "Techno", "playlistId": "PLyyyyyy"}]]
    guest.get_playlist.return_value = {"tracks": [song("Malformed", videoType=[]), song("Pulse")]}
    rows = server._playlist_tracks("Techno", 15)
    assert [(r["title"], r["playlist_exact_count"]) for r in rows] == [("Pulse", 1)]
