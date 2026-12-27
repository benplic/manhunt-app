"""Incognito mode defaults — UWB pulse tagging and dark-map stealth play."""

from __future__ import annotations

from copy import deepcopy
from typing import Any

from app.engine.modules.power_ups import CATALOG
from app.errors import ApiError, ErrorCode
from app.presets.classic import CLASSIC_MODULES, validate_override_keys, validate_overrides

INCOGNITO_ID = "incognito"
INCOGNITO_BLURB = "Blend in and pulse-tag up close — best for crowded areas."

QUIET_REVEAL_INTERVAL = 120
QUIET_REVEAL_DISPLAY = 5


def apply_map_mode(modules: dict[str, dict[str, Any]]) -> None:
    """Apply Incognito pack map_mode onto reveal modules (mutates ``modules`` in place)."""
    mode = str(modules.get("map_mode", {}).get("mode", "dark"))
    reveal = modules.setdefault("reveal_fuzzy", {})
    seeker = modules.setdefault("reveal_seekers", {})
    hot = modules.setdefault("hot_cold", {})
    if mode == "dark":
        reveal["location_mode"] = "off"
        seeker["location_mode"] = "off"
        hot["enabled"] = False
        return
    if mode == "quiet":
        reveal.update(
            {
                "location_mode": "fuzzy",
                "persistence": "timed",
                "interval": QUIET_REVEAL_INTERVAL,
                "display": QUIET_REVEAL_DISPLAY,
                "fuzz": 30,
                "hints_enabled": True,
                "hints_persistence": "persistent",
                "hints_interval": 5,
            }
        )
        seeker.update(deepcopy(CLASSIC_MODULES["reveal_seekers"]))
        hot.update(deepcopy(CLASSIC_MODULES["hot_cold"]))
        return
    if mode == "full":
        reveal.update(deepcopy(CLASSIC_MODULES["reveal_fuzzy"]))
        seeker.update(deepcopy(CLASSIC_MODULES["reveal_seekers"]))
        hot.update(deepcopy(CLASSIC_MODULES["hot_cold"]))
        return
    raise ApiError(
        ErrorCode.VALIDATION_FAILED,
        f"Unknown map_mode {mode!r}.",
        status_code=422,
    )


INCOGNITO_MODULES: dict[str, dict[str, Any]] = deepcopy(CLASSIC_MODULES)
INCOGNITO_MODULES["tag_policy"].update(
    {
        "method": "uwb_pulse",
        "radius_m": 3,
        "pulse_cooldown_s": 20,
        "volume": "bubble",
        "cone_half_angle_deg": 30,
        "friendly_fire": False,
    }
)
_INCOGNITO_KIT = frozenset({"scope", "shield", "listen", "tripwire", "footprints", "walkie"})
_incognito_power_ups: dict[str, Any] = {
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
for power_id in CATALOG:
    if power_id not in _INCOGNITO_KIT:
        _incognito_power_ups[f"{power_id}_enabled"] = False
INCOGNITO_MODULES["power_ups"].update(_incognito_power_ups)
INCOGNITO_MODULES["blind_lobby"] = {"enabled": False}
INCOGNITO_MODULES["blown_cover"] = {
    "enabled": True,
    "preset": "run",
    "sustain_s": 5,
    "pin_s": 15,
}
INCOGNITO_MODULES["roles"].update(
    {
        "show_roles_globally": False,
        "teammates_know_teams": True,
        "hunt_structure": "teams",
    }
)
INCOGNITO_MODULES["map_mode"] = {"mode": "dark"}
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
            validate_overrides(overrides)
        if "map_mode" in overrides:
            modules.setdefault("map_mode", {}).update(overrides["map_mode"])
            apply_map_mode(modules)
        for module_id, fields in overrides.items():
            if module_id not in modules:
                raise ApiError(
                    ErrorCode.VALIDATION_FAILED,
                    f"Unknown module {module_id}.",
                    status_code=422,
                )
            modules[module_id].update(fields)
    return {"id": INCOGNITO_ID, "name": "Incognito", "modules": modules}
