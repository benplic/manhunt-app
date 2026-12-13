"""Resolve built-in preset identifiers to module snapshots."""

from __future__ import annotations

from typing import Any

from app.errors import ApiError, ErrorCode
from app.presets.classic import CLASSIC_ID, classic_preset
from app.presets.incognito import INCOGNITO_ID, incognito_preset


def resolve_preset(
    preset_id: str,
    overrides: dict[str, dict[str, Any]] | None = None,
    *,
    validate: bool = False,
) -> dict[str, Any]:
    if preset_id == CLASSIC_ID:
        return classic_preset(overrides, validate=validate)
    if preset_id == INCOGNITO_ID:
        return incognito_preset(overrides, validate=validate)
    raise ApiError(ErrorCode.PRESET_NOT_FOUND, "Unknown preset.", status_code=404)