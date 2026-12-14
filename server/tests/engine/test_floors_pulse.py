"""Pulse / tag gate when floors.enforced is true."""

from __future__ import annotations

import pytest

from app.engine.modules.base import TagClaim
from app.engine.modules.floors import FloorsModule
from app.errors import ErrorCode, GameRuleError
from tests.engine.test_floors_policy import _two_floor_arena
from tests.engine.test_pulse_tag import _incognito_hunt, _place


def _floor_enforced_hunt(*hider_names: str, enforced: bool = True):
    session, clock, seeker, hiders = _incognito_hunt(
        *hider_names,
        preset_overrides={
            "zone_policy": {"enabled": False},
            "floors": {"enforced": enforced},
        },
    )
    session.state.arena = _two_floor_arena()
    return session, clock, seeker, hiders


def _set_floor(session, clock, player_id, floor_id: str | None) -> None:
    from tests.engine.helpers import meters, reading

    session.record_location(
        player_id,
        reading(meters(100, 100), clock),
        floor_id=floor_id,
        apply_floor_id=True,
    )


def test_pulse_cross_floor_uwb_in_range_needs_target_when_enforced() -> None:
    """UWB range alone must not tag across floors; NEEDS_TARGET, no cooldown."""
    session, clock, seeker, (hider,) = _floor_enforced_hunt("Riley")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 101)
    _set_floor(session, clock, seeker, "L1")
    _set_floor(session, clock, hider, "L2")

    with pytest.raises(GameRuleError) as exc:
        session.claim_pulse(seeker, [(hider, 1.0)])
    assert exc.value.code == ErrorCode.NEEDS_TARGET
    assert session.state.players[hider].status == "active"
    assert session.state.players[seeker].pulse_ready_at_s is None


def test_pulse_same_allowed_floor_tags_when_enforced() -> None:
    session, clock, seeker, (hider,) = _floor_enforced_hunt("Riley")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 101)
    _set_floor(session, clock, seeker, "L1")
    _set_floor(session, clock, hider, "L1")

    session.claim_pulse(seeker, [(hider, 1.5)])

    assert session.state.players[hider].status == "eliminated"


def test_pulse_cross_floor_tags_when_enforced_off() -> None:
    session, clock, seeker, (hider,) = _floor_enforced_hunt("Riley", enforced=False)
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 101)
    _set_floor(session, clock, seeker, "L1")
    _set_floor(session, clock, hider, "L2")

    session.claim_pulse(seeker, [(hider, 1.0)])

    assert session.state.players[hider].status == "eliminated"


def test_pulse_skips_nearer_cross_floor_hider_for_same_floor_target() -> None:
    """Cross-floor veto uses NEEDS_TARGET so a farther same-floor hider can win."""
    session, clock, seeker, (near, far) = _floor_enforced_hunt("Riley", "Casey")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, near, 100, 101)
    _place(session, clock, far, 100, 102)
    _set_floor(session, clock, seeker, "L1")
    _set_floor(session, clock, near, "L2")
    _set_floor(session, clock, far, "L1")

    session.claim_pulse(seeker, [(near, 0.5), (far, 2.0)])

    assert session.state.players[far].status == "eliminated"
    assert session.state.players[near].status == "active"


def test_floors_check_tag_null_floor_id_needs_target_when_enforced() -> None:
    session, clock, seeker, (hider,) = _floor_enforced_hunt("Riley")
    _set_floor(session, clock, seeker, "L1")
    assert session.state.players[hider].floor_id is None
    module = next(m for m in session.modules if isinstance(m, FloorsModule))
    claim = TagClaim(seeker, hider, peer_range_m=1.0)

    assert module.check_tag(session, claim) == ErrorCode.NEEDS_TARGET