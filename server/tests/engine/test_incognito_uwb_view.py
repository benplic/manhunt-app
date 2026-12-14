"""Incognito hunt views relay UWB discovery tokens only during pulse phases."""

from datetime import UTC, datetime
from uuid import UUID, uuid4

from app.engine.clock import FakeClock
from app.engine.session import GameSession
from app.engine.views import build_view
from app.presets.classic import classic_preset
from app.presets.incognito import incognito_preset
from tests.engine.helpers import meters, reading, run_for, square

HIDER_TOKEN = "h" * 20
SEEKER_TOKEN = "s" * 20


def _hunt(preset: dict, *, phase: str = "active") -> tuple[GameSession, FakeClock, UUID, UUID]:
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
    seeker = uuid4()
    hider = uuid4()
    session.add_player(seeker, "Jordan", is_host=True)
    session.add_player(hider, "Riley", is_host=False)
    session.set_role(seeker, "seeker")
    session.set_role(hider, "hider")
    session.start()
    run_for(session, clock, 1)
    session.drain_events()
    if str(preset.get("modules", {}).get("tag_policy", {}).get("method", "qr")) == "uwb_pulse":
        session.set_uwb_token(seeker, SEEKER_TOKEN)
        session.set_uwb_token(hider, HIDER_TOKEN)
    session.record_location(seeker, reading(meters(100, 100), clock))
    session.record_location(hider, reading(meters(100, 110), clock))
    session.drain_events()
    if phase != "active":
        session.state.phase = phase
    return session, clock, seeker, hider


def test_incognito_active_view_includes_uwb_peers_for_seeker() -> None:
    session, _clock, seeker, hider = _hunt(incognito_preset({"head_start": {"enabled": False}}))
    view = build_view(session, seeker)
    peers = view["uwb_peers"]
    assert len(peers) == 1
    assert peers[0]["player_id"] == str(hider)
    assert peers[0]["token"] == HIDER_TOKEN
    assert "lat" not in peers[0]


def test_classic_view_omits_uwb_peers() -> None:
    session, _clock, seeker, _hider = _hunt(
        classic_preset({"head_start": {"enabled": False}}),
    )
    view = build_view(session, seeker)
    assert "uwb_peers" not in view


def test_incognito_lobby_omits_uwb_peers() -> None:
    session, _clock, seeker, _hider = _hunt(
        incognito_preset({"head_start": {"enabled": False}}),
        phase="lobby",
    )
    view = build_view(session, seeker)
    assert "uwb_peers" not in view