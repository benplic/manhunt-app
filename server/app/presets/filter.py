"""Drop override keys that belong to the other game pack before create validates."""

from __future__ import annotations

from typing import Any

from app.presets.classic import CLASSIC_ID, CLASSIC_MODULES
from app.presets.incognito import INCOGNITO_ID, INCOGNITO_MODULES


def filter_preset_overrides(
    preset_id: str,
    overrides: dict[str, dict[str, Any]] | None,
) -> dict[str, dict[str, Any]] | None:
    """Silently drop fields (or whole modules) that exist only on the other pack.

    Truly unknown keys are left in place so ``validate=True`` still returns 422.
    """
    if not overrides:
        return overrides
    own = _defaults_for(preset_id)
    other = _defaults_for(_other_preset_id(preset_id))
    if own is None:
        return overrides
    other = other or {}
    filtered: dict[str, dict[str, Any]] = {}
    for module_id, fields in overrides.items():
        if not isinstance(fields, dict):
            continue
        own_mod = own.get(module_id)
        other_mod = other.get(module_id)
        if own_mod is None and other_mod is not None:
            continue
        if own_mod is None:
            filtered[module_id] = dict(fields)
            continue
        other_mod = other_mod or {}
        kept: dict[str, Any] = {}
        for key, value in fields.items():
            if key in own_mod:
                kept[key] = value
            elif key in other_mod:
                continue
            else:
                kept[key] = value
        if kept:
            filtered[module_id] = kept
    return filtered


def _defaults_for(preset_id: str) -> dict[str, dict[str, Any]] | None:
    if preset_id == CLASSIC_ID:
        return CLASSIC_MODULES
    if preset_id == INCOGNITO_ID:
        return INCOGNITO_MODULES
    return None


def _other_preset_id(preset_id: str) -> str:
    if preset_id == CLASSIC_ID:
        return INCOGNITO_ID
    if preset_id == INCOGNITO_ID:
        return CLASSIC_ID
    return preset_id