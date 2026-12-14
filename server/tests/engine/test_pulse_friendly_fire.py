"""Incognito pulse: enemy priority and friendly-fire teammate tags."""

import pytest

from app.errors import ErrorCode, GameRuleError
from app.presets.incognito import INCOGNITO_MODULES, incognito_preset
from app.schemas.modules import SCHEMAS
from tests.engine.test_pulse_tag import _incognito_hunt, _place


def test_tag_policy_schema_friendly_fire_bool_default_false() -> None:
    field = SCHEMAS["tag_policy"]["fields"]["friendly_fire"]
    assert field["type"] == "bool"
    assert field["default"] is False
    assert "friendly_fire" in SCHEMAS["tag_policy"]["field_order"]


def test_incognito_preset_friendly_fire_off_by_default() -> None:
    assert INCOGNITO_MODULES["tag_policy"].get("friendly_fire") is False
    preset = incognito_preset()
    assert preset["modules"]["tag_policy"]["friendly_fire"] is False


def test_pulse_prefers_enemy_over_closer_teammate() -> None:
    session, clock, seeker, (hider, ally) = _incognito_hunt("Riley", "Casey")
    session.set_role(ally, "seeker")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, ally, 100, 100.5)
    _place(session, clock, hider, 100, 102)

    session.claim_pulse(seeker, [(ally, 0.5), (hider, 2.0)])

    assert session.state.players[hider].status == "eliminated"
    assert session.state.players[ally].status == "active"


def test_pulse_teammate_only_friendly_fire_off_needs_target() -> None:
    session, clock, seeker, (hider, ally) = _incognito_hunt("Riley", "Casey")
    session.set_role(ally, "seeker")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, ally, 100, 101)
    _place(session, clock, hider, 100, 200)

    with pytest.raises(GameRuleError) as exc:
        session.claim_pulse(seeker, [(ally, 0.8)])
    assert exc.value.code == ErrorCode.NEEDS_TARGET
    assert session.state.players[ally].status == "active"
    assert session.state.players[seeker].pulse_ready_at_s is None


def test_pulse_tags_teammate_when_friendly_fire_on_and_no_enemy() -> None:
    session, clock, seeker, (hider, ally) = _incognito_hunt(
        "Riley",
        "Casey",
        tag_policy_overrides={"friendly_fire": True, "result": "eliminate"},
    )
    session.set_role(ally, "seeker")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, ally, 100, 101)
    _place(session, clock, hider, 100, 200)

    session.claim_pulse(seeker, [(ally, 1.0), (hider, 9.0)])

    assert session.state.players[ally].status == "eliminated"
    assert session.state.players[hider].status == "active"
    assert session.state.players[seeker].points == 25