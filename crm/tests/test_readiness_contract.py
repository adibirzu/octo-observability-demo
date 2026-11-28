from contextlib import asynccontextmanager

import pytest
from fastapi.testclient import TestClient


@pytest.mark.parametrize("healthy", [True, False])
def test_readiness_is_bounded_and_tracks_database(monkeypatch, healthy):
    monkeypatch.setenv("APP_ENV", "development")
    from server import config

    monkeypatch.setattr(config, "cfg", config.Config())
    from server import main

    @asynccontextmanager
    async def database():
        if not healthy:
            raise RuntimeError("sensitive-marker")
        class DB:
            async def execute(self, query):
                pass
        yield DB()

    monkeypatch.setattr(main, "get_db", database)
    response = TestClient(main.app).get("/ready")
    assert response.status_code == (200 if healthy else 503)
    assert response.json()["ready"] is healthy
    assert set(response.json()) <= {"ready", "database", "apm_configured", "rum_configured", "logging_configured"}
    assert "sensitive-marker" not in response.text
