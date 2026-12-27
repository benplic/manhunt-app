"""Incognito Assigned Targets: ring at start, pulse current target only, inherit on tag."""

from datetime import UTC, datetime
from uuid import UUID, uuid4

import pytest

from app.engine.clock import FakeClock
from app.engine.session import GameSession
from app.engine.views import build_view
from app.errors import ErrorCode, GameRuleError
from app.presets.incognito import incognito_preset
from tests.engine.helpers import run_for, square
from tests.engine.test_pulse_tag import _place


def _assigned_hunt(
    *hunter_names: str,
    seed: int = 1,
) -> tuple[GameSession, FakeClock, list[UUID]]:
    clock = FakeClock(datetime(2023, 11, 14, 12, 0, tzinfo=UTC))
    preset = incognito_preset(
        {
            "head_start": {"enabled": True, "duration": 1},
            "signal_loss": {"enabled": False},
            "reveal_fuzzy": {"interval": 6000},
            "roles": {"hunt_structure": "assigned_targets"},
            "tag_policy": {"friendly_fire": False},
        },
    )
    session = GameSession(
        game_id=uuid4(),
        arena=square(),
        preset=preset,
        clock=clock,
        seed=seed,
        join_code="PARK42",
        qr_signing_key="test-qr-key",
    )
    hunters: list[UUID] = []
    for index, name in enumerate(hunter_names):
        pid = uuid4()
        session.add_player(pid, name, is_host=index == 0)
        session.set_role(pid, "seeker")
        hunters.append(pid)
    bench = uuid4()
    session.add_player(bench, "Bench", is_host=False)
    session.set_role(bench, "hider")
    session.start()
    run_for(session, clock, 1)
    assert session.state.phase == "active"
    from tests.engine.test_pulse_tag import _arm_uwb

    _arm_uwb(session)
    return session, clock, hunters


def _assert_single_ring(players: dict[UUID, object]) -> None:
    ids = list(players.keys())
    assert len(ids) >= 2
    by_target: dict[UUID, int] = {}
    for pid in ids:
        target = getattr(players[pid], "current_target_id")
        assert target is not None
        assert target != pid
        assert target in players
        by_target[target] = by_target.get(target, 0) + 1
    assert set(by_target.keys()) == set(ids)
    assert all(count == 1 for count in by_target.values())


def test_assigned_targets_ring_at_start() -> None:
    session, _clock, _hunters = _assigned_hunt("A", "B", "C")
    _assert_single_ring(session.state.players)


def test_view_exposes_current_target_on_you() -> None:
    session, _clock, hunters = _assigned_hunt("A", "B", "C")
    viewer = hunters[0]
    target_id = session.state.players[viewer].current_target_id
    assert target_id is not None
    view = build_view(session, viewer)
    assert view["you"]["current_target_id"] == str(target_id)


def test_pulse_tags_only_current_target_eliminates() -> None:
    session, clock, (tagger, _other, target) = _assigned_hunt("A", "B", "C")
    session.state.players[tagger].current_target_id = target
    _place(session, clock, tagger, 0, 0)
    _place(session, clock, target, 1, 0)

    session.claim_pulse(tagger, [(target, 1.0)])

    assert session.state.players[target].status == "eliminated"


def test_tagger_inherits_victim_target() -> None:
    session, clock, (a, b, c) = _assigned_hunt("A", "B", "C")
    # Force a simple chain A → B → C → A for the assertion.
    session.state.players[a].current_target_id = b
    session.state.players[b].current_target_id = c
    session.state.players[c].current_target_id = a
    _place(session, clock, a, 0, 0)
    _place(session, clock, b, 1, 0)

    session.claim_pulse(a, [(b, 1.0)])

    assert session.state.players[b].status == "eliminated"
    assert session.state.players[a].current_target_id == c


def test_wrong_player_in_volume_needs_target() -> None:
    session, clock, (tagger, decoy, target) = _assigned_hunt("A", "B", "C")
    session.state.players[tagger].current_target_id = target
    _place(session, clock, tagger, 0, 0)
    _place(session, clock, decoy, 1, 0)
    _place(session, clock, target, 50, 50)

    with pytest.raises(GameRuleError) as exc:
        session.claim_pulse(tagger, [(decoy, 0.5)])
    assert exc.value.code == ErrorCode.NEEDS_TARGET


def test_ring_inherits_progress_to_next_victim() -> None:
    session, clock, (a, b, c) = _assigned_hunt("A", "B", "C")
    session.state.players[a].current_target_id = b
    session.state.players[b].current_target_id = c
    session.state.players[c].current_target_id = a
    _place(session, clock, a, 0, 0)
    _place(session, clock, b, 1, 0)
    session.claim_pulse(a, [(b, 1.0)])
    assert session.state.players[a].current_target_id == c
    _place(session, clock, c, 2, 0)
    session.claim_pulse(a, [(c, 1.0)])
    assert session.state.players[c].status == "eliminated"