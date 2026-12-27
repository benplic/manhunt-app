"""UWB bubble pulse claims. Classic QR stays on the token path."""

from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

import pytest

from app.engine.clock import FakeClock
from app.engine.modules.base import TagClaim
from app.engine.qr import make_qr_token
from app.engine.recovery import rebuild_session
from app.engine.session import GameSession
from app.errors import ErrorCode, GameRuleError
from app.presets.incognito import incognito_preset
from tests.engine.helpers import gazebo_arena, meters, reading, run_for, square, two_player_hunt


def _incognito_hunt(
    *hider_names: str,
    tag_policy_overrides: dict | None = None,
    preset_overrides: dict | None = None,
) -> tuple[GameSession, FakeClock, UUID, list[UUID]]:
    """Active Incognito hunt. Head start is one second; going-dark is off."""
    clock = FakeClock(datetime(2023, 11, 14, 12, 0, tzinfo=UTC))
    override_blocks: dict = {
        "head_start": {"enabled": True, "duration": 1},
        "signal_loss": {"enabled": False},
        "reveal_fuzzy": {"interval": 6000},
    }
    if preset_overrides:
        for key, value in preset_overrides.items():
            override_blocks.setdefault(key, {}).update(value)
    if tag_policy_overrides:
        override_blocks["tag_policy"] = tag_policy_overrides
    preset = incognito_preset(override_blocks)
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
    session.add_player(seeker, "Jordan", is_host=False)
    session.set_role(seeker, "seeker")
    hiders: list[UUID] = []
    for index, name in enumerate(hider_names):
        hider = uuid4()
        session.add_player(hider, name, is_host=index == 0)
        session.set_role(hider, "hider")
        hiders.append(hider)
    session.start()
    run_for(session, clock, 1)
    assert session.state.phase == "active"
    _arm_uwb(session)
    return session, clock, seeker, hiders


def _arm_uwb(session: GameSession) -> None:
    for index, player_id in enumerate(session.state.players):
        session.set_uwb_token(player_id, f"uwb-discovery-token-{index:02d}")


def _place(
    session: GameSession,
    clock: FakeClock,
    player_id: UUID,
    x: float,
    y: float,
    accuracy: float = 5,
) -> None:
    session.record_location(player_id, reading(meters(x, y), clock, accuracy=accuracy))


def test_pulse_tags_nearest_hider_in_bubble() -> None:
    """Nearest peer range wins. A closer UWB hit with bad GPS is not eligible."""
    session, clock, seeker, (fuzzy, unpaired, gps_near, uwb_near) = _incognito_hunt(
        "Riley", "Casey", "Avery", "Morgan"
    )
    # Seeker at (100, 100). GPS distances are northing in meters.
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, fuzzy, 100, 105, accuracy=80)  # 5 m, accuracy over the cutoff
    _place(session, clock, unpaired, 100, 140)  # 40 m, outside the 30 m pairing cap
    _place(session, clock, gps_near, 100, 102)  # 2 m GPS, farther UWB
    _place(session, clock, uwb_near, 100, 120)  # 20 m GPS, still inside pairing, closer UWB

    session.claim_pulse(
        seeker,
        [
            (fuzzy, 0.2),
            (unpaired, 0.5),
            (gps_near, 2.8),
            (uwb_near, 1.2),
        ],
    )

    assert session.state.players[uwb_near].status == "eliminated"
    assert session.state.players[gps_near].status == "active"
    assert session.state.players[fuzzy].status == "active"
    assert session.state.players[unpaired].status == "active"
    assert session.state.players[seeker].points == 25
    assert session.state.players[seeker].pulse_ready_at_s is None
    event = next(event for event in session.state.event_log if event.type == "tag")
    assert event.payload["tag_method"] == "uwb_pulse"
    assert event.payload["target_id"] == str(uwb_near)


def test_pulse_no_eligible_returns_needs_target() -> None:
    session, clock, seeker, (hider,) = _incognito_hunt("Riley")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 101)

    with pytest.raises(GameRuleError) as exc:
        session.claim_pulse(seeker, [(hider, 3.1)])
    assert exc.value.code == ErrorCode.NEEDS_TARGET

    with pytest.raises(GameRuleError) as empty:
        session.claim_pulse(seeker, [])
    assert empty.value.code == ErrorCode.NEEDS_TARGET

    assert session.state.players[hider].status == "active"
    # A whiff with nobody in the bubble does not spend the cooldown.
    assert session.state.players[seeker].pulse_ready_at_s is None


