from unittest.mock import MagicMock

import pytest
from fastapi.testclient import TestClient

import server


@pytest.fixture(autouse=True)
def fresh_bridge(monkeypatch, tmp_path):
    """Every test starts with a guest bridge that knows nothing yet."""
    monkeypatch.setattr(server, "BRIDGE_TOKEN", "")
    monkeypatch.setattr(server, "AUTH_FILE", str(tmp_path / "no-auth.json"))
    monkeypatch.setattr(server, "WARM_NEW_RELEASES_ON_STARTUP", False)
    monkeypatch.setattr(server, "_ytm_client", None)
    server._stream_cache.clear()
    for cache in server._catalog_caches:
        cache.clear()


@pytest.fixture
def account(monkeypatch, tmp_path):
    """The file that says somebody is signed in."""
    file = tmp_path / "browser.json"
    file.write_text("{}")
    monkeypatch.setattr(server, "AUTH_FILE", str(file))
    return file


@pytest.fixture
def ytm(monkeypatch):
    """What the bridge takes for YouTube Music."""
    fake = MagicMock()
    monkeypatch.setattr(server, "_get_ytm", lambda: fake)
    return fake


@pytest.fixture
def client():
    with TestClient(server.app) as client:
        yield client
