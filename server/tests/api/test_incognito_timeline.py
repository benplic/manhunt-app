"""GET /events applies Incognito pulse tag anonymity per viewer."""

from uuid import UUID

from fastapi.testclient import TestClient

from tests.api.test_pulse_tag import _hdr, _put
from tests.engine.helpers import meters


def test_incognito_timeline_hides_tag_names_from_bystander(client: TestClient) -> None:
    """Three-player hunt: the third hider's timeline must not name the tag."""
    seeker_auth = __import__(
        "tests.api.test_pulse_tag", fromlist=["_auth"]
    )._auth(client, "Seeker")
    hider_a = __import__("tests.api.test_pulse_tag", fromlist=["_auth"])._auth(client, "Tagged")
    hider_b = __import__("tests.api.test_pulse_tag", fromlist=["_auth"])._auth(client, "Bystander")
    headers = _hdr(seeker_auth["access_token"])
    arena = client.post(
        "/v1/arenas",
        json=__import__(
            "app.engine.arena", fromlist=["arena_to_dict"]
        ).arena_to_dict(__import__("tests.engine.helpers", fromlist=["square"]).square()),
        headers=headers,
    )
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
    code = game.json()["join_code"]
    client.post("/v1/games/join", json={"join_code": code}, headers=_hdr(hider_a["access_token"]))
    client.post("/v1/games/join", json={"join_code": code}, headers=_hdr(hider_b["access_token"]))
    view = client.get(f"/v1/games/{gid}", headers=headers).json()
    ids = {p["display_name"]: p["player_id"] for p in view["players"]}
    client.post(
        f"/v1/games/{gid}/roles",
        json={
            "mode": "manual",
            "assignments": {
                ids["Seeker"]: "seeker",
                ids["Tagged"]: "hider",
                ids["Bystander"]: "hider",
            },
        },
        headers=headers,
    )
    client.post(f"/v1/games/{gid}/start", headers=headers)

    session = client.app.state.manager.get(UUID(gid))
    assert session is not None
    session.set_uwb_token(UUID(ids["Seeker"]), "seeker-uwb-token-01")
    session.set_uwb_token(UUID(ids["Tagged"]), "hider-uwb-token-01")
    session.set_uwb_token(UUID(ids["Bystander"]), "hider-uwb-token-02")
    _put(session, ids["Seeker"], meters(100, 100))
    _put(session, ids["Tagged"], meters(100, 101))
    _put(session, ids["Bystander"], meters(100, 120))

    pulse = client.post(
        f"/v1/games/{gid}/tags/pulse",
        json={
            "candidates": [{"player_id": ids["Tagged"], "range_m": 1.5}],
        },
        headers=headers,
    )
    assert pulse.status_code == 200, pulse.text

    bystander_timeline = client.get(
        f"/v1/games/{gid}/events",
        headers=_hdr(hider_b["access_token"]),
    ).json()["events"]
    tag_row = next(e for e in bystander_timeline if e["type"] == "tag")
    assert tag_row["payload"]["text"] == "A tag happened nearby."
    assert tag_row["payload"].get("subject_name") is None
    assert "Tagged" not in tag_row["payload"]["text"]
    assert "Seeker" not in tag_row["payload"]["text"]

    seeker_timeline = client.get(
        f"/v1/games/{gid}/events",
        headers=headers,
    ).json()["events"]
    seeker_tag = next(e for e in seeker_timeline if e["type"] == "tag")
    assert "tagged" in seeker_tag["payload"]["text"].lower()