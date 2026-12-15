"""Arena floor overlays and landmarks (MERC42 mall demo)."""

from uuid import uuid4

from fastapi.testclient import TestClient

from app.engine.arena import arena_from_dict, validate_arena
from app.games.service import _sample_mall_arena


def test_sample_mall_arena_includes_l1_overlay_and_landmarks() -> None:
    arena = arena_from_dict(_sample_mall_arena())
    assert arena.default_floor_id == "L1"
    assert len(arena.floors) == 1
    assert arena.floors[0].id == "L1"
    assert arena.floors[0].overlay is not None
    assert arena.floors[0].overlay.asset == "hide42_l1"
    assert len(arena.floors[0].landmarks) >= 5
    assert validate_arena(arena) == []


def _auth(client: TestClient, name: str) -> dict:
    return client.post(
        "/v1/auth/dev",
        json={"display_name": name, "installation_id": str(uuid4()), "age": 18},
    ).json()


def _headers(auth: dict) -> dict:
    return {"Authorization": f"Bearer {auth['access_token']}"}


def test_merc42_view_exposes_floors_and_landmarks(client: TestClient) -> None:
    headers = _headers(_auth(client, "Casey"))
    gid = client.post("/v1/games/join", headers=headers, json={"join_code": "MERC42"}).json()["id"]
    view = client.get(f"/v1/games/{gid}", headers=headers).json()
    assert view["arena"]["default_floor_id"] == "L1"
    assert view["arena"]["floors"][0]["landmarks"][0]["name"]
    assert "overlay" in view["arena"]["floors"][0]