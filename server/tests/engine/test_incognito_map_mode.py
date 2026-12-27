"""Incognito pack map_mode is dark-only."""

import pytest

from app.engine.clock import FakeClock
from app.engine.session import GameSession
from app.engine.views import build_view
from app.errors import ApiError
from app.presets.incognito import INCOGNITO_MODULES, apply_dark_map, incognito_preset
from app.schemas.modules import SCHEMAS
from tests.engine.helpers import meters, reading, run_for, square


def _session(preset: dict) -> tuple[GameSession, FakeClock]:
    from datetime import UTC, datetime
    from uuid import uuid4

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


def test_map_mode_schema_is_dark_only() -> None:
    field = SCHEMAS["map_mode"]["fields"]["mode"]
    assert field["type"] == "enum"
    assert field["values"] == ["dark"]
    assert field["default"] == "dark"


def test_incognito_preset_default_map_mode_is_dark() -> None:
    assert INCOGNITO_MODULES["map_mode"]["mode"] == "dark"
    preset = incognito_preset()
    assert preset["modules"]["map_mode"]["mode"] == "dark"
    assert preset["modules"]["reveal_fuzzy"]["location_mode"] == "off"
    assert preset["modules"]["hot_cold"]["enabled"] is False


def test_incognito_rejects_non_dark_map_mode() -> None:
    with pytest.raises(ApiError):
        incognito_preset({"map_mode": {"mode": "quiet"}}, validate=True)


def test_incognito_preset_has_no_zone_shrink_and_no_taunt() -> None:
    modules = incognito_preset()["modules"]
    assert modules["zone_shrink"]["enabled"] is False
    assert modules["points"]["taunt_enabled"] is False
    assert modules["head_start"]["seeker_lock"] == "locked_map"


def test_apply_dark_map_keeps_reveal_off() -> None:
    modules = incognito_preset()["modules"]
    modules["reveal_fuzzy"]["location_mode"] = "fuzzy"
    apply_dark_map(modules)
    assert modules["reveal_fuzzy"]["location_mode"] == "off"


def test_incognito_dark_map_has_no_reveal_pins_after_wait() -> None:
    session, clock = _session(
        incognito_preset(
            {
                "head_start": {"enabled": False},
                "signal_loss": {"silence": 60},
            }
        )
    )
    from uuid import uuid4

    hider = uuid4()
    seeker = uuid4()
    session.add_player(hider, "Riley", True)
    session.add_player(seeker, "Jordan", False)
    session.set_role(hider, "hider")
    session.set_role(seeker, "seeker")
    session.start()
    session.record_location(hider, reading(meters(40, 40), clock))
    session.record_location(seeker, reading(meters(80, 40), clock))
    run_for(session, clock, 120)
    assert session.state.reveals == []
    seeker_view = build_view(session, seeker)
    assert seeker_view["reveals"] == []
    assert seeker_view["timers"]["reveal_interval_s"] is None