def test_pulse_cooldown_blocks_then_success_resets() -> None:
    session, clock, seeker, (hider, other) = _incognito_hunt("Riley", "Casey")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 101)
    _place(session, clock, other, 100, 102)
    cooldown = int(session.module_settings("tag_policy")["pulse_cooldown_s"])

    with pytest.raises(GameRuleError) as missed:
        session.claim_tag(TagClaim(seeker, hider, peer_range_m=9))
    assert missed.value.code == ErrorCode.NOT_IN_RANGE
    ready = session.state.players[seeker].pulse_ready_at_s
    assert ready == session.state.game_elapsed_s + cooldown

    # In range now, but the miss still blocks. The timer does not extend.
    with pytest.raises(GameRuleError) as cooling:
        session.claim_tag(TagClaim(seeker, hider, peer_range_m=1))
    assert cooling.value.code == ErrorCode.COOLING_DOWN
    assert session.state.players[seeker].pulse_ready_at_s == ready

    run_for(session, clock, cooldown)
    # Cone heading is ignored: P1 volume is the bubble only.
    session.claim_tag(TagClaim(seeker, hider, peer_range_m=1, heading_deg=180))
    assert session.state.players[hider].status == "eliminated"
    assert session.state.players[seeker].pulse_ready_at_s is None

    session.claim_tag(TagClaim(seeker, other, peer_range_m=1.5))
    assert session.state.players[other].status == "eliminated"


def test_pulse_in_bubble_without_gps_pairing_is_rejected() -> None:
    session, clock, seeker, (hider,) = _incognito_hunt("Riley")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 140)  # 40 m > pairing_m 30
    cooldown = int(session.module_settings("tag_policy")["pulse_cooldown_s"])

    with pytest.raises(GameRuleError) as exc:
        session.claim_pulse(seeker, [(hider, 1.0)])
    assert exc.value.code == ErrorCode.NOT_IN_PAIRING_RANGE
    assert session.state.players[seeker].pulse_ready_at_s == session.state.game_elapsed_s + cooldown
    assert session.state.players[hider].status == "active"


def test_classic_qr_unchanged() -> None:
    session, clock, hider, seeker = two_player_hunt()
    with pytest.raises(GameRuleError) as pulse:
        session.claim_tag(TagClaim(seeker, hider, peer_range_m=1.0))
    assert pulse.value.code == ErrorCode.TOKEN_INVALID
    assert session.state.players[seeker].pulse_ready_at_s is None

    token = make_qr_token(
        game_id=session.state.game_id,
        hider_id=hider,
        expires_at=clock.now() + timedelta(seconds=30),
        key=session.qr_signing_key,
    )
    session.claim_tag(TagClaim(seeker, hider, qr_token=token))
    assert session.state.players[hider].status == "eliminated"

    incognito, clock2, seeker2, (hider2,) = _incognito_hunt("Riley")
    qr = make_qr_token(
        game_id=incognito.state.game_id,
        hider_id=hider2,
        expires_at=clock2.now() + timedelta(seconds=30),
        key=incognito.qr_signing_key,
    )
    with pytest.raises(GameRuleError) as rejected:
        incognito.claim_tag(TagClaim(seeker2, hider2, qr_token=qr))
    assert rejected.value.code == ErrorCode.NOT_IN_RANGE
    assert incognito.state.players[hider2].status == "active"


