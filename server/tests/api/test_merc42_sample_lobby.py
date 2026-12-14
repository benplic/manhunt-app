"""MERC42 is the incognito sample lobby: bots, mall arena, 30s start, then head_start."""

from uuid import UUID, uuid4

from fastapi.testclient import TestClient


def _auth(client: TestClient, name: str) -> dict:
    return client.post(
        "/v1/auth/dev",
        json={"display_name": name, "installation_id": str(uuid4()), "age": 18},
    ).json()


def _headers(auth: dict) -> dict:
    return {"Authorization": f"Bearer {auth['access_token']}"}


def test_merc42_fills_bots_starts_with_incognito_and_mall(client: TestClient) -> None:
    headers = _headers(_auth(client, "Casey"))
    joined = client.post("/v1/games/join", headers=headers, json={"join_code": "MERC42"})
    assert joined.status_code == 200
    game_id = joined.json()["id"]
    body = client.get(f"/v1/games/{game_id}", headers=headers).json()
    assert body["you"]["is_host"] is True
    assert len(body["players"]) == 6
    assert body["lobby_starts_in_s"] == 30
    assert body["demo"] is not None
    game = client.app.state.manager.sessions[UUID(game_id)]
    assert game.state.preset["id"] == "incognito"
    assert game.state.preset["modules"]["tag_policy"]["method"] == "uwb_pulse"
    assert game.state.arena.name == "Sample mall"
    assert abs(game.state.arena.boundary_circle.center.lat - 40.7348) < 0.001
    assert abs(game.state.arena.boundary_circle.center.lon - (-73.8688)) < 0.001
    for _ in range(30):
        client.app.state.manager.tick_all()
    assert client.get(f"/v1/games/{game_id}", headers=headers).json()["phase"] == "head_start"


def test_merc42_rejects_host_name_matching_a_bot(client: TestClient) -> None:
    headers = _headers(_auth(client, "Riley Chen"))
    denied = client.post("/v1/games/join", headers=headers, json={"join_code": "MERC42"})
    assert denied.status_code == 409
    assert denied.json()["error"]["code"] == "DISPLAY_NAME_TAKEN"


def test_merc42_second_join_reuses_lobby(client: TestClient) -> None:
    first = _headers(_auth(client, "Casey"))
    second = _headers(_auth(client, "Morgan"))
    created = client.post("/v1/games/join", headers=first, json={"join_code": "merc42"})
    assert created.status_code == 200
    game_id = created.json()["id"]
    again = client.post("/v1/games/join", headers=second, json={"join_code": "MERC42"})
    assert again.status_code == 200
    assert again.json()["id"] == game_id
    view = client.get(f"/v1/games/{game_id}", headers=first).json()
    assert len(view["players"]) == 7


def test_merc42_join_recycles_a_started_sample(client: TestClient) -> None:
    host = _headers(_auth(client, "Casey"))
    first = client.post("/v1/games/join", headers=host, json={"join_code": "MERC42"})
    assert first.status_code == 200
    old_id = first.json()["id"]
    for _ in range(30):
        client.app.state.manager.tick_all()
    started = client.get(f"/v1/games/{old_id}", headers=host).json()
    assert started["phase"] != "lobby"

    stranger = _headers(_auth(client, "Morgan"))
    recycled = client.post("/v1/games/join", headers=stranger, json={"join_code": "MERC42"})
    assert recycled.status_code == 200
    assert recycled.json()["id"] != old_id
    view = client.get(f"/v1/games/{recycled.json()['id']}", headers=stranger).json()
    assert view["phase"] == "lobby"
    assert view["you"]["is_host"] is True


def test_merc42_uses_circle_zones_and_shrink(client: TestClient) -> None:
    from app.engine.arena import ZoneKind, validate_arena

    headers = _headers(_auth(client, "Casey"))
    joined = client.post("/v1/games/join", headers=headers, json={"join_code": "MERC42"})
    assert joined.status_code == 200
    game_id = joined.json()["id"]
    game = client.app.state.manager.sessions[UUID(game_id)]

    assert game.state.arena.boundary_circle is not None
    assert game.state.arena.boundary_circle.radius_m >= 150
    assert validate_arena(game.state.arena) == []
    kinds = {zone.kind for zone in game.state.arena.zones}
    assert ZoneKind.SAFE in kinds
    assert ZoneKind.OUT_OF_BOUNDS in kinds
    assert ZoneKind.SEEKER_SPAWN in kinds

    shrink = game.state.preset["modules"]["zone_shrink"]
    assert shrink["enabled"] is True
    assert shrink["every"] == 1
    assert game.state.preset["modules"]["head_start"]["seeker_lock"] == "spawn_zone"
    assert game.state.preset["modules"]["floors"]["enforced"] is True

    view = client.get(f"/v1/games/{game_id}", headers=headers).json()
    assert view["arena"]["boundary_circle"] is not None
    assert view["timers"]["zone"] is not None
    assert view["timers"]["zone"]["shrinks_in_s"] == 60