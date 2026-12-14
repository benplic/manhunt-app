"""Incognito teammates_know_teams role visibility."""

from datetime import UTC, datetime
from uuid import uuid4

from app.engine.clock import FakeClock
from app.engine.session import GameSession
from app.engine.views import build_view
from app.presets.incognito import INCOGNITO_MODULES, incognito_preset
from app.schemas.modules import SCHEMAS
from tests.engine.helpers import square


def _session(preset: dict) -> GameSession:
    clock = FakeClock(datetime(2023, 11, 14, 12, 0, tzinfo=UTC))
    return GameSession(
        game_id=uuid4(),
        arena=square(),
        preset=preset,
        clock=clock,
        seed=1,
        join_code="PARK42",
        qr_signing_key="test-qr-key",
    )


def _role_by_id(view: dict, player_id) -> str | None:
    pid = str(player_id)
    return next(row["role"] for row in view["players"] if row["player_id"] == pid)


def test_roles_schema_teammates_know_teams_default_true() -> None:
    field = SCHEMAS["roles"]["fields"]["teammates_know_teams"]
    assert field["type"] == "bool"
    assert field["default"] is True
    order = SCHEMAS["roles"]["field_order"]
    assert order.index("teammates_know_teams") > order.index("show_roles_globally")


def test_incognito_preset_teammates_know_teams_default_true() -> None:
    assert INCOGNITO_MODULES["roles"]["teammates_know_teams"] is True


def test_teammates_see_same_role_when_know_teams_on() -> None:
    session = _session(incognito_preset())
    hider_a = uuid4()
    hider_b = uuid4()
    seeker = uuid4()
    session.add_player(hider_a, "Riley", True)
    session.add_player(hider_b, "Sam", False)
    session.add_player(seeker, "Jordan", False)
    session.set_role(hider_a, "hider")
    session.set_role(hider_b, "hider")
    session.set_role(seeker, "seeker")

    view = build_view(session, hider_a)
    assert view["you"]["role"] == "hider"
    assert _role_by_id(view, hider_a) == "hider"
    assert _role_by_id(view, hider_b) == "hider"
    assert _role_by_id(view, seeker) is None


def test_all_other_roles_hidden_when_know_teams_off() -> None:
    session = _session(
        incognito_preset({"roles": {"teammates_know_teams": False}})
    )
    hider_a = uuid4()
    hider_b = uuid4()
    seeker = uuid4()
    session.add_player(hider_a, "Riley", True)
    session.add_player(hider_b, "Sam", False)
    session.add_player(seeker, "Jordan", False)
    session.set_role(hider_a, "hider")
    session.set_role(hider_b, "hider")
    session.set_role(seeker, "seeker")

    view = build_view(session, hider_a)
    assert _role_by_id(view, hider_b) is None
    assert _role_by_id(view, seeker) is None


def test_seeker_teammates_see_each_other() -> None:
    session = _session(incognito_preset())
    hider = uuid4()
    seeker_a = uuid4()
    seeker_b = uuid4()
    session.add_player(hider, "Riley", True)
    session.add_player(seeker_a, "Jordan", False)
    session.add_player(seeker_b, "Casey", False)
    session.set_role(hider, "hider")
    session.set_role(seeker_a, "seeker")
    session.set_role(seeker_b, "seeker")

    view = build_view(session, seeker_a)
    assert _role_by_id(view, seeker_b) == "seeker"
    assert _role_by_id(view, hider) is None


def test_show_roles_globally_shows_everyone() -> None:
    session = _session(
        incognito_preset({"roles": {"show_roles_globally": True}})
    )
    hider = uuid4()
    seeker = uuid4()
    session.add_player(hider, "Riley", True)
    session.add_player(seeker, "Jordan", False)
    session.set_role(hider, "hider")
    session.set_role(seeker, "seeker")

    view = build_view(session, hider)
    assert _role_by_id(view, seeker) == "seeker"


def test_unassigned_not_treated_as_teammates() -> None:
    session = _session(incognito_preset())
    unassigned_a = uuid4()
    unassigned_b = uuid4()
    session.add_player(unassigned_a, "Riley", True)
    session.add_player(unassigned_b, "Sam", False)

    view = build_view(session, unassigned_a)
    assert _role_by_id(view, unassigned_b) is None