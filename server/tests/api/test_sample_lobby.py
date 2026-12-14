"""PARK42 is the solo sample lobby: bots, classic rules, a 30s start, then end."""

from uuid import UUID, uuid4

from fastapi.testclient import TestClient

from app.games.join_code import generate


class _Scripted:
    def __init__(self, chars: str) -> None:
        self.chars = list(chars)

    def choice(self, _alphabet: str) -> str:
        return self.chars.pop(0)


def test_generate_skips_the_sample_code() -> None:
    assert generate(_Scripted("PARK42HUNT42")) == "HUNT42"  # type: ignore[arg-type]


def test_generate_skips_reserved_sample_codes() -> None:
    assert generate(_Scripted("PARK42HUNT42")) == "HUNT42"  # type: ignore[arg-type]
    assert generate(_Scripted("HIDE42HUNT42")) == "HUNT42"  # type: ignore[arg-type]


def _auth(client: TestClient, name: str) -> dict:
    return client.post(
        "/v1/auth/dev",
        json={"display_name": name, "installation_id": str(uuid4()), "age": 18},
    ).json()


def _headers(auth: dict) -> dict:
    return {"Authorization": f"Bearer {auth['access_token']}"}


def test_park42_rejects_host_name_matching_a_bot(client: TestClient) -> None:
    headers = _headers(_auth(client, "Riley Chen"))
    denied = client.post("/v1/games/join", headers=headers, json={"join_code": "PARK42"})
    assert denied.status_code == 409
    assert denied.json()["error"]["code"] == "DISPLAY_NAME_TAKEN"


def test_park42_fills_bots_starts_and_can_end(client: TestClient) -> None:
    headers = _headers(_auth(client, "Casey"))
    joined = client.post("/v1/games/join", headers=headers, json={"join_code": "PARK42"})
    assert joined.status_code == 200
    game_id = joined.json()["id"]
    view = client.get(f"/v1/games/{game_id}", headers=headers)
    assert view.status_code == 200
    body = view.json()
    assert body["you"]["is_host"] is True
    assert len(body["players"]) == 6
    roles = {player["role"] for player in body["players"]}
    assert "hider" in roles and "seeker" in roles
    assert body["lobby_starts_in_s"] == 30
    assert body["phase"] == "lobby"

    game = client.app.state.manager.sessions[UUID(game_id)]
    assert game.state.preset["id"] == "classic"
    assert game.state.preset["modules"]["roles"]["mode"] == "random"
    assert game.state.arena.name == "Sample park"

    for _ in range(29):
        client.app.state.manager.tick_all()
    mid = client.get(f"/v1/games/{game_id}", headers=headers).json()
    assert mid["phase"] == "lobby"
    assert mid["lobby_starts_in_s"] == 1

    client.app.state.manager.tick_all()
    started = client.get(f"/v1/games/{game_id}", headers=headers).json()
    assert started["phase"] == "head_start"
    assert started["lobby_starts_in_s"] is None

    ended = client.post(f"/v1/games/{game_id}/end", headers=headers)
    assert ended.status_code == 200
    payload = ended.json()
    assert payload["phase"] == "ended"
    assert payload["result"]["reason"]


def test_park42_after_end_opens_a_riverside_lobby(client: TestClient) -> None:
    headers = _headers(_auth(client, "Casey"))
    first = client.post("/v1/games/join", headers=headers, json={"join_code": "PARK42"})
    assert first.status_code == 200
    game_id = first.json()["id"]
    ended = client.post(f"/v1/games/{game_id}/end", headers=headers)
    assert ended.status_code == 200
    second = client.post("/v1/games/join", headers=headers, json={"join_code": "PARK42"})
    assert second.status_code == 200
    assert second.json()["id"] != game_id
    view = client.get(f"/v1/games/{second.json()['id']}", headers=headers).json()
    assert view["phase"] == "lobby"
    lats = [point["lat"] for point in view["arena"]["boundary"]]
    assert min(lats) > 40


def test_second_park42_join_reuses_the_lobby(client: TestClient) -> None:
    first = _headers(_auth(client, "Casey"))
    second = _headers(_auth(client, "Morgan"))
    created = client.post("/v1/games/join", headers=first, json={"join_code": "park42"})
    assert created.status_code == 200
    game_id = created.json()["id"]
    again = client.post("/v1/games/join", headers=second, json={"join_code": "PARK42"})
    assert again.status_code == 200
    assert again.json()["id"] == game_id
    view = client.get(f"/v1/games/{game_id}", headers=first).json()
    # The second person joins the same lobby. Bots are not created again.
    assert len(view["players"]) == 7


def test_park42_join_recycles_a_started_sample(client: TestClient) -> None:
    host = _headers(_auth(client, "Casey"))
    first = client.post("/v1/games/join", headers=host, json={"join_code": "PARK42"})
    assert first.status_code == 200
    old_id = first.json()["id"]
    # Advance past lobby so a stranger cannot sit down.
    for _ in range(30):
        client.app.state.manager.tick_all()
    started = client.get(f"/v1/games/{old_id}", headers=host).json()
    assert started["phase"] != "lobby"

    stranger = _headers(_auth(client, "Morgan"))
    recycled = client.post("/v1/games/join", headers=stranger, json={"join_code": "PARK42"})
    assert recycled.status_code == 200
    assert recycled.json()["id"] != old_id
    view = client.get(f"/v1/games/{recycled.json()['id']}", headers=stranger).json()
    assert view["phase"] == "lobby"
    assert view["you"]["is_host"] is True


def test_park42_uses_circle_arena_zones_and_shrink(client: TestClient) -> None:
    from app.engine.arena import ZoneKind, validate_arena

    headers = _headers(_auth(client, "Casey"))
    joined = client.post("/v1/games/join", headers=headers, json={"join_code": "PARK42"})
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

    view = client.get(f"/v1/games/{game_id}", headers=headers).json()
    assert view["arena"]["boundary_circle"] is not None
    assert view["timers"]["zone"] is not None
    assert view["timers"]["zone"]["shrinks_in_s"] == 60

