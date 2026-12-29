"""Arena floors remain supported; MERC42 sample shed overlays until assets are fixed."""

from uuid import uuid4

from fastapi.testclient import TestClient

from app.engine.arena import arena_from_dict, validate_arena
from app.games.service import _sample_mall_arena


def test_sample_mall_arena_has_no_floor_overlay_until_asset_fixed() -> None:
    arena = arena_from_dict(_sample_mall_arena())
    assert arena.default_floor_id is None
    assert arena.floors == []
    assert validate_arena(arena) == []


def _auth(client: TestClient, name: str) -> dict:
    return client.post(
        "/v1/auth/dev",
        json={"display_name": name, "installation_id": str(uuid4()), "age": 18},
    ).json()


def _headers(auth: dict) -> dict:
    return {"Authorization": f"Bearer {auth['access_token']}"}


def test_merc42_view_has_no_floor_overlay(client: TestClient) -> None:
    headers = _headers(_auth(client, "Casey"))
    gid = client.post("/v1/games/join", headers=headers, json={"join_code": "MERC42"}).json()["id"]
    view = client.get(f"/v1/games/{gid}", headers=headers).json()
    assert view["arena"].get("floors", []) == []
    assert view["map_mode"] == "periodic"