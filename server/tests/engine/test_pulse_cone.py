"""Cone pulse volume filters candidates by seeker heading and geo bearing."""

import pytest

from app.engine.modules.base import TagClaim
from app.errors import ErrorCode, GameRuleError
from app.schemas.modules import SCHEMAS
from tests.engine.test_pulse_tag import _incognito_hunt, _place


def _cone_hunt(*hider_names: str) -> tuple:
    return _incognito_hunt(
        *hider_names,
        tag_policy_overrides={"volume": "cone", "cone_half_angle_deg": 30},
    )


def test_tag_policy_schema_exposes_cone_volume_fields() -> None:
    fields = SCHEMAS["tag_policy"]["fields"]
    assert fields["volume"]["values"] == ["bubble", "cone"]
    assert fields["volume"]["default"] == "bubble"
    assert fields["cone_half_angle_deg"]["default"] == 30


def test_cone_tags_nearest_hider_within_half_angle() -> None:
    session, clock, seeker, (north, east) = _cone_hunt("North", "East")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, north, 100, 115)  # due north, bearing 0
    _place(session, clock, east, 130, 100)  # due east, outside 30 deg cone when aiming north

    session.claim_pulse(seeker, [(east, 0.5), (north, 1.2)], heading_deg=0)
    assert session.state.players[north].status == "eliminated"
    assert session.state.players[east].status == "active"


def test_cone_needs_target_when_only_off_axis_hiders_in_bubble() -> None:
    session, clock, seeker, (east,) = _cone_hunt("East")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, east, 130, 100)

    with pytest.raises(GameRuleError) as exc:
        session.claim_pulse(seeker, [(east, 0.8)], heading_deg=0)
    assert exc.value.code == ErrorCode.NEEDS_TARGET
    assert session.state.players[seeker].pulse_ready_at_s is None


def test_cone_claim_requires_heading_deg() -> None:
    session, clock, seeker, (north,) = _cone_hunt("North")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, north, 100, 110)

    with pytest.raises(GameRuleError) as exc:
        session.claim_tag(TagClaim(seeker, north, peer_range_m=1.0))
    assert exc.value.code == ErrorCode.NOT_IN_RANGE

    session2, clock2, seeker2, (north2,) = _cone_hunt("North")
    _place(session2, clock2, seeker2, 100, 100)
    _place(session2, clock2, north2, 100, 110)
    session2.claim_tag(TagClaim(seeker2, north2, peer_range_m=1.0, heading_deg=0))
    assert session2.state.players[north2].status == "eliminated"


def test_bubble_volume_ignores_heading() -> None:
    session, clock, seeker, (east,) = _incognito_hunt("East")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, east, 130, 100)

    session.claim_tag(TagClaim(seeker, east, peer_range_m=1.0, heading_deg=0))
    assert session.state.players[east].status == "eliminated"