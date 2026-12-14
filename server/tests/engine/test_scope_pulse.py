"""Scope power-up widens the pulse bubble and requires windup on claim."""


import pytest

from app.engine.modules.base import TagClaim
from app.engine.modules.effects import add_effect
from app.errors import ErrorCode, GameRuleError
from app.presets.incognito import INCOGNITO_MODULES
from tests.engine.test_pulse_tag import _incognito_hunt, _place


def test_incognito_preset_enables_scope_shield_listen() -> None:
    pu = INCOGNITO_MODULES["power_ups"]
    assert pu["enabled"] is True
    assert pu["scope_enabled"] is True
    assert pu["shield_enabled"] is True
    assert pu["listen_enabled"] is True
    assert pu["ghost_enabled"] is False
    assert pu["scan_enabled"] is False


def test_scope_effect_expands_pulse_radius() -> None:
    session, clock, seeker, (hider,) = _incognito_hunt("Riley")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 102)
    add_effect(session, owner_id=seeker, type="scope", duration_s=60)

    session.claim_pulse(seeker, [(hider, 5.0)], windup_s=1.0)

    assert session.state.players[hider].status == "eliminated"


def test_without_scope_pulse_beyond_default_radius_fails() -> None:
    session, clock, seeker, (hider,) = _incognito_hunt("Riley")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 102)

    with pytest.raises(GameRuleError) as exc:
        session.claim_pulse(seeker, [(hider, 5.0)])
    assert exc.value.code == ErrorCode.NEEDS_TARGET


def test_scope_active_requires_windup_at_least_one_second() -> None:
    session, clock, seeker, (hider,) = _incognito_hunt("Riley")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 102)
    add_effect(session, owner_id=seeker, type="scope", duration_s=60)

    with pytest.raises(GameRuleError) as exc:
        session.claim_pulse(seeker, [(hider, 2.0)], windup_s=0.5)
    assert exc.value.code == ErrorCode.WINDUP_INCOMPLETE
    assert session.state.players[hider].status == "active"

    session.claim_pulse(seeker, [(hider, 2.0)], windup_s=1.0)
    assert session.state.players[hider].status == "eliminated"


def test_scope_windup_not_required_without_effect() -> None:
    session, clock, seeker, (hider,) = _incognito_hunt("Riley")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 102)

    session.claim_pulse(seeker, [(hider, 2.5)])

    assert session.state.players[hider].status == "eliminated"


def test_check_pulse_uses_scope_radius_when_effect_live() -> None:
    from app.engine.modules.tag_policy import TagPolicyModule

    session, clock, seeker, (hider,) = _incognito_hunt("Riley")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 102)
    add_effect(session, owner_id=seeker, type="scope", duration_s=60)
    module = next(m for m in session.modules if isinstance(m, TagPolicyModule))
    claim = TagClaim(seeker, hider, peer_range_m=7.5, windup_s=1.0)

    assert module.check_tag(session, claim) is None