"""HTTP pulse tagging for Incognito; Classic keeps QR."""

from datetime import timedelta
from uuid import UUID, uuid4

from fastapi.testclient import TestClient

from app.engine.arena import arena_to_dict
from app.engine.qr import make_qr_token
from app.engine.state import LocationReading
from tests.engine.helpers import meters, square


def _auth(client: TestClient, name: str) -> dict:
    response = client.post(
        "/v1/auth/dev",
        json={"display_name": name, "installation_id": str(uuid4()), "age": 18},
    )
    assert response.status_code == 200, response.text
    return response.json()


def _hdr(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


def _put(session, player_id: str, point) -> None:
    session.record_location(
        UUID(player_id),
        LocationReading(
            lat=point.lat,
            lon=point.lon,
            accuracy_m=5,
            recorded_at=session.clock.now(),
        ),
    )


def _start_incognito_hunt(
    client: TestClient,
    *,
    tag_policy_overrides: dict | None = None,
) -> tuple[str, dict, str, dict, dict[str, str]]:
    """Two-player Incognito hunt in active phase."""
    seeker = _auth(client, "Seeker")
    hider = _auth(client, "Hider")
    headers = _hdr(seeker["access_token"])
    arena = client.post("/v1/arenas", json=arena_to_dict(square()), headers=headers)
    assert arena.status_code == 200, arena.text
    overrides: dict = {
        "head_start": {"enabled": False},
        "signal_loss": {"enabled": False},
    }
    if tag_policy_overrides:
        overrides["tag_policy"] = tag_policy_overrides
    game = client.post(
        "/v1/games",
        json={
            "arena_id": arena.json()["id"],
            "preset_id": "incognito",
            "overrides": overrides,
        },
        headers=headers,
    )
    assert game.status_code == 200, game.text
    gid = game.json()["id"]
    code = game.json()["join_code"]
    client.post("/v1/games/join", json={"join_code": code}, headers=_hdr(hider["access_token"]))
    view = client.get(f"/v1/games/{gid}", headers=headers).json()
    ids = {p["display_name"]: p["player_id"] for p in view["players"]}
    roles = client.post(
        f"/v1/games/{gid}/roles",
        json={
            "mode": "manual",
            "assignments": {ids["Seeker"]: "seeker", ids["Hider"]: "hider"},
        },
        headers=headers,
    )
    assert roles.status_code == 200, roles.text
    started = client.post(f"/v1/games/{gid}/start", headers=headers)
    assert started.status_code == 200, started.text
    session = client.app.state.manager.get(UUID(gid))
    assert session is not None
    session.set_uwb_token(UUID(ids["Seeker"]), "seeker-uwb-token-01")
    session.set_uwb_token(UUID(ids["Hider"]), "hider-uwb-token-01")
    return gid, seeker, code, hider, ids


def _start_classic_hunt(client: TestClient) -> tuple[str, dict, dict[str, str]]:
    seeker = _auth(client, "QrSeeker")
    hider = _auth(client, "QrHider")
    headers = _hdr(seeker["access_token"])
    arena = client.post("/v1/arenas", json=arena_to_dict(square()), headers=headers)
    assert arena.status_code == 200, arena.text
    game = client.post(
        "/v1/games",
        json={
            "arena_id": arena.json()["id"],
            "preset_id": "classic",
            "overrides": {"head_start": {"enabled": False}, "signal_loss": {"enabled": False}},
        },
        headers=headers,
    )
    assert game.status_code == 200, game.text
    gid = game.json()["id"]
    code = game.json()["join_code"]
    client.post("/v1/games/join", json={"join_code": code}, headers=_hdr(hider["access_token"]))
    view = client.get(f"/v1/games/{gid}", headers=headers).json()
    ids = {p["display_name"]: p["player_id"] for p in view["players"]}
    roles = client.post(
        f"/v1/games/{gid}/roles",
        json={
            "mode": "manual",
            "assignments": {ids["QrSeeker"]: "seeker", ids["QrHider"]: "hider"},
        },
        headers=headers,
    )
    assert roles.status_code == 200, roles.text
    client.post(f"/v1/games/{gid}/start", headers=headers)
    return gid, seeker, ids


def test_incognito_pulse_tags_in_range_hider(client: TestClient) -> None:
    gid, seeker, _code, _hider, ids = _start_incognito_hunt(client)
    headers = _hdr(seeker["access_token"])
    manager = client.app.state.manager
    session = manager.get(UUID(gid))
    assert session is not None
    _put(session, ids["Seeker"], meters(100, 100))
    _put(session, ids["Hider"], meters(100, 102))

    tagged = client.post(
        f"/v1/games/{gid}/tags/pulse",
        json={"candidates": [{"player_id": ids["Hider"], "range_m": 1.5}]},
        headers=headers,
    )
    assert tagged.status_code == 200, tagged.text
    players = {p["player_id"]: p for p in tagged.json()["players"]}
    assert players[ids["Hider"]]["status"] == "eliminated"


def test_classic_rejects_pulse_route(client: TestClient) -> None:
    gid, seeker, ids = _start_classic_hunt(client)
    headers = _hdr(seeker["access_token"])
    manager = client.app.state.manager
    session = manager.get(UUID(gid))
    assert session is not None
    _put(session, ids["QrSeeker"], meters(100, 100))
    _put(session, ids["QrHider"], meters(100, 102))

    denied = client.post(
        f"/v1/games/{gid}/tags/pulse",
        json={"candidates": [{"player_id": ids["QrHider"], "range_m": 1.0}]},
        headers=headers,
    )
    assert 400 <= denied.status_code < 500, denied.text
    view = client.get(f"/v1/games/{gid}", headers=headers).json()
    players = {p["player_id"]: p for p in view["players"]}
    assert players[ids["QrHider"]]["status"] == "active"


def test_incognito_pulse_miss_does_not_tag(client: TestClient) -> None:
    gid, seeker, _code, _hider, ids = _start_incognito_hunt(client)
    headers = _hdr(seeker["access_token"])
    manager = client.app.state.manager
    session = manager.get(UUID(gid))
    assert session is not None
    _put(session, ids["Seeker"], meters(100, 100))
    _put(session, ids["Hider"], meters(100, 102))

    empty = client.post(
        f"/v1/games/{gid}/tags/pulse",
        json={"candidates": []},
        headers=headers,
    )
    assert empty.status_code == 409
    assert empty.json()["error"]["code"] == "NEEDS_TARGET"

    out_of_range = client.post(
        f"/v1/games/{gid}/tags/pulse",
        json={"candidates": [{"player_id": ids["Hider"], "range_m": 9.0}]},
        headers=headers,
    )
    assert out_of_range.status_code == 409
    assert out_of_range.json()["error"]["code"] == "NEEDS_TARGET"

    view = client.get(f"/v1/games/{gid}", headers=headers).json()
    players = {p["player_id"]: p for p in view["players"]}
    assert players[ids["Hider"]]["status"] == "active"


def test_incognito_cone_pulse_heading_includes_and_excludes(client: TestClient) -> None:
    gid, seeker, _code, _hider, ids = _start_incognito_hunt(
        client,
        tag_policy_overrides={"volume": "cone", "cone_half_angle_deg": 30},
    )
    headers = _hdr(seeker["access_token"])
    manager = client.app.state.manager
    session = manager.get(UUID(gid))
    assert session is not None
    _put(session, ids["Seeker"], meters(100, 100))
    _put(session, ids["Hider"], meters(130, 100))

    off_axis = client.post(
        f"/v1/games/{gid}/tags/pulse",
        json={
            "candidates": [{"player_id": ids["Hider"], "range_m": 1.0}],
            "heading_deg": 0,
        },
        headers=headers,
    )
    assert off_axis.status_code == 409
    assert off_axis.json()["error"]["code"] == "NEEDS_TARGET"

    on_axis = client.post(
        f"/v1/games/{gid}/tags/pulse",
        json={
            "candidates": [{"player_id": ids["Hider"], "range_m": 1.0}],
            "heading_deg": 90,
        },
        headers=headers,
    )
    assert on_axis.status_code == 200, on_axis.text
    players = {p["player_id"]: p for p in on_axis.json()["players"]}
    assert players[ids["Hider"]]["status"] == "eliminated"


def test_classic_qr_still_tags(client: TestClient) -> None:
    gid, seeker, ids = _start_classic_hunt(client)
    headers = _hdr(seeker["access_token"])
    manager = client.app.state.manager
    session = manager.get(UUID(gid))
    assert session is not None
    _put(session, ids["QrSeeker"], meters(100, 100))
    _put(session, ids["QrHider"], meters(100, 102))

    token = make_qr_token(
        game_id=session.state.game_id,
        hider_id=UUID(ids["QrHider"]),
        expires_at=session.clock.now() + timedelta(seconds=30),
        key=session.qr_signing_key,
    )
    tagged = client.post(
        f"/v1/games/{gid}/tags/qr",
        json={"token": token},
        headers=headers,
    )
    assert tagged.status_code == 200, tagged.text
    players = {p["player_id"]: p for p in tagged.json()["players"]}
    assert players[ids["QrHider"]]["status"] == "eliminated"