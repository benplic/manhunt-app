"""Player floor_id from location updates and view exposure (Task 9)."""

from __future__ import annotations

from uuid import UUID, uuid4

import anyio
import json
from fastapi.testclient import TestClient

from app.engine.state import LocationReading
from app.engine.views import build_view
from tests.engine.helpers import meters, reading, two_player_hunt
from tests.sim.test_location_broadcast import _next, _started_two_player_game
from tests.engine.helpers import make_session, run_for


def test_record_location_sets_floor_id_when_provided() -> None:
    session, clock, hider, _seeker = two_player_hunt()
    pt = meters(40, 40)
    session.record_location(
        hider,
        reading(pt, clock),
        floor_id="L2",
        apply_floor_id=True,
        rel_alt_m=1.5,
        apply_rel_alt_m=True,
    )
    player = session.state.players[hider]
    assert player.floor_id == "L2"
    assert player.rel_alt_m == 1.5


def test_omitted_floor_id_leaves_previous_on_next_location() -> None:
    session, clock, hider, _seeker = two_player_hunt()
    pt = meters(40, 40)
    session.record_location(
        hider,
        reading(pt, clock),
        floor_id="L1",
        apply_floor_id=True,
    )
    clock.advance(1)
    session.record_location(hider, reading(meters(41, 40), clock))
    player = session.state.players[hider]
    assert player.floor_id == "L1"
    assert player.rel_alt_m is None


def test_build_view_exposes_you_floor_and_floor_id() -> None:
    session, clock, hider, seeker = two_player_hunt()
    session.record_location(
        hider,
        reading(meters(40, 40), clock),
        floor_id="L1",
        apply_floor_id=True,
    )
    session.state.players[hider].floor_phase = "warning"
    session.state.players[hider].floor_remaining_s = 8
    view = build_view(session, hider)
    assert view["you"]["floor_id"] == "L1"
    assert view["you"]["floor"] == {"phase": "warning", "remaining_s": 8}

    seeker_view = build_view(session, seeker)
    hider_row = next(p for p in seeker_view["players"] if p["player_id"] == str(hider))
    assert hider_row.get("floor_id") is None


def test_teammate_floor_id_when_location_visible() -> None:
    session, clock = make_session(
        overrides={"head_start": {"enabled": True, "duration": 1}, "signal_loss": {"silence": 60}}
    )
    hider_a = uuid4()
    hider_b = uuid4()
    seeker = uuid4()
    session.add_player(hider_a, "Riley", is_host=True)
    session.add_player(hider_b, "Sam", is_host=False)
    session.add_player(seeker, "Jordan", is_host=False)
    session.set_role(hider_a, "hider")
    session.set_role(hider_b, "hider")
    session.set_role(seeker, "seeker")
    session.start()
    run_for(session, clock, 1)
    for pid in (hider_a, hider_b):
        session.record_location(
            pid,
            reading(meters(40, 40), clock),
            floor_id="L2",
            apply_floor_id=True,
        )
    view = build_view(session, hider_a)
    row_b = next(p for p in view["players"] if p["player_id"] == str(hider_b))
    assert row_b["floor_id"] == "L2"
    assert row_b["location"] is not None


def test_ws_location_bad_floor_fields_ignore_gps_still_applies(client: TestClient) -> None:
    host, _guest, game_id = _started_two_player_game(client)
    player_id = UUID(host["user"]["id"])

    with client.websocket_connect(f"/v1/games/{game_id}/ws") as host_ws:
        host_ws.send_json({"type": "hello", "data": {"token": host["access_token"]}})
        assert _next(host_ws)["type"] == "welcome"
        assert _next(host_ws)["type"] == "view"

        clock = client.app.state.manager.clock
        clock.advance(1)
        host_ws.send_json(
            {
                "type": "location",
                "data": {
                    "lat": 40.6616,
                    "lon": -73.9688,
                    "accuracy_m": 5.0,
                    "floor_id": 123,
                    "rel_alt_m": "not-a-number",
                },
            }
        )

        async def pump() -> None:
            await anyio.sleep(0.05)

        host_ws.portal.call(pump)

        session = client.app.state.manager.sessions[UUID(game_id)]
        player = session.state.players[player_id]
        assert player.location is not None
        assert player.location.lat == 40.6616
        assert player.floor_id is None

        clock.advance(1)
        host_ws.send_json(
            {
                "type": "location",
                "data": {
                    "lat": 40.6620,
                    "lon": -73.9688,
                    "accuracy_m": 5.0,
                    "floor_id": "L3",
                },
            }
        )
        host_ws.portal.call(pump)
        assert session.state.players[player_id].floor_id == "L3"