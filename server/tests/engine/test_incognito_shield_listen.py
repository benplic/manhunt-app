"""Incognito stealth kit: Shield blocks UWB pulse; Listen counts nearby privately."""

import pytest

from app.engine.modules.effects import has_effect
from app.engine.views import build_view
from app.errors import ErrorCode, GameRuleError
from app.presets.incognito import INCOGNITO_MODULES
from tests.engine.test_pulse_tag import _incognito_hunt, _place


def test_incognito_preset_enables_scope_shield_listen_only() -> None:
    pu = INCOGNITO_MODULES["power_ups"]
    assert pu["scope_enabled"] is True
    assert pu["shield_enabled"] is True
    assert pu["listen_enabled"] is True
    assert pu["ghost_enabled"] is False
    assert pu["scan_enabled"] is False


def test_shield_blocks_nearest_uwb_pulse_and_consumes_shield() -> None:
    session, clock, seeker, (hider,) = _incognito_hunt("Riley")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 101)
    session.state.players[hider].points = 200
    session.purchase(hider, "shield")
    assert has_effect(session, "shield", owner_id=hider)

    with pytest.raises(GameRuleError) as exc:
        session.claim_pulse(seeker, [(hider, 1.0)])
    assert exc.value.code == ErrorCode.TARGET_SHIELDED
    assert session.state.players[hider].status == "active"
    assert not has_effect(session, "shield", owner_id=hider)


def test_shield_skips_shielded_hider_for_next_eligible() -> None:
    session, clock, seeker, (shielded, open_hider) = _incognito_hunt("Riley", "Casey")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, shielded, 100, 101)
    _place(session, clock, open_hider, 100, 103)
    session.state.players[shielded].points = 200
    session.purchase(shielded, "shield")

    session.claim_pulse(
        seeker,
        [(shielded, 0.8), (open_hider, 2.5)],
    )

    assert session.state.players[open_hider].status == "eliminated"
    assert session.state.players[shielded].status == "active"
    assert has_effect(session, "shield", owner_id=shielded)


def test_listen_reports_bucket_only_to_owner() -> None:
    session, clock, seeker, (hider, other_hider) = _incognito_hunt("Riley", "Casey")
    _place(session, clock, hider, 100, 100)
    _place(session, clock, other_hider, 100, 101)
    _place(session, clock, seeker, 100, 103)
    session.state.players[hider].points = 200

    session.purchase(hider, "listen")
    own = build_view(session, hider)["you"]
    assert "listen" in own["effects"]
    assert own["listen_nearby"] == 2

    seeker_view = build_view(session, seeker)["you"]
    assert seeker_view.get("listen_nearby") is None


def test_listen_buckets_zero_one_two_plus() -> None:
    session, clock, _seeker, hiders = _incognito_hunt(
        "Riley",
        "Pat",
        "Quinn",
        "Sam",
    )
    hider, near_a, near_b, near_c = hiders
    session.set_role(hiders[1], "seeker")
    session.set_role(hiders[2], "seeker")
    session.set_role(hiders[3], "seeker")
    _place(session, clock, hider, 100, 100)
    session.state.players[hider].points = 200
    session.purchase(hider, "listen")
    assert build_view(session, hider)["you"]["listen_nearby"] == 0

    _place(session, clock, near_a, 100, 100.02)
    assert build_view(session, hider)["you"]["listen_nearby"] == 1

    _place(session, clock, near_b, 100, 100.04)
    assert build_view(session, hider)["you"]["listen_nearby"] == 2

    _place(session, clock, near_c, 100, 100.06)
    assert build_view(session, hider)["you"]["listen_nearby"] == 2