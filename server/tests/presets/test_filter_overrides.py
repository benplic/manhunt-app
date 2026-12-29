"""Preset override filtering for pack-safe create."""

from __future__ import annotations

from uuid import uuid4

from fastapi.testclient import TestClient

from app.engine.arena import arena_to_dict
from app.presets.filter import filter_preset_overrides
from tests.engine.helpers import square


def test_filter_drops_other_pack_keys() -> None:
    mixed = {
        "power_ups": {
            "shrink_now_cost": 40,
            "listen_enabled": True,
            "scope_radius_m": 8,
        },
        "tag_policy": {"cone_half_angle_deg": 25},
    }
    incognito = filter_preset_overrides("incognito", mixed)
    assert incognito is not None
    assert "shrink_now_cost" not in incognito.get("power_ups", {})
    assert incognito["power_ups"]["listen_enabled"] is True

    classic = filter_preset_overrides("classic", mixed)
    assert classic is not None
    assert "listen_enabled" not in classic.get("power_ups", {})
    assert classic["power_ups"]["shrink_now_cost"] == 40


def test_create_incognito_with_mixed_overrides_succeeds(client: TestClient) -> None:
    token = client.post(
        "/v1/auth/dev",
        json={"display_name": "Casey", "installation_id": str(uuid4()), "age": 18},
    ).json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}
    arena = client.post(
        "/v1/arenas",
        headers=headers,
        json=arena_to_dict(square()),
    ).json()
    game = client.post(
        "/v1/games",
        headers=headers,
        json={
            "arena_id": arena["id"],
            "preset_id": "incognito",
            "overrides": {
                "power_ups": {
                    "shrink_now_cost": 99,
                    "listen_enabled": True,
                },
            },
        },
    )
    assert game.status_code == 200


def test_create_incognito_accepts_ios_uwb_pulse_method(client: TestClient) -> None:
    """iOS create overlays BuiltInPreset tag_policy.method = uwb_pulse."""
    token = client.post(
        "/v1/auth/dev",
        json={"display_name": "Casey", "installation_id": str(uuid4()), "age": 18},
    ).json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}
    arena = client.post(
        "/v1/arenas",
        headers=headers,
        json=arena_to_dict(square()),
    ).json()
    game = client.post(
        "/v1/games",
        headers=headers,
        json={
            "arena_id": arena["id"],
            "preset_id": "incognito",
            "overrides": {
                "tag_policy": {
                    "method": "uwb_pulse",
                    "radius_m": 3,
                    "pulse_cooldown_s": 20,
                    "volume": "bubble",
                    "friendly_fire": False,
                },
            },
        },
    )
    assert game.status_code == 200, game.text
    assert game.json()["tag_method"] == "uwb_pulse"


def test_create_classic_rejects_uwb_pulse_method(client: TestClient) -> None:
    token = client.post(
        "/v1/auth/dev",
        json={"display_name": "Casey", "installation_id": str(uuid4()), "age": 18},
    ).json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}
    arena = client.post(
        "/v1/arenas",
        headers=headers,
        json=arena_to_dict(square()),
    ).json()
    game = client.post(
        "/v1/games",
        headers=headers,
        json={
            "arena_id": arena["id"],
            "preset_id": "classic",
            "overrides": {"tag_policy": {"method": "uwb_pulse"}},
        },
    )
    assert game.status_code == 422
    assert "tag_policy.method" in game.json()["error"]["message"]


def test_filter_keeps_unknown_keys_for_validation() -> None:
    mixed = {"head_start": {"duration": 60, "not_a_real_rule": 1}}
    classic = filter_preset_overrides("classic", mixed)
    assert classic == mixed