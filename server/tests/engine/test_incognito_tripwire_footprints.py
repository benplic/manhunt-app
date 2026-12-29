"""Incognito stealth kit: Tripwire bands and Footprint breadcrumbs."""

from datetime import UTC, datetime
from uuid import uuid4

import pytest

from app.engine.clock import FakeClock
from app.engine.session import GameSession
from app.engine.views import build_view
from app.errors import ErrorCode, GameRuleError
from app.presets.incognito import INCOGNITO_MODULES, incognito_preset
from tests.engine.helpers import meters, run_for, square
from tests.engine.test_pulse_tag import _incognito_hunt, _place


def test_incognito_preset_enables_tripwire_footprints_in_kit() -> None:
    pu = INCOGNITO_MODULES["power_ups"]
    assert pu["tripwire_enabled"] is True
    assert pu["footprints_enabled"] is True
    assert pu["scope_enabled"] is True
    assert "ghost_enabled" not in pu


def test_tripwire_private_anonymous_alert_on_seeker_cross() -> None:
    session, clock, seeker, (hider,) = _incognito_hunt("Riley")
    center = meters(100, 110)
    _place(session, clock, hider, 100, 100)
    session.state.players[hider].points = 500
    session.purchase(hider, "tripwire", lat=center.lat, lon=center.lon)

    _place(session, clock, seeker, 100, 95)
    assert build_view(session, hider)["you"].get("tripwire_alert") is None

    _place(session, clock, seeker, 100, 102)
    owner_view = build_view(session, hider)["you"]
    alert = owner_view.get("tripwire_alert")
    assert alert is not None and alert.get("anonymous") is True
    seeker_view = build_view(session, seeker)["you"]
    assert seeker_view.get("tripwire_alert") is None


def test_tripwire_caps_active_wires_per_owner() -> None:
    session, clock, _seeker, (hider,) = _incognito_hunt("Riley")
    _place(session, clock, hider, 100, 100)
    session.state.players[hider].points = 500
    max_wires = int(INCOGNITO_MODULES["power_ups"]["tripwire_max_active"])
    for offset in range(max_wires):
        point = meters(100 + offset, 110)
        session.purchase(hider, "tripwire", lat=point.lat, lon=point.lon)
        session.state.players[hider].cooldowns["tripwire"] = session.state.game_elapsed_s
    with pytest.raises(GameRuleError) as exc:
        point = meters(130, 110)
        session.purchase(hider, "tripwire", lat=point.lat, lon=point.lon)
    assert exc.value.code == ErrorCode.VALIDATION_FAILED


def test_tripwire_despawns_when_owner_leaves_bounds() -> None:
    preset = incognito_preset(
        {
            "zone_policy": {"oob_countdown": 1},
            "head_start": {"enabled": True, "duration": 1},
            "signal_loss": {"enabled": False},
        }
    )
    clock = FakeClock(datetime(2023, 11, 14, 12, 0, tzinfo=UTC))
    session = GameSession(
        game_id=uuid4(),
        arena=square(),
        preset=preset,
        clock=clock,
        seed=1,
        join_code="PARK42",
        qr_signing_key="test-qr-key",
    )
    seeker = uuid4()
    hider = uuid4()
    session.add_player(seeker, "Jordan", False)
    session.add_player(hider, "Riley", True)
    session.set_role(seeker, "seeker")
    session.set_role(hider, "hider")
    session.start()
    run_for(session, clock, 1)
    _place(session, clock, hider, 100, 100)
    session.state.players[hider].points = 500
    center = meters(100, 110)
    session.purchase(hider, "tripwire", lat=center.lat, lon=center.lon)
    assert len(session.state.tripwires) == 1
    _place(session, clock, hider, 500, 500)
    run_for(session, clock, 2)
    assert session.state.tripwires == []


def test_footprints_named_target_breadcrumbs_in_view() -> None:
    session, clock, seeker, (hider,) = _incognito_hunt("Riley")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 110)
    session.state.players[seeker].points = 500
    session.purchase(seeker, "footprints", target_player_id=hider)
    _place(session, clock, hider, 100, 111)
    _place(session, clock, hider, 100, 112, accuracy=80)
    view = build_view(session, seeker)
    trail = view["you"].get("footprints")
    assert trail is not None
    assert trail["target_name"] == "Riley"
    assert len(trail["points"]) >= 2
    assert build_view(session, hider)["you"].get("footprints") is None


def test_footprints_blind_lobby_picks_nearest_unknown() -> None:
    preset = incognito_preset(
        {
            "blind_lobby": {"enabled": True},
            "head_start": {"enabled": True, "duration": 1},
            "signal_loss": {"enabled": False},
        }
    )
    clock = FakeClock(datetime(2023, 11, 14, 12, 0, tzinfo=UTC))
    session = GameSession(
        game_id=uuid4(),
        arena=square(),
        preset=preset,
        clock=clock,
        seed=1,
        join_code="PARK42",
        qr_signing_key="test-qr-key",
    )
    seeker = uuid4()
    near = uuid4()
    far = uuid4()
    session.add_player(seeker, "Jordan", False)
    session.add_player(near, "Near", False)
    session.add_player(far, "Far", True)
    session.set_role(seeker, "seeker")
    session.set_role(near, "hider")
    session.set_role(far, "hider")
    session.start()
    run_for(session, clock, 1)
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, near, 100, 101)
    _place(session, clock, far, 100, 140)
    session.state.players[seeker].points = 500
    session.purchase(seeker, "footprints")
    assert session.state.footprint_trails[0].target_id == near


def test_footprints_clear_when_target_signal_lost() -> None:
    preset = incognito_preset(
        {
            "signal_loss": {"enabled": True, "silence": 5},
            "head_start": {"enabled": True, "duration": 1},
        }
    )
    clock = FakeClock(datetime(2023, 11, 14, 12, 0, tzinfo=UTC))
    session = GameSession(
        game_id=uuid4(),
        arena=square(),
        preset=preset,
        clock=clock,
        seed=1,
        join_code="PARK42",
        qr_signing_key="test-qr-key",
    )
    seeker = uuid4()
    hider = uuid4()
    session.add_player(seeker, "Jordan", False)
    session.add_player(hider, "Riley", True)
    session.set_role(seeker, "seeker")
    session.set_role(hider, "hider")
    session.start()
    run_for(session, clock, 1)
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 110)
    session.state.players[seeker].points = 500
    session.purchase(seeker, "footprints", target_player_id=hider)
    clock.advance(6)
    session.tick()
    assert session.state.players[hider].status == "signal_lost"
    assert session.state.footprint_trails == []
    assert build_view(session, seeker)["you"].get("footprints") is None