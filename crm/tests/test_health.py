"""Minimal health check test to satisfy pre-push hook."""

from pathlib import Path

import pytest
from fastapi.testclient import TestClient


def test_config_loads():
    """Verify config module imports and instantiates."""
    from server.config import Config
    cfg = Config()
    assert cfg is not None


@pytest.mark.parametrize("source, expected", [("b" * 40, "b" * 40), ("invalid", "unknown")])
def test_health_build_identity(monkeypatch, source, expected):
    monkeypatch.setenv("APP_ENV", "development")
    from server import config
    monkeypatch.setattr(config, "cfg", config.Config())
    from server.main import app
    monkeypatch.setenv("SOURCE_COMMIT", source)
    monkeypatch.setenv("BUILD_VERSION", "release-1")
    client = TestClient(app)
    for route in ("/health", "/api/version"):
        assert client.get(route).json()["build"] == {
            "source_commit": expected, "version": "release-1"
        }


def test_version_legacy_keys_and_missing_build(monkeypatch):
    monkeypatch.setenv("APP_ENV", "development")
    from server import config
    monkeypatch.setattr(config, "cfg", config.Config())
    from server.main import app
    for name in ("SOURCE_COMMIT", "BUILD_VERSION", "APP_VERSION"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv("GIT_SHA", "legacy-sha")
    monkeypatch.setenv("APP_IMAGE_TAG", "legacy-tag")
    body = TestClient(app).get("/api/version").json()
    assert body["build"] == {"source_commit": "unknown", "version": "unknown"}
    assert body["git_sha"] == "legacy-sha"
    assert body["image_tag"] == "legacy-tag"


def test_favicon_is_wired_in_template_and_route() -> None:
    repo_root = Path(__file__).resolve().parent.parent
    base_template = (repo_root / "server" / "templates" / "base.html").read_text()
    main_module = (repo_root / "server" / "main.py").read_text()

    assert 'rel="icon"' in base_template
    assert "/static/img/octo-icon.png" in base_template
    assert '"/favicon.ico"' in main_module
    assert "async def favicon()" in main_module
