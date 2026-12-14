"""Incognito lobby soft 5 m proximity stigma (private you.proximity_warning only)."""

from uuid import uuid4

from app.engine.views import build_view
from app.presets.incognito import incognito_preset
from tests.engine.helpers import make_session, meters, reading
from tests.engine.test_incognito_views import _session


def test_incognito_lobby_close_pair_gets_proximity_warning() -> None:
    session, clock = _session(incognito_preset())
    a = uuid4()
    b = uuid4()
    session.add_player(a, "Riley", True)
    session.add_player(b, "Jordan", False)
    session.record_location(a, reading(meters(50, 50), clock))
    session.record_location(b, reading(meters(52, 50), clock))  # ~2 m east

    view_a = build_view(session, a)
    view_b = build_view(session, b)
    assert view_a["you"]["proximity_warning"] is True
    assert view_b["you"]["proximity_warning"] is True
    assert all(p["location"] is None for p in view_a["players"])
    assert all(p["location"] is None for p in view_b["players"])


def test_incognito_lobby_far_player_has_no_warning() -> None:
    session, clock = _session(incognito_preset())
    close_a = uuid4()
    close_b = uuid4()
    far = uuid4()
    session.add_player(close_a, "Riley", True)
    session.add_player(close_b, "Jordan", False)
    session.add_player(far, "Casey", False)
    session.record_location(close_a, reading(meters(50, 50), clock))
    session.record_location(close_b, reading(meters(52, 50), clock))
    session.record_location(far, reading(meters(150, 150), clock))

    far_view = build_view(session, far)
    assert far_view["you"]["proximity_warning"] is False


def test_classic_lobby_has_no_pins_or_proximity_warning() -> None:
    session, clock = make_session()
    host = uuid4()
    guest = uuid4()
    session.add_player(host, "Riley", True)
    session.add_player(guest, "Jordan", False)
    session.record_location(host, reading(meters(50, 50), clock))
    session.record_location(guest, reading(meters(52, 50), clock))

    for player_id in (host, guest):
        view = build_view(session, player_id)
        assert view["you"]["proximity_warning"] is False
        assert all(p["location"] is None for p in view["players"])