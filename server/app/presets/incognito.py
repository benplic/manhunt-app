"""Incognito mode defaults — stealth session, not a patched Classic dict."""

from __future__ import annotations

from copy import deepcopy
from typing import Any

from app.errors import ApiError, ErrorCode
from app.presets.classic import _value_allowed, validate_override_keys, validate_overrides

INCOGNITO_ID = "incognito"
INCOGNITO_BLURB = "Blend in and pulse-tag up close — best for crowded areas."

# Stealth kit only. Classic chase ids are omitted; pulse games default those off in power_ups.
_INCOGNITO_POWER_UPS: dict[str, Any] = {
    "enabled": True,
    "scope_enabled": True,
    "scope_cost": 50,
    "scope_radius_m": 8,
    "shield_enabled": True,
    "shield_cost": 50,
    "shield_pulse_block": True,
    "listen_enabled": True,
    "listen_cost": 35,
    "listen_duration": 10,
    "tripwire_enabled": True,
    "tripwire_cost": 40,
    "tripwire_duration": 90,
    "tripwire_max_active": 2,
    "tripwire_inner_m": 4,
    "tripwire_outer_m": 12,
    "footprints_enabled": True,
    "footprints_cost": 45,
    "footprints_window_s": 30,
    "walkie_enabled": True,
    "walkie_cost": 15,
    "walkie_arm_s": 45,
}

_REVEAL_OFF: dict[str, Any] = {
    "enabled": True,
    "location_mode": "off",
    "persistence": "timed",
    "interval": 60,
    "display": 10,
    "fuzz": 30,
    "hints_enabled": False,
    "hints_persistence": "persistent",
    "hints_interval": 5,
}

_PERIODIC_REVEAL: dict[str, Any] = {
    "enabled": True,
    "location_mode": "fuzzy",
    "persistence": "timed",
    "interval": 60,
    "display": 10,
    "fuzz": 30,
    "hints_enabled": False,
    "hints_persistence": "persistent",
    "hints_interval": 5,
}

_ALLOWED_MAP_MODES = frozenset({"periodic", "dark"})


def apply_map_mode(modules: dict[str, dict[str, Any]]) -> None:
    """Apply Incognito map_mode onto reveal modules (mutates ``modules`` in place)."""
    mode = str(modules.get("map_mode", {}).get("mode", "periodic"))
    reveal = modules.setdefault("reveal_fuzzy", {})
    seeker = modules.setdefault("reveal_seekers", {})
    hot = modules.setdefault("hot_cold", {})
    if mode == "dark":
        reveal.update(_REVEAL_OFF)
        seeker.update({**_REVEAL_OFF, "location_mode": "off"})
        hot["enabled"] = False
        return
    if mode == "periodic":
        reveal.update(deepcopy(_PERIODIC_REVEAL))
        seeker.update(deepcopy(_PERIODIC_REVEAL))
        hot["enabled"] = False
        return
    raise ApiError(
        ErrorCode.VALIDATION_FAILED,
        f"Unknown map_mode {mode!r}.",
        status_code=422,
    )


# Backward-compatible name used by lobby apply paths.
apply_dark_map = apply_map_mode


