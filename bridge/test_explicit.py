import pytest
import server

from test_moods import song


@pytest.mark.parametrize("badge", [True, False])
def test_explicit_preserves_the_provider_value(badge):
    assert server._normalize_track(song("A", isExplicit=badge))["explicit"] is badge


@pytest.mark.parametrize("metadata", [{}, {"isExplicit": None}, {"isExplicit": "false"}, {"isExplicit": 0}])
def test_explicit_never_turns_a_missing_or_malformed_badge_into_false(metadata):
    assert "explicit" not in server._normalize_track(song("A", **metadata))
