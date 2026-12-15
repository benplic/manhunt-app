"""Full-match simulation tests for PARK42 (Classic) and MERC42 (Incognito) demo lobbies."""

from uuid import UUID, uuid4

from fastapi.testclient import TestClient


def test_full_demo_game_plays_through_head_start_reveal_and_bot_tags(
    client: TestClient,
) -> None:
    auth = client.post(
        "/v1/auth/dev",
        json={"display_name": "Casey", "installation_id": str(uuid4()), "age": 18},
    ).json()
    headers = {"Authorization": f"Bearer {auth['access_token']}"}

    joined = client.post("/v1/games/join", headers=headers, json={"join_code": "PARK42"})
    assert joined.status_code == 200
    gid = joined.json()["id"]

    # PARK42 draws one seeker. A bot has to be that seeker, or the host
    # stands still and the hiders are never tagged. Keep one bot hider too.
    host_id = auth["user"]["id"]
    view = client.get(f"/v1/games/{gid}", headers=headers).json()
    assert view["phase"] == "lobby"
    client.post(
        f"/v1/games/{gid}/demo",
        headers=headers,
        json={"action": "switch_team", "role": "seeker"},
    )
    view = client.get(f"/v1/games/{gid}", headers=headers).json()
    bots = [p for p in view["players"] if p["player_id"] != host_id]
    assignments: dict[str, str] = {}
    if not any(p["role"] == "seeker" for p in bots):
        assignments[bots[0]["player_id"]] = "seeker"
    if not any(p["role"] == "hider" for p in bots) and len(bots) > 1:
        hider_bot = bots[1] if bots[0]["player_id"] in assignments else bots[0]
        assignments[hider_bot["player_id"]] = "hider"
    if assignments:
        assigned = client.post(
            f"/v1/games/{gid}/roles",
            headers=headers,
            json={"mode": "manual", "assignments": assignments},
        )
        assert assigned.status_code == 200

    client.post(f"/v1/games/{gid}/demo", headers=headers, json={"action": "end_phase"})
    client.post(f"/v1/games/{gid}/demo", headers=headers, json={"action": "set_speed", "speed": 5})

    manager = client.app.state.manager
    session = manager.get(UUID(gid))
    assert session is not None
    assert session.state.phase == "head_start"

    saw_reveal = False
    for _ in range(120):
        manager.tick_all()
        if session.state.reveals:
            saw_reveal = True
        if session.state.phase == "ended":
            break

    assert saw_reveal is True
    assert session.state.phase == "ended"
    assert session.state.result is not None
    assert session.state.result.winner == "seekers"
    assert any(e.type == "tag" for e in session.state.event_log)
    assert not any(item["kind"] == "location" for item in session.state.inputs)


def test_demo_game_exercises_zone_shrink_and_safe_zone_with_human_hider(
    client: TestClient,
) -> None:
    auth = client.post(
        "/v1/auth/dev",
        json={"display_name": "Casey", "installation_id": str(uuid4()), "age": 18},
    ).json()
    headers = {"Authorization": f"Bearer {auth['access_token']}"}
    joined = client.post("/v1/games/join", headers=headers, json={"join_code": "PARK42"})
    gid = joined.json()["id"]

    # Host plays as hider. PARK42 draws one seeker, so the host may be that
    # seeker. Keep a bot on seeker or start() refuses the lobby.
    client.post(
        f"/v1/games/{gid}/demo",
        headers=headers,
        json={"action": "switch_team", "role": "hider"},
    )
    host_id = auth["user"]["id"]
    view = client.get(f"/v1/games/{gid}", headers=headers).json()
    if not any(p["role"] == "seeker" for p in view["players"]):
        bot_id = next(p["player_id"] for p in view["players"] if p["player_id"] != host_id)
        assigned = client.post(
            f"/v1/games/{gid}/roles",
            headers=headers,
            json={"mode": "manual", "assignments": {bot_id: "seeker", host_id: "hider"}},
        )
        assert assigned.status_code == 200

    started = client.post(f"/v1/games/{gid}/demo", headers=headers, json={"action": "end_phase"})
    assert started.status_code == 200
    assert started.json()["phase"] == "head_start"
    active_response = client.post(
        f"/v1/games/{gid}/demo",
        headers=headers,
        json={"action": "end_phase"},
    )
    assert active_response.status_code == 200
    active = active_response.json()
    assert active["phase"] == "active"

    # Walk host toward North Pavilion safe zone and skip 70s so zone_shrink fires.
    client.post(
        f"/v1/games/{gid}/demo",
        headers=headers,
        json={"action": "move_me", "lat": 40.66228, "lon": -73.96930},
    )
    before_r = active["timers"]["zone"]["radius_m"]
    skipped = client.post(
        f"/v1/games/{gid}/demo",
        headers=headers,
        json={"action": "skip", "seconds": 70},
    )
    assert skipped.status_code == 200
    body = skipped.json()
    assert body["timers"]["zone"]["radius_m"] < before_r


def test_merc42_incognito_demo_ticks_through_to_seeker_win(client: TestClient) -> None:
    auth = client.post(
        "/v1/auth/dev",
        json={"display_name": "Casey", "installation_id": str(uuid4()), "age": 18},
    ).json()
    headers = {"Authorization": f"Bearer {auth['access_token']}"}

    joined = client.post("/v1/games/join", headers=headers, json={"join_code": "MERC42"})
    assert joined.status_code == 200
    gid = joined.json()["id"]

    host_id = UUID(auth["user"]["id"])
    manager = client.app.state.manager
    session = manager.get(UUID(gid))
    assert session is not None
    assert session.state.preset["id"] == "incognito"

    # Incognito hides other players' roles in the HTTP view; use session state.
    bots = [pid for pid in session.state.players if pid != host_id]
    has_seeker = any(session.state.players[pid].role == "seeker" for pid in bots)
    has_hider = any(session.state.players[pid].role == "hider" for pid in bots)
    assignments: dict[str, str] = {}
    if not has_seeker and bots:
        assignments[str(bots[0])] = "seeker"
    if not has_hider and len(bots) > 1:
        hider_bot = bots[1] if str(bots[0]) in assignments else bots[0]
        assignments[str(hider_bot)] = "hider"
    if assignments:
        assigned = client.post(
            f"/v1/games/{gid}/roles",
            headers=headers,
            json={"mode": "manual", "assignments": assignments},
        )
        assert assigned.status_code == 200

    client.post(f"/v1/games/{gid}/demo", headers=headers, json={"action": "end_phase"})
    client.post(f"/v1/games/{gid}/demo", headers=headers, json={"action": "set_speed", "speed": 5})

    assert session.state.phase == "head_start"

    for _ in range(120):
        manager.tick_all()
        if session.state.phase == "ended":
            break

    assert session.state.phase == "ended"
    assert session.state.result is not None
    assert session.state.result.winner == "seekers"
    assert any(e.type == "tag" for e in session.state.event_log)
