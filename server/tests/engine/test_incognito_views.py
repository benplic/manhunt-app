"""Incognito view secrecy and Dark-map reveal contract."""

from datetime import UTC, datetime
from uuid import uuid4

from app.engine.clock import FakeClock
from app.engine.session import GameSession
from app.engine.views import build_view
from app.presets.incognito import incognito_preset
from app.schemas.modules import SCHEMAS
from tests.engine.helpers import meters, reading, run_for, square


def _session(preset: dict) -> tuple[GameSession, FakeClock]:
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
    return session, clock


def test_roles_schema_exposes_hunt_structure_enum() -> None:
    fields = SCHEMAS["roles"]["fields"]
    # Shared editor default stays on. Classic ignores the flag; Incognito sets it false.
    assert fields["show_roles_globally"]["type"] == "bool"
    assert fields["show_roles_globally"]["default"] is True
    structure = fields["hunt_structure"]
    assert structure["type"] == "enum"
    assert structure["values"] == ["teams", "ffa", "assigned_targets"]
    assert structure["default"] == "teams"
    order = SCHEMAS["roles"]["field_order"]
    assert order.index("show_roles_globally") > order.index("seeker_count")
    assert "hunt_structure" in order


def test_incognito_accepts_ffa_and_assigned_targets() -> None:
    for structure in ("ffa", "assigned_targets", "teams"):
        accepted = incognito_preset(
            {"roles": {"hunt_structure": structure}},
            validate=True,
        )
        assert accepted["modules"]["roles"]["hunt_structure"] == structure


def test_incognito_hides_other_roles_when_secrecy_on() -> None:
    session, _clock = _session(incognito_preset())
    hider = uuid4()
    seeker = uuid4()
    session.add_player(hider, "Riley", True)
    session.add_player(seeker, "Jordan", False)
    session.set_role(hider, "hider")
    session.set_role(seeker, "seeker")

    view = build_view(session, hider)
    assert view["you"]["role"] == "hider"
    own = next(row for row in view["players"] if row["player_id"] == str(hider))
    other = next(row for row in view["players"] if row["player_id"] == str(seeker))
    # Viewer still sees their own role. Other rows are JSON null while secrecy is on.
    assert own["role"] == "hider"
    assert other["role"] is None


def test_classic_ignores_roles_secrecy_flag() -> None:
    from app.presets.classic import classic_preset

    session, _clock = _session(
        classic_preset({"roles": {"show_roles_globally": False}})
    )
    hider = uuid4()
    seeker = uuid4()
    session.add_player(hider, "Riley", True)
    session.add_player(seeker, "Jordan", False)
    session.set_role(hider, "hider")
    session.set_role(seeker, "seeker")
    view = build_view(session, hider)
    other = next(row for row in view["players"] if row["player_id"] == str(seeker))
    assert other["role"] == "seeker"
    assert view["you"]["role"] == "hider"


def test_incognito_shows_roles_when_secrecy_off() -> None:
    session, _clock = _session(
        incognito_preset({"roles": {"show_roles_globally": True}})
    )
    hider = uuid4()
    seeker = uuid4()
    session.add_player(hider, "Riley", True)
    session.add_player(seeker, "Jordan", False)
    session.set_role(hider, "hider")
    session.set_role(seeker, "seeker")
    view = build_view(session, hider)
    other = next(row for row in view["players"] if row["player_id"] == str(seeker))
    assert other["role"] == "seeker"


def test_incognito_dark_map_has_no_reveal_pins_after_interval() -> None:
    session, clock = _session(
        incognito_preset(
            {
                "map_mode": {"mode": "dark"},
                "head_start": {"enabled": False},
                "reveal_fuzzy": {"interval": 2, "display": 5, "fuzz": 0},
                "signal_loss": {"silence": 60},
            }
        )
    )
    hider = uuid4()
    seeker = uuid4()
    session.add_player(hider, "Riley", True)
    session.add_player(seeker, "Jordan", False)
    session.set_role(hider, "hider")
    session.set_role(seeker, "seeker")
    session.start()
    session.record_location(hider, reading(meters(40, 40), clock))
    session.record_location(seeker, reading(meters(80, 40), clock))
    # Past the interval that would emit a Classic fuzzy pin.
    run_for(session, clock, 2)

    assert session.state.reveals == []
    assert session.state.seeker_reveals == []
    seeker_view = build_view(session, seeker)
    hider_view = build_view(session, hider)
    assert seeker_view["reveals"] == []
    assert hider_view["reveals"] == []
    # Dark does not advertise a hunt-pin countdown.
    assert seeker_view["timers"]["reveal_interval_s"] is None
    assert seeker_view["timers"]["next_reveal_in_s"] is None
    assert seeker_view["timers"]["seeker_reveal_interval_s"] is None
    assert seeker_view["timers"]["next_seeker_reveal_in_s"] is None
    assert seeker_view["you"]["hint"] is None


def test_incognito_dark_hides_teammate_gps_pins() -> None:
    session, clock = _session(
        incognito_preset(
            {
                "head_start": {"enabled": True, "duration": 1},
                "signal_loss": {"enabled": False},
            }
        )
    )
    hider_a = uuid4()
    hider_b = uuid4()
    seeker = uuid4()
    session.add_player(hider_a, "Riley", True)
    session.add_player(hider_b, "Casey", False)
    session.add_player(seeker, "Jordan", False)
    session.set_role(hider_a, "hider")
    session.set_role(hider_b, "hider")
    session.set_role(seeker, "seeker")
    session.start()
    run_for(session, clock, 1)
    session.record_location(hider_a, reading(meters(40, 40), clock))
    session.record_location(hider_b, reading(meters(80, 80), clock))

    view_a = build_view(session, hider_a)
    teammate = next(row for row in view_a["players"] if row["player_id"] == str(hider_b))
    assert teammate["role"] == "hider"
    assert teammate.get("location") is None

    own = next(row for row in view_a["players"] if row["player_id"] == str(hider_a))
    assert own["location"] is not None
    assert own["location"]["kind"] == "exact"


def test_classic_same_role_still_shares_teammate_pins() -> None:
    from app.presets.classic import classic_preset

    session, clock = _session(classic_preset({"head_start": {"enabled": True, "duration": 1}}))
    hider_a = uuid4()
    hider_b = uuid4()
    seeker = uuid4()
    session.add_player(hider_a, "Riley", True)
    session.add_player(hider_b, "Casey", False)
    session.add_player(seeker, "Jordan", False)
    session.set_role(hider_a, "hider")
    session.set_role(hider_b, "hider")
    session.set_role(seeker, "seeker")
    session.start()
    run_for(session, clock, 1)
    session.record_location(hider_a, reading(meters(40, 40), clock))
    session.record_location(hider_b, reading(meters(80, 80), clock))

    view_a = build_view(session, hider_a)
    teammate = next(row for row in view_a["players"] if row["player_id"] == str(hider_b))
    assert teammate["location"] is not None
    assert teammate["location"]["kind"] == "exact"
