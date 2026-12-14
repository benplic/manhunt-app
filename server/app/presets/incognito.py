"""Incognito mode defaults — UWB pulse tagging and dark-map stealth play."""

from __future__ import annotations

from copy import deepcopy
from typing import Any

from app.engine.modules.power_ups import CATALOG
from app.errors import ApiError, ErrorCode
from app.presets.classic import CLASSIC_MODULES, validate_overrides

INCOGNITO_ID = "incognito"
INCOGNITO_BLURB = "Blend in and pulse-tag up close — best for crowded areas."

INCOGNITO_MODULES: dict[str, dict[str, Any]] = deepcopy(CLASSIC_MODULES)
INCOGNITO_MODULES["tag_policy"].update(
    {
        "method": "uwb_pulse",
        "radius_m": 3,
        "pulse_cooldown_s": 20,
        "volume": "bubble",
        "friendly_fire": False,
    }
)
INCOGNITO_MODULES["reveal_fuzzy"]["location_mode"] = "off"
INCOGNITO_MODULES["reveal_seekers"]["location_mode"] = "off"
INCOGNITO_MODULES["hot_cold"]["enabled"] = False
_incognito_power_ups: dict[str, Any] = {
    "enabled": True,
    "scope_enabled": True,
    "scope_cost": 50,
    "scope_radius_m": 8,
}
for power_id in CATALOG:
    if power_id != "scope":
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


def incognito_preset(
    overrides: dict[str, dict[str, Any]] | None = None,
    *,
    validate: bool = False,
) -> dict[str, Any]:
    modules = deepcopy(INCOGNITO_MODULES)
    if overrides:
        if validate:
            validate_overrides(overrides)
            _reject_hunt_structure(overrides)
        for module_id, fields in overrides.items():
            if module_id not in modules:
                raise ApiError(
                    ErrorCode.VALIDATION_FAILED,
                    f"Unknown module {module_id}.",
                    status_code=422,
                )
            modules[module_id].update(fields)
    return {"id": INCOGNITO_ID, "name": "Incognito", "modules": modules}


def _reject_hunt_structure(overrides: dict[str, dict[str, Any]]) -> None:
    """P1 plays teams only. FFA and assigned targets stay P2/P3."""
    roles = overrides.get("roles")
    if not isinstance(roles, dict) or "hunt_structure" not in roles:
        return
    if roles["hunt_structure"] == "teams":
        return
    raise ApiError(
        ErrorCode.VALIDATION_FAILED,
        "Incognito P1 only accepts hunt_structure 'teams'. "
        "Free-for-all and assigned targets are P2/P3.",
        status_code=422,
        details={"field": "roles.hunt_structure"},
    )