def test_pulse_replay_restores_a_miss_cooldown_and_a_hit() -> None:
    session, clock, seeker, (hider, other) = _incognito_hunt("Riley", "Casey")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 101)
    _place(session, clock, other, 100, 102)
    cooldown = int(session.module_settings("tag_policy")["pulse_cooldown_s"])

    with pytest.raises(GameRuleError):
        session.claim_tag(TagClaim(seeker, hider, peer_range_m=9))
    armed = session.state.players[seeker].pulse_ready_at_s
    assert armed == session.state.game_elapsed_s + cooldown

    run_for(session, clock, cooldown)
    session.claim_tag(TagClaim(seeker, hider, peer_range_m=1.5))

    rebuilt = rebuild_session(
        game_id=session.state.game_id,
        arena=session.state.arena,
        preset=session.state.preset,
        seed=session.state.seed,
        join_code=session.state.join_code,
        inputs=session.state.inputs,
        qr_key=session.qr_signing_key,
    )
    assert rebuilt.state.players[hider].status == "eliminated"
    assert rebuilt.state.players[other].status == "active"
    assert rebuilt.state.players[seeker].pulse_ready_at_s is None
    assert rebuilt.state.players[seeker].points == 25

    # The miss is its own input. Without the later tag, the cooldown is still armed.
    cooled_inputs = [item for item in session.state.inputs if item["kind"] != "tag"]
    cooled = rebuild_session(
        game_id=session.state.game_id,
        arena=session.state.arena,
        preset=session.state.preset,
        seed=session.state.seed,
        join_code=session.state.join_code,
        inputs=cooled_inputs,
        qr_key=session.qr_signing_key,
    )
    assert cooled.state.players[hider].status == "active"
    assert cooled.state.players[seeker].pulse_ready_at_s == armed


def test_pulse_skips_nearer_safe_zone_hider() -> None:
    """A nearer hider a dry check_tag would reject does not block a taggable one."""
    session, clock, seeker, (near, far) = _incognito_hunt("Riley", "Casey")
    session.state.arena = gazebo_arena()
    # Gazebo is a 15 m safe circle at (100, 101). Far is 20 m north, outside it.
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, near, 100, 101)
    _place(session, clock, far, 100, 120)
    run_for(session, clock, 1)
    assert session.state.players[near].safe_zone_id is not None
    assert session.state.players[far].safe_zone_id is None

    session.claim_pulse(seeker, [(near, 0.8), (far, 2.2)])

    assert session.state.players[far].status == "eliminated"
    assert session.state.players[near].status == "active"
    assert session.state.players[seeker].pulse_ready_at_s is None
    assert session.state.players[seeker].points == 25


def test_pulse_only_protected_hiders_need_target_without_cooldown() -> None:
    session, clock, seeker, (hider,) = _incognito_hunt("Riley")
    session.state.arena = gazebo_arena()
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 101)
    run_for(session, clock, 1)
    assert session.state.players[hider].safe_zone_id is not None

    with pytest.raises(GameRuleError) as exc:
        session.claim_pulse(seeker, [(hider, 1.0)])
    assert exc.value.code == ErrorCode.NEEDS_TARGET
    assert session.state.players[hider].status == "active"
    assert session.state.players[seeker].pulse_ready_at_s is None


def test_pulse_ignores_non_finite_peer_range() -> None:
    session, clock, seeker, (hider, other) = _incognito_hunt("Riley", "Casey")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, hider, 100, 101)
    _place(session, clock, other, 100, 102)

    session.claim_pulse(seeker, [(hider, float("nan")), (other, 1.4)])

    assert session.state.players[other].status == "eliminated"
    assert session.state.players[hider].status == "active"

    session2, clock2, seeker2, (alone,) = _incognito_hunt("Riley")
    _place(session2, clock2, seeker2, 100, 100)
    _place(session2, clock2, alone, 100, 101)
    with pytest.raises(GameRuleError) as exc:
        session2.claim_pulse(seeker2, [(alone, float("nan")), (alone, float("inf"))])
    assert exc.value.code == ErrorCode.NEEDS_TARGET
    assert session2.state.players[seeker2].pulse_ready_at_s is None
    assert session2.state.players[alone].status == "active"


def test_pulse_teammate_only_bubble_needs_target() -> None:
    """Teams P1: another seeker in the bubble is not a target and does not arm cooldown."""
    session, clock, seeker, (ally, hider) = _incognito_hunt("Avery", "Riley")
    session.set_role(ally, "seeker")
    _place(session, clock, seeker, 100, 100)
    _place(session, clock, ally, 100, 101)
    _place(session, clock, hider, 100, 180)

    with pytest.raises(GameRuleError) as exc:
        session.claim_pulse(seeker, [(ally, 0.4), (hider, 9.0)])
    assert exc.value.code == ErrorCode.NEEDS_TARGET
    assert session.state.players[seeker].pulse_ready_at_s is None
    assert session.state.players[hider].status == "active"
    assert session.state.players[ally].status == "active"
