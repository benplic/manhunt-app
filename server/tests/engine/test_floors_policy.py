"""Wrong-floor policy mirrors out-of-bounds when floors.enforced is true."""

from __future__ import annotations

from app.engine.arena import ArenaFloor
from app.engine.views import build_view
from tests.engine.helpers import meters, reading, run_for, square, two_player_hunt


def _two_floor_arena():
    arena = square()
    arena.floors = [
        ArenaFloor(id="L1", name="Level 1"),
        ArenaFloor(id="L2", name="Level 2"),
    ]
    arena.default_floor_id = "L1"
    return arena


def _floor_overrides(**floors: object) -> dict:
    return {
        "zone_policy": {"enabled": False},
        "floors": {"enforced": True, "wrong_floor_countdown": 3, **floors},
    }


def test_enforced_off_ignores_missing_floor() -> None:
    session, clock, hider, _seeker = two_player_hunt(
        overrides={
            "zone_policy": {"enabled": False},
            "floors": {"enforced": False},
        }
    )
    session.state.arena = _two_floor_arena()
    session.record_location(
        hider,
        reading(meters(100, 100), clock),
        floor_id="L9",
        apply_floor_id=True,
    )
    run_for(session, clock, 20)
    assert session.state.players[hider].floor_phase == "inside"
    assert not any(e.type == "wrong_floor" for e in session.drain_events())


def test_enforced_on_warns_then_auto_tags_hider() -> None:
    session, clock, hider, _seeker = two_player_hunt(overrides=_floor_overrides())
    session.state.arena = _two_floor_arena()
    session.record_location(
        hider,
        reading(meters(100, 100), clock),
        floor_id="L9",
        apply_floor_id=True,
    )
    run_for(session, clock, 1)
    assert session.state.players[hider].floor_phase == "warning"
    run_for(session, clock, 1)
    assert session.state.players[hider].floor_phase == "countdown"
    assert session.state.players[hider].floor_remaining_s == 3
    run_for(session, clock, 3)
    assert session.state.players[hider].status == "eliminated"
    events = session.drain_events()
    event = next(e for e in events if e.type == "wrong_floor")
    assert "wrong floor" in event.text.lower()
    assert event.payload["announcement"] == "player_tagged_wrong_floor"
    assert event.payload["subject_name"] == "Riley"


def test_enforced_on_seeker_gets_wrong_floor_reveal() -> None:
    session, clock, hider, seeker = two_player_hunt(
        overrides=_floor_overrides(wrong_floor_countdown=15)
    )
    session.state.arena = _two_floor_arena()
    session.record_location(
        hider,
        reading(meters(100, 100), clock),
        floor_id="L1",
        apply_floor_id=True,
    )
    session.record_location(
        seeker,
        reading(meters(100, 100), clock),
        floor_id="L9",
        apply_floor_id=True,
    )
    run_for(session, clock, 1)
    assert session.state.players[seeker].wrong_floor_revealed is True
    hider_view = build_view(session, hider)
    pin = next(p for p in hider_view["players"] if p["player_id"] == str(seeker))
    assert pin["location"] is not None
    assert pin["location"]["kind"] == "exact"
    session.record_location(
        seeker,
        reading(meters(100, 100), clock),
        floor_id="L2",
        apply_floor_id=True,
    )
    run_for(session, clock, 1)
    assert session.state.players[seeker].wrong_floor_revealed is False
    hider_view = build_view(session, hider)
    pin = next(p for p in hider_view["players"] if p["player_id"] == str(seeker))
    assert pin["location"] is None


def test_head_start_wrong_floor_warns_only() -> None:
    session, clock, hider, seeker = two_player_hunt(
        overrides={
            "head_start": {"enabled": True, "duration": 30},
            "zone_policy": {"enabled": False},
            "floors": {"enforced": True, "wrong_floor_countdown": 3},
            "win": {"condition": "either"},
        }
    )
    session.state.arena = _two_floor_arena()
    assert session.state.phase == "head_start"
    session.record_location(
        hider,
        reading(meters(100, 100), clock),
        floor_id="L9",
        apply_floor_id=True,
    )
    session.record_location(
        seeker,
        reading(meters(100, 100), clock),
        floor_id="L9",
        apply_floor_id=True,
    )
    run_for(session, clock, 10)
    assert session.state.phase == "head_start"
    assert session.state.players[hider].status == "active"
    assert session.state.players[hider].floor_phase == "warning"
    assert session.state.players[seeker].wrong_floor_revealed is True


def test_hider_forced_reveal_penalty_reveals_instead_of_eliminating() -> None:
    session, clock, hider, seeker = two_player_hunt(
        overrides=_floor_overrides(hider_penalty="forced_reveal", wrong_floor_countdown=3)
    )
    session.state.arena = _two_floor_arena()
    session.record_location(
        hider,
        reading(meters(100, 100), clock),
        floor_id="L9",
        apply_floor_id=True,
    )
    run_for(session, clock, 6)
    assert session.state.players[hider].status == "active"
    assert session.state.players[hider].wrong_floor_revealed is True
    assert not any(e.type == "wrong_floor" for e in session.drain_events())
    seeker_view = build_view(session, seeker)
    pin = next(p for p in seeker_view["players"] if p["player_id"] == str(hider))
    assert pin["location"] is not None
    assert pin["location"]["kind"] == "exact"


def test_returning_to_allowed_floor_clears_penalty_path() -> None:
    session, clock, hider, _seeker = two_player_hunt(overrides=_floor_overrides())
    session.state.arena = _two_floor_arena()
    session.record_location(
        hider,
        reading(meters(100, 100), clock),
        floor_id="L9",
        apply_floor_id=True,
    )
    run_for(session, clock, 2)
    assert session.state.players[hider].floor_phase == "countdown"
    session.record_location(
        hider,
        reading(meters(100, 100), clock),
        floor_id="L1",
        apply_floor_id=True,
    )
    run_for(session, clock, 1)
    assert session.state.players[hider].floor_phase == "inside"
    assert session.state.players[hider].floor_remaining_s is None
    assert session.state.players[hider].status == "active"