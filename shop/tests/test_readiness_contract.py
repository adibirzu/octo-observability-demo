from contextlib import asynccontextmanager

import pytest
from fastapi.testclient import TestClient

from server import main


def test_health_exposes_build_identity(monkeypatch):
    monkeypatch.setenv("SOURCE_COMMIT", "c" * 40)
    monkeypatch.setenv("BUILD_VERSION", "release-1")
    assert TestClient(main.app).get("/health").json()["build"] == {
        "source_commit": "c" * 40, "version": "release-1"
    }


@pytest.mark.parametrize("healthy", [True, False])
def test_readiness_is_bounded_and_tracks_database(monkeypatch, healthy):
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
    assert set(response.json()) <= {"ready", "database", "apm_configured", "rum_configured", "logging_configured", "workflow_gateway_configured"}
    assert "sensitive-marker" not in response.text
