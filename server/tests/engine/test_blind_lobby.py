"""Blind Lobby redacts other players' names until a successful tag involves the viewer."""

from datetime import UTC, datetime
from uuid import UUID, uuid4

from app.engine.blind_lobby import blind_lobby_label
from app.engine.clock import FakeClock
from app.engine.modules.base import TagClaim
from app.engine.session import GameSession
from app.engine.views import build_view
from app.presets.incognito import incognito_preset
from tests.engine.helpers import meters, reading, run_for, square

HOST = "Alex"
GUEST = "Blake"
OTHER = "Casey"


def _lobby_session(*, blind: bool) -> tuple[GameSession, UUID, UUID, UUID]:
    clock = FakeClock(datetime(2023, 11, 14, 12, 0, tzinfo=UTC))
    preset = incognito_preset(
        {
            "blind_lobby": {"enabled": blind},
            "head_start": {"enabled": True, "duration": 1},
            "signal_loss": {"silence": 60},
        }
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
    host = uuid4()
    guest = uuid4()
    other = uuid4()
    session.add_player(host, HOST, is_host=True)
    session.add_player(guest, GUEST, is_host=False)
    session.add_player(other, OTHER, is_host=False)
    return session, host, guest, other


def test_blind_lobby_redacts_other_names_in_lobby() -> None:
    session, host, guest, other = _lobby_session(blind=True)
    host_view = build_view(session, host)
    assert host_view["player_count"] == 3
    assert host_view["blind_lobby"] is True
    names = {row["player_id"]: row["display_name"] for row in host_view["players"]}
    assert names[str(host)] == HOST
    assert names[str(guest)] == blind_lobby_label(session.state, guest)
    assert names[str(other)] == blind_lobby_label(session.state, other)
    assert GUEST not in names.values()
    assert OTHER not in names.values()


def test_blind_lobby_off_shows_real_names() -> None:
    session, host, guest, _other = _lobby_session(blind=False)
    host_view = build_view(session, host)
    assert host_view["blind_lobby"] is False
    names = {row["player_id"]: row["display_name"] for row in host_view["players"]}
    assert names[str(guest)] == GUEST


def test_successful_tag_reveals_names_between_participants() -> None:
    session, host, guest, other = _lobby_session(blind=True)
    session.set_role(guest, "seeker")
    session.set_role(host, "hider")
    session.set_role(other, "hider")
    clock = session.clock
    assert isinstance(clock, FakeClock)
    session.start()
    run_for(session, clock, 1)
    session.drain_events()
    tagger = guest
    target = host
    session.record_location(tagger, reading(meters(100, 100), session.clock))
    session.record_location(target, reading(meters(100, 101), session.clock))
    session.set_uwb_token(tagger, "tagger-uwb-token-01")
    session.set_uwb_token(target, "hider-uwb-token-01")
    session.claim_tag(TagClaim(tagger, target, peer_range_m=1.0))

    tagger_view = build_view(session, tagger)
    names = {row["player_id"]: row["display_name"] for row in tagger_view["players"]}
    assert names[str(target)] == HOST
    assert names[str(other)] == blind_lobby_label(session.state, other)

    target_view = build_view(session, target)
    assert next(r for r in target_view["players"] if r["player_id"] == str(tagger))[
        "display_name"
    ] == GUEST

    bystander_view = build_view(session, other)
    bystander_names = {row["player_id"]: row["display_name"] for row in bystander_view["players"]}
    assert HOST not in bystander_names.values()
    assert GUEST not in bystander_names.values()


def test_blind_lobby_hides_other_roles_until_tag() -> None:
    session, host, guest, other = _lobby_session(blind=True)
    session.set_role(guest, "seeker")
    session.set_role(host, "hider")
    session.set_role(other, "hider")
    before = build_view(session, guest)
    roles = {row["player_id"]: row["role"] for row in before["players"]}
    assert roles[str(guest)] == "seeker"
    assert roles[str(host)] is None
    assert roles[str(other)] is None


def test_classic_ignores_blind_lobby_module() -> None:
    from app.presets.classic import classic_preset

    clock = FakeClock(datetime(2023, 11, 14, 12, 0, tzinfo=UTC))
    preset = classic_preset({"blind_lobby": {"enabled": True}})
    session = GameSession(
        game_id=uuid4(),
        arena=square(),
        preset=preset,
        clock=clock,
        seed=1,
        join_code="CODE12",
        qr_signing_key="test-qr-key",
    )
    a = uuid4()
    b = uuid4()
    session.add_player(a, "A", is_host=True)
    session.add_player(b, "B", is_host=False)
    view = build_view(session, a)
    names = {row["player_id"]: row["display_name"] for row in view["players"]}
    assert names[str(b)] == "B"
    assert view["blind_lobby"] is False