"""Incognito Walkie-Talkie: teams-only mutual unlock for name + location."""

from datetime import UTC, datetime
from uuid import uuid4

import pytest

from app.engine.clock import FakeClock
from app.engine.session import GameSession
from app.engine.views import build_view
from app.errors import ErrorCode, GameRuleError
from app.presets.incognito import INCOGNITO_MODULES, incognito_preset
from tests.engine.helpers import run_for, square
from tests.engine.test_pulse_tag import _incognito_hunt, _place


def _incognito_hunt_blind(*hider_names: str) -> tuple[GameSession, FakeClock, object, list]:
    clock = FakeClock(datetime(2023, 11, 14, 12, 0, tzinfo=UTC))
    preset = incognito_preset(
        {
            "blind_lobby": {"enabled": True},
            "head_start": {"enabled": True, "duration": 1},
            "signal_loss": {"enabled": False},
            "reveal_fuzzy": {"interval": 6000},
        }
    )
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
    session.add_player(seeker, "Jordan", is_host=False)
    session.set_role(seeker, "seeker")
    hiders = []
    for index, name in enumerate(hider_names):
        hider = uuid4()
        session.add_player(hider, name, is_host=index == 0)
        session.set_role(hider, "hider")
        hiders.append(hider)
    session.start()
    run_for(session, clock, 1)
    return session, clock, seeker, hiders


def test_incognito_preset_enables_walkie_cheap() -> None:
    pu = INCOGNITO_MODULES["power_ups"]
    assert pu["walkie_enabled"] is True
    assert pu["walkie_cost"] <= 20


def test_walkie_mutual_unlock_shares_name_and_location() -> None:
    session, clock, seeker, (hider,) = _incognito_hunt_blind("Riley")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 100.02)
    for pid in (seeker, hider):
        session.state.players[pid].points = 200

    session.purchase(seeker, "walkie")
    session.purchase(hider, "walkie", target_player_id=seeker)

    seeker_view = build_view(session, seeker)
    hider_view = build_view(session, hider)
    hider_row = next(p for p in seeker_view["players"] if p["player_id"] == str(hider))
    seeker_row = next(p for p in hider_view["players"] if p["player_id"] == str(seeker))
    assert hider_row["display_name"] == "Riley"
    assert seeker_row["display_name"] == "Jordan"
    assert hider_row["location"] is not None
    assert hider_row["location"]["kind"] == "exact"
    assert seeker_row["location"] is not None


def test_walkie_refused_on_ffa_and_assigned() -> None:
    for structure in ("ffa", "assigned_targets"):
        session, clock, seeker, (hider,) = _incognito_hunt("Riley")
        modules = dict(session.state.preset["modules"])
        modules["roles"] = {**modules["roles"], "hunt_structure": structure}
        session.state.preset = {**session.state.preset, "modules": modules}
        _place(session, clock, seeker, 100, 100)
        _place(session, clock, hider, 100, 100.02)
        session.state.players[seeker].points = 200
        with pytest.raises(GameRuleError) as exc:
            session.purchase(seeker, "walkie")
        assert exc.value.code == ErrorCode.WRONG_PHASE


def test_walkie_second_activate_requires_near_armed_partner() -> None:
    session, clock, seeker, (hider,) = _incognito_hunt("Riley")
    session.state.players[seeker].points = 200
    session.state.players[hider].points = 200
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 140)

    session.purchase(seeker, "walkie")
    with pytest.raises(GameRuleError) as exc:
        session.purchase(hider, "walkie", target_player_id=seeker)
    assert exc.value.code == ErrorCode.NOT_IN_RANGE