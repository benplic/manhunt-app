"""Incognito FFA hunt structure: pulse tags any other active player; eliminate only."""

from datetime import UTC, datetime
from uuid import UUID, uuid4

import pytest

from app.engine.clock import FakeClock
from app.engine.session import GameSession
from app.errors import ErrorCode, GameRuleError
from app.presets.incognito import incognito_preset
from tests.engine.helpers import run_for, square
from tests.engine.test_pulse_tag import _place


def _ffa_hunt(
    *other_names: str,
    tag_result: str = "eliminate",
) -> tuple[GameSession, FakeClock, UUID, list[UUID]]:
    clock = FakeClock(datetime(2023, 11, 14, 12, 0, tzinfo=UTC))
    preset = incognito_preset(
        {
            "head_start": {"enabled": True, "duration": 1},
            "signal_loss": {"enabled": False},
            "reveal_fuzzy": {"interval": 6000},
            "roles": {"hunt_structure": "ffa"},
            "tag_policy": {"result": tag_result, "friendly_fire": False},
        },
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
    tagger = uuid4()
    session.add_player(tagger, "Jordan", is_host=False)
    session.set_role(tagger, "seeker")
    others: list[UUID] = []
    for index, name in enumerate(other_names):
        pid = uuid4()
        session.add_player(pid, name, is_host=index == 0)
        # Same-role seeker in bubble: teams mode would ignore them.
        session.set_role(pid, "seeker")
        others.append(pid)
    # Start still requires both roles on the roster; keep a hider off the pulse list.
    bench = uuid4()
    session.add_player(bench, "Bench", is_host=False)
    session.set_role(bench, "hider")
    session.start()
    run_for(session, clock, 1)
    assert session.state.phase == "active"
    from tests.engine.test_pulse_tag import _arm_uwb

    _arm_uwb(session)
    return session, clock, tagger, others


def test_ffa_pulse_tags_other_active_player() -> None:
    session, clock, tagger, (target,) = _ffa_hunt("Riley")
    _place(session, clock, tagger, 0, 0)
    _place(session, clock, target, 1, 0)

    session.claim_pulse(tagger, [(target, 1.5)])

    assert session.state.players[target].status == "eliminated"


def test_ffa_pulse_ignores_convert_setting() -> None:
    session, clock, tagger, (target,) = _ffa_hunt("Riley", tag_result="convert")
    _place(session, clock, tagger, 0, 0)
    _place(session, clock, target, 1, 0)

    session.claim_pulse(tagger, [(target, 1.0)])

    victim = session.state.players[target]
    assert victim.status == "eliminated"
    assert victim.converted_from_hider is False


def test_teams_pulse_still_blocks_teammate_without_friendly_fire() -> None:
    """Regression: teams hunt_structure keeps opposing-role-only default."""
    clock = FakeClock(datetime(2023, 11, 14, 12, 0, tzinfo=UTC))
    preset = incognito_preset(
        {
            "head_start": {"enabled": True, "duration": 1},
            "signal_loss": {"enabled": False},
            "roles": {"hunt_structure": "teams"},
            "tag_policy": {"friendly_fire": False},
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
    ally = uuid4()
    hider = uuid4()
    session.add_player(seeker, "Jordan", is_host=False)
    session.set_role(seeker, "seeker")
    session.add_player(ally, "Casey", is_host=True)
    session.set_role(ally, "seeker")
    session.add_player(hider, "Riley", is_host=False)
    session.set_role(hider, "hider")
    session.start()
    run_for(session, clock, 1)
    from tests.engine.test_pulse_tag import _arm_uwb

    _arm_uwb(session)
    _place(session, clock, seeker, 0, 0)
    _place(session, clock, ally, 1, 0)
    _place(session, clock, hider, 50, 50)

    with pytest.raises(GameRuleError) as exc:
        session.claim_pulse(seeker, [(ally, 0.5)])
    assert exc.value.code == ErrorCode.NEEDS_TARGET