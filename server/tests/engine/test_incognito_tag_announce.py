"""Incognito pulse tags name only the two players involved in the tag."""

from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

from app.engine.clock import FakeClock
from app.engine.modules.base import TagClaim
from app.engine.qr import make_qr_token
from app.engine.session import GameSession
from app.presets.classic import classic_preset
from app.presets.incognito import incognito_preset
from app.realtime.manager import serialize_event_for
from tests.engine.helpers import meters, reading, run_for, square

HIDER_NAME = "Riley"
TAGGER_NAME = "Jordan"
BYSTANDER_NAME = "Casey"


def _started(preset: dict) -> tuple[GameSession, FakeClock, UUID, UUID, UUID]:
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
    hider = uuid4()
    tagger = uuid4()
    bystander = uuid4()
    session.add_player(hider, HIDER_NAME, is_host=True)
    session.add_player(tagger, TAGGER_NAME, is_host=False)
    session.add_player(bystander, BYSTANDER_NAME, is_host=False)
    session.set_role(hider, "hider")
    session.set_role(tagger, "seeker")
    session.set_role(bystander, "hider")
    session.start()
    run_for(session, clock, 1)
    session.drain_events()
    method = str(preset.get("modules", {}).get("tag_policy", {}).get("method", "qr"))
    if method == "uwb_pulse":
        # Pulse claims need a bubble range plus GPS pairing. QR is not a pulse.
        session.record_location(tagger, reading(meters(100, 100), clock))
        session.record_location(hider, reading(meters(100, 101), clock))
        session.set_uwb_token(tagger, "tagger-uwb-token-01")
        session.set_uwb_token(hider, "hider-uwb-token-01")
        session.drain_events()
        session.claim_tag(TagClaim(tagger, hider, peer_range_m=1.0))
    else:
        token = make_qr_token(
            game_id=session.state.game_id,
            hider_id=hider,
            expires_at=clock.now() + timedelta(seconds=30),
            key=session.qr_signing_key,
        )
        session.claim_tag(TagClaim(tagger, hider, qr_token=token))
    return session, clock, hider, tagger, bystander


def _tag_event(session: GameSession):
    return next(event for event in session.drain_events() if event.type == "tag")


def test_incognito_tag_announce_hides_names_from_bystanders() -> None:
    preset = incognito_preset(
        {
            "head_start": {"enabled": True, "duration": 1},
            "signal_loss": {"silence": 60},
        }
    )
    session, _clock, hider, tagger, bystander = _started(preset)
    event = _tag_event(session)

    # Server log keeps the names and who was involved. The wire decides per viewer.
    assert event.payload["announcement"] == "player_tagged"
    assert event.payload["subject_name"] == HIDER_NAME
    assert event.payload["tag_method"] == "uwb_pulse"
    assert event.payload["tagger_id"] == str(tagger)
    assert event.payload["target_id"] == str(hider)

    bystander_frame = serialize_event_for(event, bystander)
    assert bystander_frame["announcement"] == "player_tagged"
    assert bystander_frame["subject_name"] is None
    assert bystander_frame["text"] == "A tag happened nearby."
    assert HIDER_NAME not in bystander_frame["text"]
    assert TAGGER_NAME not in bystander_frame["text"]
    assert BYSTANDER_NAME not in bystander_frame["text"]

    named = f"{TAGGER_NAME} tagged {HIDER_NAME}."
    for viewer in (tagger, hider):
        frame = serialize_event_for(event, viewer)
        assert frame["subject_name"] == HIDER_NAME
        assert frame["text"] == named
        assert frame["announcement"] == "player_tagged"


def test_classic_tag_announce_keeps_names_for_bystanders() -> None:
    preset = classic_preset(
        {
            "head_start": {"enabled": True, "duration": 1},
            "signal_loss": {"silence": 60},
        }
    )
    session, _clock, hider, tagger, bystander = _started(preset)
    event = _tag_event(session)
    frame = serialize_event_for(event, bystander)
    assert frame["announcement"] == "player_tagged"
    assert frame["subject_name"] == HIDER_NAME
    assert frame["text"] == f"{TAGGER_NAME} tagged {HIDER_NAME}."
    assert event.payload.get("tag_method") != "uwb_pulse"
