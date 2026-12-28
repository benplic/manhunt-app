"""Regression tests for the 2026-12-27 security audit fixes."""

from __future__ import annotations

from uuid import UUID, uuid4

from fastapi.testclient import TestClient

from app.engine.arena import arena_to_dict
from tests.engine.helpers import square


def _auth(client: TestClient, name: str = "Casey") -> dict:
    response = client.post(
        "/v1/auth/dev",
        json={"display_name": name, "installation_id": str(uuid4()), "age": 18},
    )
    assert response.status_code == 200, response.text
    return response.json()


def _hdr(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def test_create_rejects_invalid_enum_value(client: TestClient) -> None:
    host = _auth(client)
    headers = _hdr(host["access_token"])
    arena = client.post("/v1/arenas", json=arena_to_dict(square()), headers=headers)
    created = client.post(
        "/v1/games",
        json={
            "arena_id": arena.json()["id"],
            "preset_id": "classic",
            "overrides": {"head_start": {"seeker_lock": "not_a_real_lock"}},
        },
        headers=headers,
    )
    assert created.status_code == 422
    assert created.json()["error"]["code"] == "VALIDATION_FAILED"


def test_create_rejects_unknown_rule_keys(client: TestClient) -> None:
    host = _auth(client)
    headers = _hdr(host["access_token"])
    arena = client.post("/v1/arenas", json=arena_to_dict(square()), headers=headers)
    assert arena.status_code == 200, arena.text
    created = client.post(
        "/v1/games",
        json={
            "arena_id": arena.json()["id"],
            "preset_id": "classic",
            "overrides": {"head_start": {"duration": 60, "not_a_real_rule": 1}},
        },
        headers=headers,
    )
    assert created.status_code == 422
    assert created.json()["error"]["code"] == "VALIDATION_FAILED"


def test_saved_preset_rejects_unknown_module(client: TestClient) -> None:
    host = _auth(client)
    saved = client.post(
        "/v1/presets/saved",
        json={"name": "Bad", "modules": {"not_a_module": {"enabled": True}}},
        headers=_hdr(host["access_token"]),
    )
    assert saved.status_code == 422
    assert saved.json()["error"]["code"] == "VALIDATION_FAILED"


def test_device_token_rejects_path_characters(client: TestClient) -> None:
    host = _auth(client)
    denied = client.put(
        "/v1/me/device-token",
        json={"token": "../not-a-device-token"},
        headers=_hdr(host["access_token"]),
    )
    assert denied.status_code == 422


def test_refresh_is_rate_limited(client: TestClient) -> None:
    host = _auth(client)
    refresh = host["refresh_token"]
    last = None
    for _ in range(11):
        last = client.post("/v1/auth/refresh", json={"refresh_token": refresh})
        if last.status_code == 200:
            refresh = last.json()["refresh_token"]
    assert last is not None
    blocked = client.post("/v1/auth/refresh", json={"refresh_token": refresh})
    assert blocked.status_code == 429
    assert blocked.json()["error"]["code"] == "RATE_LIMITED"


def test_logout_revokes_refresh_token(client: TestClient) -> None:
    host = _auth(client)
    out = client.post(
        "/v1/auth/logout",
        headers=_hdr(host["access_token"]),
        json={"refresh_token": host["refresh_token"]},
    )
    assert out.status_code == 200, out.text
    again = client.post("/v1/auth/refresh", json={"refresh_token": host["refresh_token"]})
    assert again.status_code == 401


def test_logout_invalidates_access_token(client: TestClient) -> None:
    host = _auth(client)
    token = host["access_token"]
    out = client.post(
        "/v1/auth/logout",
        headers=_hdr(token),
        json={"refresh_token": host["refresh_token"]},
    )
    assert out.status_code == 200, out.text
    me = client.get("/v1/me", headers=_hdr(token))
    assert me.status_code == 401


def test_server_block_refuses_join(client: TestClient) -> None:
    host = _auth(client, "Host")
    guest = _auth(client, "Guest")
    headers = _hdr(host["access_token"])
    arena = client.post("/v1/arenas", json=arena_to_dict(square()), headers=headers)
    game = client.post(
        "/v1/games",
        json={"arena_id": arena.json()["id"], "preset_id": "classic"},
        headers=headers,
    )
    assert game.status_code == 200, game.text
    blocked = client.post(
        "/v1/me/blocks",
        json={"player_id": guest["user"]["id"]},
        headers=headers,
    )
    assert blocked.status_code == 200, blocked.text
    join = client.post(
        "/v1/games/join",
        json={"join_code": game.json()["join_code"]},
        headers=_hdr(guest["access_token"]),
    )
    assert join.status_code == 403


def test_apple_auth_requires_nonce(client: TestClient) -> None:
    denied = client.post("/v1/auth/apple", json={"identity_token": "nope"})
    assert denied.status_code == 422


def test_pulse_without_uwb_tokens_does_not_tag(client: TestClient) -> None:
    seeker = _auth(client, "Seeker")
    hider = _auth(client, "Hider")
    headers = _hdr(seeker["access_token"])
    arena = client.post("/v1/arenas", json=arena_to_dict(square()), headers=headers)
    game = client.post(
        "/v1/games",
        json={
            "arena_id": arena.json()["id"],
            "preset_id": "incognito",
            "overrides": {"head_start": {"enabled": False}, "signal_loss": {"enabled": False}},
        },
        headers=headers,
    )
    gid = game.json()["id"]
    client.post(
        "/v1/games/join",
        json={"join_code": game.json()["join_code"]},
        headers=_hdr(hider["access_token"]),
    )
    view = client.get(f"/v1/games/{gid}", headers=headers).json()
    ids = {p["display_name"]: p["player_id"] for p in view["players"]}
    client.post(
        f"/v1/games/{gid}/roles",
        json={
            "mode": "manual",
            "assignments": {ids["Seeker"]: "seeker", ids["Hider"]: "hider"},
        },
        headers=headers,
    )
    client.post(f"/v1/games/{gid}/start", headers=headers)
    session = client.app.state.manager.get(UUID(gid))
    from datetime import UTC, datetime

    from app.engine.state import LocationReading
    from tests.engine.helpers import meters

    now = datetime.now(UTC)
    seeker_fix = meters(100, 100)
    hider_fix = meters(100, 102)
    session.record_location(
        UUID(ids["Seeker"]),
        LocationReading(
            lat=seeker_fix.lat, lon=seeker_fix.lon, accuracy_m=5, recorded_at=now
        ),
    )
    session.record_location(
        UUID(ids["Hider"]),
        LocationReading(
            lat=hider_fix.lat, lon=hider_fix.lon, accuracy_m=5, recorded_at=now
        ),
    )
    tagged = client.post(
        f"/v1/games/{gid}/tags/pulse",
        json={"candidates": [{"player_id": ids["Hider"], "range_m": 1.5}]},
        headers=headers,
    )
    assert tagged.status_code == 409
    view = client.get(f"/v1/games/{gid}", headers=headers).json()
    players = {p["player_id"]: p for p in view["players"]}
    assert players[ids["Hider"]]["status"] == "active"
