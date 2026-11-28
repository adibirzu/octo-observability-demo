"""GET /api/version — returns image tag + git SHA + schema version.

Fed by env vars the build pipeline stamps into the container:
    APP_IMAGE_TAG, GIT_SHA, SCHEMA_VERSION
Absence falls back to ``unknown``.

Having this endpoint means:
- On-call can `curl /api/version` and paste the output in a ticket
  without asking which image is actually running.
- Blue/green cutovers have a verifiable target (check the old version
  first, flip, curl the new version, confirm it flipped).
- Upgrade tooling (KG-040) can poll /api/version after a rollout to
  confirm every replica is on the new tag before proceeding.
"""

from __future__ import annotations

import os
import re
from typing import Any

from fastapi import APIRouter

router = APIRouter(tags=["meta"])


def build_identity() -> dict[str, str]:
    commit = os.getenv("SOURCE_COMMIT", "")
    return {
        "source_commit": commit if re.fullmatch(r"[0-9a-fA-F]{40}", commit) else "unknown",
        "version": os.getenv("BUILD_VERSION") or os.getenv("APP_VERSION") or "unknown",
    }


@router.get("/api/version")
async def version() -> dict[str, Any]:
    return {
        "build": build_identity(),
        "service": os.getenv("APP_NAME", "octo-drone-shop"),
        "image_tag": os.getenv("BUILD_VERSION") or os.getenv("APP_IMAGE_TAG") or "unknown",
        "git_sha": os.getenv("SOURCE_COMMIT") or os.getenv("GIT_SHA") or "unknown",
        "schema_version": os.getenv("SCHEMA_VERSION", "unknown"),
        "environment": os.getenv("ENVIRONMENT", "unknown"),
    }