INCOGNITO_MODULES: dict[str, dict[str, Any]] = {
    "roles": {
        "mode": "random",
        "seeker_count": 1,
        "show_roles_globally": False,
        "teammates_know_teams": True,
        "hunt_structure": "teams",
    },
    "head_start": {
        "enabled": True,
        "duration": 45,
        "seeker_lock": "locked_map",
    },
    "reveal_fuzzy": dict(_PERIODIC_REVEAL),
    "reveal_seekers": dict(_PERIODIC_REVEAL),
    "tag_policy": {
        "method": "uwb_pulse",
        "radius_m": 3,
        "pulse_cooldown_s": 20,
        "volume": "bubble",
        "cone_half_angle_deg": 30,
        "friendly_fire": False,
        "result": "eliminate",
        "pairing_m": 30,
    },
    "zone_policy": {
        "margin_m": 5,
        "oob_countdown": 15,
        "hider_oob_penalty": "auto_tag",
        "seeker_oob_penalty": "forced_reveal",
        "safe_visit": 60,
        "safe_cooldown": 60,
        "safe_remove_after": 0,
    },
    "zone_shrink": {
        "enabled": False,
        "every": 5,
        "shrink_to": 75,
        "min_radius_m": 50,
    },
    "floors": {
        "enforced": False,
        "wrong_floor_countdown": 15,
        "hider_penalty": "auto_tag",
        "seeker_penalty": "forced_reveal",
        "unknown_grace_s": 30,
    },
    "signal_loss": {
        "enabled": True,
        "silence": 45,
        "penalty_after": 180,
        "penalty": "none",
    },
    "win": {"condition": "either", "time_limit": 30},
    "hot_cold": {"enabled": False, "interval": 5},
    "points": {
        "survival_s": 300,
        "survival_points": 10,
        "close_m": 15,
        "escape_m": 30,
        "close_hold_s": 5,
        "close_call_points": 20,
        "others_tagged_points": 15,
        "taunt_enabled": False,
        "taunt_s": 8,
        "taunt_cooldown": 45,
    },
    "power_ups": dict(_INCOGNITO_POWER_UPS),
    "effects": {},
    "blind_lobby": {"enabled": False},
    "map_mode": {"mode": "periodic"},
    "blown_cover": {
        "enabled": True,
        "preset": "run",
        "sustain_s": 5,
        "pin_s": 15,
    },
}
apply_map_mode(INCOGNITO_MODULES)


def incognito_preset(
    overrides: dict[str, dict[str, Any]] | None = None,
    *,
    validate: bool = False,
) -> dict[str, Any]:
    modules = deepcopy(INCOGNITO_MODULES)
    if overrides:
        if validate:
            validate_override_keys(modules, overrides)
            validate_incognito_rule_edits(overrides)
        if "map_mode" in overrides:
            modules.setdefault("map_mode", {}).update(overrides["map_mode"])
        for module_id, fields in overrides.items():
            if module_id not in modules:
                raise ApiError(
                    ErrorCode.VALIDATION_FAILED,
                    f"Unknown module {module_id}.",
                    status_code=422,
                )
            modules[module_id].update(fields)
        apply_map_mode(modules)
    return {"id": INCOGNITO_ID, "name": "Incognito", "modules": modules}


def validate_incognito_rule_edits(overrides: dict[str, dict[str, Any]]) -> None:
    """Lobby rule edits for Incognito games — keys must exist in INCOGNITO_MODULES."""
    from app.schemas.modules import SCHEMAS

    if not overrides:
        raise ApiError(ErrorCode.VALIDATION_FAILED, "No rule changes given.", status_code=422)
    for module_id, fields in overrides.items():
        defaults = INCOGNITO_MODULES.get(module_id)
        if defaults is None or not isinstance(fields, dict):
            raise ApiError(
                ErrorCode.VALIDATION_FAILED,
                f"Unknown module {module_id}.",
                status_code=422,
            )
        schema_fields = SCHEMAS.get(module_id, {}).get("fields", {})
        for key, value in fields.items():
            if key not in defaults:
                raise ApiError(
                    ErrorCode.VALIDATION_FAILED,
                    f"Unknown rule {module_id}.{key}.",
                    status_code=422,
                    details={"field": f"{module_id}.{key}"},
                )
            if module_id == "map_mode" and key == "mode" and value not in _ALLOWED_MAP_MODES:
                raise ApiError(
                    ErrorCode.VALIDATION_FAILED,
                    "Incognito map mode must be periodic or dark.",
                    status_code=422,
                    details={"field": "map_mode.mode"},
                )
            if not _value_allowed(defaults[key], schema_fields.get(key), value):
                raise ApiError(
                    ErrorCode.VALIDATION_FAILED,
                    f"{module_id}.{key} has an invalid value.",
                    status_code=422,
                    details={"field": f"{module_id}.{key}"},
                )
            # Incognito create ships method uwb_pulse from the iOS built-in overlay.
            if module_id == "tag_policy" and key == "method" and value != "uwb_pulse":
                raise ApiError(
                    ErrorCode.VALIDATION_FAILED,
                    "tag_policy.method has an invalid value.",
                    status_code=422,
                    details={"field": "tag_policy.method"},
                )
    validate_overrides(overrides)