"""Incognito FFA and Assigned Targets win rules."""

from datetime import UTC, datetime
from uuid import UUID, uuid4

from app.engine.clock import FakeClock
from app.engine.session import GameSession
from app.presets.incognito import incognito_preset
from tests.engine.helpers import run_for, square
from tests.engine.test_pulse_tag import _place


def _bench_eliminated(session: GameSession) -> None:
    for player in session.state.players.values():
        if player.role == "hider":
            player.status = "eliminated"
            player.eliminated_at_game_s = 0
            return


def _assigned_win_hunt(
    *names: str,
    time_limit_min: int = 30,
) -> tuple[GameSession, FakeClock, list[UUID]]:
    clock = FakeClock(datetime(2023, 11, 14, 12, 0, tzinfo=UTC))
    preset = incognito_preset(
        {
            "head_start": {"enabled": True, "duration": 1},
            "signal_loss": {"enabled": False},
            "reveal_fuzzy": {"interval": 6000},
            "roles": {"hunt_structure": "assigned_targets"},
            "win": {"time_limit": time_limit_min},
        },
    )
    session = GameSession(
        game_id=uuid4(),
        arena=square(),
        preset=preset,
        clock=clock,
        seed=2,
        join_code="PARK42",
        qr_signing_key="test-qr-key",
    )
    ids: list[UUID] = []
    for index, name in enumerate(names):
        pid = uuid4()
        session.add_player(pid, name, is_host=index == 0)
        session.set_role(pid, "seeker")
        ids.append(pid)
    bench = uuid4()
    session.add_player(bench, "Bench", is_host=False)
    session.set_role(bench, "hider")
    session.start()
    run_for(session, clock, 1)
    from tests.engine.test_pulse_tag import _arm_uwb

    _arm_uwb(session)
    _bench_eliminated(session)
    return session, clock, ids


def _ffa_win_hunt(
    *names: str,
    time_limit_min: int = 30,
    ffa_last_standing: bool = False,
) -> tuple[GameSession, FakeClock, list[UUID]]:
    clock = FakeClock(datetime(2023, 11, 14, 12, 0, tzinfo=UTC))
    preset = incognito_preset(
        {
            "head_start": {"enabled": True, "duration": 1},
            "signal_loss": {"enabled": False},
            "roles": {"hunt_structure": "ffa"},
            "win": {"time_limit": time_limit_min, "ffa_last_standing": ffa_last_standing},
        },
    )
    session = GameSession(
        game_id=uuid4(),
        arena=square(),
        preset=preset,
        clock=clock,
        seed=3,
        join_code="PARK42",
        qr_signing_key="test-qr-key",
    )
    ids: list[UUID] = []
    for index, name in enumerate(names):
        pid = uuid4()
        session.add_player(pid, name, is_host=index == 0)
        session.set_role(pid, "seeker")
        ids.append(pid)
    bench = uuid4()
    session.add_player(bench, "Bench", is_host=False)
    session.set_role(bench, "hider")
    session.start()
    run_for(session, clock, 1)
    from tests.engine.test_pulse_tag import _arm_uwb

    _arm_uwb(session)
    _bench_eliminated(session)
    return session, clock, ids


def test_assigned_targets_last_standing_ends_hunt() -> None:
    session, clock, (a, b, c) = _assigned_win_hunt("A", "B", "C")
    session.state.players[a].current_target_id = b
    session.state.players[b].current_target_id = c
    session.state.players[c].current_target_id = a
    _place(session, clock, a, 0, 0)
    _place(session, clock, b, 1, 0)
    session.claim_pulse(a, [(b, 1.0)])
    assert session.state.players[b].status == "eliminated"
    assert session.state.phase == "active"
    _place(session, clock, c, 2, 0)
    session.claim_pulse(a, [(c, 1.0)])
    assert session.state.phase == "ended"
    assert session.state.result is not None
    assert session.state.result.winner == str(a)


