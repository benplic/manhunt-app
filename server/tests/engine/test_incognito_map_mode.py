"""Incognito pack map_mode: Dark (default), Quiet classic, Full classic."""

from datetime import UTC, datetime
from uuid import uuid4

from app.engine.clock import FakeClock
from app.engine.session import GameSession
from app.engine.views import build_view
from app.presets.classic import CLASSIC_MODULES
from app.presets.incognito import (
    INCOGNITO_MODULES,
    QUIET_REVEAL_DISPLAY,
    QUIET_REVEAL_INTERVAL,
    apply_map_mode,
    incognito_preset,
)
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


def test_map_mode_schema_exposes_dark_quiet_full() -> None:
    field = SCHEMAS["map_mode"]["fields"]["mode"]
    assert field["type"] == "enum"
    assert field["values"] == ["dark", "quiet", "full"]
    assert field["default"] == "dark"
    assert "mode" in SCHEMAS["map_mode"]["field_order"]


def test_incognito_preset_default_map_mode_is_dark() -> None:
    assert INCOGNITO_MODULES["map_mode"]["mode"] == "dark"
    preset = incognito_preset()
    assert preset["modules"]["map_mode"]["mode"] == "dark"
    assert preset["modules"]["reveal_fuzzy"]["location_mode"] == "off"
    assert preset["modules"]["reveal_seekers"]["location_mode"] == "off"
    assert preset["modules"]["hot_cold"]["enabled"] is False


def test_incognito_accepts_quiet_and_full_map_modes() -> None:
    for mode in ("quiet", "full"):
        accepted = incognito_preset({"map_mode": {"mode": mode}}, validate=True)
        assert accepted["modules"]["map_mode"]["mode"] == mode


def test_apply_quiet_uses_longer_interval_shorter_display() -> None:
    modules = incognito_preset()["modules"]
    modules["map_mode"]["mode"] = "quiet"
    apply_map_mode(modules)
    reveal = modules["reveal_fuzzy"]
    assert reveal["location_mode"] == "fuzzy"
    assert reveal["interval"] == QUIET_REVEAL_INTERVAL
    assert reveal["display"] == QUIET_REVEAL_DISPLAY
    assert QUIET_REVEAL_INTERVAL > CLASSIC_MODULES["reveal_fuzzy"]["interval"]
    assert QUIET_REVEAL_DISPLAY < CLASSIC_MODULES["reveal_fuzzy"]["display"]
    assert modules["hot_cold"]["enabled"] is True


def test_apply_full_matches_classic_reveal_shape() -> None:
    modules = incognito_preset()["modules"]
    modules["map_mode"]["mode"] = "full"
    apply_map_mode(modules)
    for key in ("reveal_fuzzy", "reveal_seekers", "hot_cold"):
        for field, value in CLASSIC_MODULES[key].items():
            assert modules[key][field] == value, f"{key}.{field}"


def test_quiet_map_emits_pin_after_quiet_interval() -> None:
    preset = incognito_preset(
        {
            "map_mode": {"mode": "quiet"},
            "head_start": {"enabled": False},
            "signal_loss": {"silence": 600},
            "reveal_fuzzy": {"fuzz": 0},
        }
    )
    session, clock = _session(preset)
    hider = uuid4()
    seeker = uuid4()
    session.add_player(hider, "Riley", True)
    session.add_player(seeker, "Jordan", False)
    session.set_role(hider, "hider")
    session.set_role(seeker, "seeker")
    session.start()
    session.record_location(hider, reading(meters(40, 40), clock))
    session.record_location(seeker, reading(meters(80, 40), clock))

    run_for(session, clock, QUIET_REVEAL_INTERVAL - 1)
    assert session.state.reveals == []

    run_for(session, clock, 1)
    assert len(session.state.reveals) == 1
    seeker_view = build_view(session, seeker)
    assert len(seeker_view["reveals"]) == 1


def test_quiet_pin_display_shorter_than_classic() -> None:
    preset = incognito_preset(
        {
            "map_mode": {"mode": "quiet"},
            "head_start": {"enabled": False},
            "signal_loss": {"silence": 600},
            "reveal_fuzzy": {"fuzz": 0},
        }
    )
    session, clock = _session(preset)
    hider = uuid4()
    seeker = uuid4()
    session.add_player(hider, "Riley", True)
    session.add_player(seeker, "Jordan", False)
    session.set_role(hider, "hider")
    session.set_role(seeker, "seeker")
    session.start()
    session.record_location(hider, reading(meters(40, 40), clock))
    session.record_location(seeker, reading(meters(80, 40), clock))
    run_for(session, clock, QUIET_REVEAL_INTERVAL)
    assert session.state.reveals

    run_for(session, clock, QUIET_REVEAL_DISPLAY)
    assert session.state.reveals == []
    classic_display = int(CLASSIC_MODULES["reveal_fuzzy"]["display"])
    assert QUIET_REVEAL_DISPLAY < classic_display


def test_full_map_emits_classic_interval_reveal() -> None:
    classic_interval = int(CLASSIC_MODULES["reveal_fuzzy"]["interval"])
    preset = incognito_preset(
        {
            "map_mode": {"mode": "full"},
            "head_start": {"enabled": False},
            "signal_loss": {"silence": 600},
            "reveal_fuzzy": {"fuzz": 0},
        }
    )
    session, clock = _session(preset)
    hider = uuid4()
    seeker = uuid4()
    session.add_player(hider, "Riley", True)
    session.add_player(seeker, "Jordan", False)
    session.set_role(hider, "hider")
    session.set_role(seeker, "seeker")
    session.start()
    session.record_location(hider, reading(meters(40, 40), clock))
    session.record_location(seeker, reading(meters(80, 40), clock))

    run_for(session, clock, classic_interval - 1)
    assert session.state.reveals == []

    run_for(session, clock, 1)
    assert len(session.state.reveals) == 1
    seeker_view = build_view(session, seeker)
    assert seeker_view["timers"]["reveal_interval_s"] == classic_interval