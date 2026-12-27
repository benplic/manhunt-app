"""MERC42 demo bots wander; they do not GPS-chase hiders."""

from datetime import UTC, datetime
from uuid import uuid4

from app.demo.bots import BotDriver
from app.demo.state import DemoState
from app.engine.clock import FakeClock
from app.engine.geo import distance_m
from app.engine.session import GameSession
from app.presets.incognito import incognito_preset
from tests.engine.helpers import meters, reading, run_for, square


def test_incognito_seeker_bot_does_not_close_on_distant_hider() -> None:
    clock = FakeClock(datetime(2023, 11, 14, 12, 0, tzinfo=UTC))
    preset = incognito_preset({"head_start": {"enabled": True, "duration": 1}})
    session = GameSession(
        game_id=uuid4(),
        arena=square(),
        preset=preset,
        clock=clock,
        seed=42,
        join_code="MERC42",
        qr_signing_key="test",
    )
    seeker = uuid4()
    hider = uuid4()
    session.add_player(seeker, "Jordan", is_host=True)
    session.add_player(hider, "Riley", is_host=False)
    session.set_role(seeker, "seeker")
    session.set_role(hider, "hider")
    session.start()
    run_for(session, clock, 1)
    assert session.state.phase == "active"

    far_hider = meters(200, 200)
    seeker_pt = meters(20, 20)
    session.record_location(hider, reading(far_hider, clock))
    session.record_location(seeker, reading(seeker_pt, clock))
    before = distance_m(seeker_pt, far_hider)

    demo = DemoState.initial(session, bot_ids=[seeker])
    session.demo = demo
    BotDriver.step(session)
    seeker_loc = session.state.players[seeker].location.point
    after = distance_m(seeker_loc, far_hider)
    # Wander should not meaningfully close a 250 m+ gap in one step.
    assert after >= before - 5.0