def test_assigned_targets_timeout_most_eliminations() -> None:
    session, clock, (a, b, c) = _assigned_win_hunt("A", "B", "C", time_limit_min=1)
    session.state.players[a].current_target_id = b
    session.state.players[b].current_target_id = c
    session.state.players[c].current_target_id = a
    _place(session, clock, a, 0, 0)
    _place(session, clock, b, 1, 0)
    session.claim_pulse(a, [(b, 1.0)])
    assert session.state.players[a].eliminations == 1
    session.state.time_limit_remaining_s = 0
    session.tick()
    assert session.state.phase == "ended"
    assert session.state.result is not None
    assert session.state.result.winner == str(a)


def test_assigned_targets_timeout_tiebreak_survival() -> None:
    session, clock, (a, b, c) = _assigned_win_hunt("A", "B", "C", time_limit_min=1)
    session.state.players[a].current_target_id = b
    session.state.players[b].current_target_id = c
    session.state.players[c].current_target_id = a
    run_for(session, clock, 10)
    _place(session, clock, a, 0, 0)
    _place(session, clock, b, 1, 0)
    session.claim_pulse(a, [(b, 1.0)])
    run_for(session, clock, 10)
    _place(session, clock, c, 2, 0)
    session.claim_pulse(c, [(a, 1.0)])
    assert session.state.players[a].status == "eliminated"
    assert session.state.players[a].eliminations == 1
    assert session.state.players[c].eliminations == 1
    assert session.state.players[c].status == "active"
    session.state.time_limit_remaining_s = 0
    session.tick()
    assert session.state.phase == "ended"
    assert session.state.result is not None
    assert session.state.result.winner == str(c)


def test_ffa_timeout_most_tags() -> None:
    session, clock, (a, b, c) = _ffa_win_hunt("A", "B", "C", time_limit_min=1)
    _place(session, clock, a, 0, 0)
    _place(session, clock, b, 1, 0)
    session.claim_pulse(a, [(b, 1.0)])
    session.state.time_limit_remaining_s = 0
    session.tick()
    assert session.state.phase == "ended"
    assert session.state.result is not None
    assert session.state.result.winner == str(a)


def test_ffa_last_standing_only_when_pack_enabled() -> None:
    session, clock, (a, b) = _ffa_win_hunt("A", "B", time_limit_min=30, ffa_last_standing=False)
    _place(session, clock, a, 0, 0)
    _place(session, clock, b, 1, 0)
    session.claim_pulse(a, [(b, 1.0)])
    assert session.state.phase == "active"

    session2, clock2, (x, y) = _ffa_win_hunt(
        "X", "Y", time_limit_min=30, ffa_last_standing=True
    )
    _place(session2, clock2, x, 0, 0)
    _place(session2, clock2, y, 1, 0)
    session2.claim_pulse(x, [(y, 1.0)])
    assert session2.state.phase == "ended"
    assert session2.state.result is not None
    assert session2.state.result.winner == str(x)


def test_teams_win_rules_unchanged() -> None:
    clock = FakeClock(datetime(2023, 11, 14, 12, 0, tzinfo=UTC))
    preset = incognito_preset(
        {
            "head_start": {"enabled": True, "duration": 1},
            "signal_loss": {"enabled": False},
            "roles": {"hunt_structure": "teams"},
            "win": {"condition": "either"},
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
    hider = uuid4()
    seeker = uuid4()
    session.add_player(seeker, "Jordan", is_host=True)
    session.set_role(seeker, "seeker")
    session.add_player(hider, "Riley", is_host=False)
    session.set_role(hider, "hider")
    session.start()
    run_for(session, clock, 1)
    from tests.engine.test_pulse_tag import _arm_uwb

    _arm_uwb(session)
    _place(session, clock, seeker, 0, 0)
    _place(session, clock, hider, 1, 0)
    session.claim_pulse(seeker, [(hider, 1.0)])
    assert session.state.result is not None
    assert session.state.result.winner == "seekers"