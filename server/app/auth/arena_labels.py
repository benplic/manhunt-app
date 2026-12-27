"""Validate user-visible labels on arena payloads."""

from __future__ import annotations

from typing import Any

from app.auth.text_policy import assert_label_allowed
from app.engine.arena import arena_from_dict


def assert_arena_labels(data: dict[str, Any], arena_name: str) -> str:
    """Return normalized arena name after label checks."""
    name = assert_label_allowed(arena_name, field="Arena name")
    arena = arena_from_dict({**data, "name": name})
    for zone in arena.zones:
        assert_label_allowed(zone.name, field="Zone name")
    for floor in arena.floors:
        assert_label_allowed(floor.name, field="Floor name")
        for landmark in floor.landmarks:
            assert_label_allowed(landmark.name, field="Landmark name")
    return name