"""Blown cover: sustained over-speed pins hiders exactly for everyone."""

from __future__ import annotations

from uuid import uuid4

from app.engine.views import build_view
from app.presets.incognito import INCOGNITO_MODULES, incognito_preset
from app.schemas.modules import SCHEMAS
from tests.engine.helpers import make_session, meters, reading, run_for, two_player_hunt


def _player_location(view: dict, player_id: str) -> dict | None:
    for row in view["players"]:
        if row["player_id"] == str(player_id):
            return row.get("location")
    return None


def test_incognito_preset_enables_blown_cover_run() -> None:
    blown = INCOGNITO_MODULES["blown_cover"]
    assert blown["enabled"] is True
    assert blown["preset"] == "run"


def test_blown_cover_schema_lists_speed_presets() -> None:
    field = SCHEMAS["blown_cover"]["fields"]["preset"]
    assert field["values"] == ["speedwalk", "jog", "run", "never"]
    assert "preset" in SCHEMAS["blown_cover"]["field_order"]


def test_never_preset_disables_speed_pin() -> None:
    session, clock, hider, seeker = two_player_hunt(
        {
            "blown_cover": {"enabled": True, "preset": "never", "sustain_s": 2, "pin_s": 10},
            "head_start": {"enabled": False},
        }
    )
    session.record_location(hider, reading(meters(50, 50), clock))
    for step in range(5):
        clock.advance(1)
        session.record_location(hider, reading(meters(50 + (step + 1) * 10, 50), clock))
    view = build_view(session, seeker)
    assert _player_location(view, hider) is None


def test_single_speed_spike_does_not_pin() -> None:
    session, clock, hider, seeker = two_player_hunt(
        {
            "blown_cover": {"enabled": True, "preset": "run", "sustain_s": 3, "pin_s": 10},
            "head_start": {"enabled": False},
        }
    )
    session.record_location(hider, reading(meters(50, 50), clock))
    clock.advance(1)
    session.record_location(hider, reading(meters(90, 50), clock))
    clock.advance(4)
    session.record_location(hider, reading(meters(91, 50), clock))
    view = build_view(session, seeker)
    assert _player_location(view, hider) is None


def test_sustained_run_pins_hider_for_everyone() -> None:
    session, clock, hider, seeker = two_player_hunt(
        {
            "blown_cover": {"enabled": True, "preset": "run", "sustain_s": 3, "pin_s": 10},
            "reveal_fuzzy": {"location_mode": "off"},
            "head_start": {"enabled": False},
        }
    )
    session.record_location(seeker, reading(meters(10, 10), clock))
    session.record_location(hider, reading(meters(50, 50), clock))
    for step in range(4):
        clock.advance(1)
        session.record_location(hider, reading(meters(50 + (step + 1) * 6, 50), clock))
    seeker_view = build_view(session, seeker)
    hider_view = build_view(session, hider)
    assert _player_location(seeker_view, hider)["kind"] == "exact"
    assert _player_location(hider_view, hider)["kind"] == "exact"
    effect_types = {row["type"] for row in seeker_view["active_effects"]}
    assert "blown_cover" in effect_types


def test_blown_cover_recovers_after_pin_expires() -> None:
    session, clock, hider, seeker = two_player_hunt(
        {
            "blown_cover": {"enabled": True, "preset": "run", "sustain_s": 2, "pin_s": 3},
            "reveal_fuzzy": {"location_mode": "off"},
            "head_start": {"enabled": False},
        }
    )
    session.record_location(hider, reading(meters(50, 50), clock))
    for step in range(3):
        clock.advance(1)
        session.record_location(hider, reading(meters(50 + (step + 1) * 6, 50), clock))
    assert _player_location(build_view(session, seeker), hider) is not None
    run_for(session, clock, 4)
    view = build_view(session, seeker)
    assert _player_location(view, hider) is None


def test_loose_accuracy_ignored_for_blown_cover() -> None:
    session, clock, hider, seeker = two_player_hunt(
        {
            "blown_cover": {"enabled": True, "preset": "run", "sustain_s": 2, "pin_s": 10},
            "head_start": {"enabled": False},
        }
    )
    session.record_location(hider, reading(meters(50, 50), clock, accuracy=5))
    clock.advance(1)
    session.record_location(hider, reading(meters(90, 50), clock, accuracy=20))
    clock.advance(1)
    session.record_location(hider, reading(meters(96, 50), clock, accuracy=20))
    assert _player_location(build_view(session, seeker), hider) is None


def test_incognito_factory_preserves_blown_cover_defaults() -> None:
    preset = incognito_preset()
    assert preset["modules"]["blown_cover"]["enabled"] is True
    assert preset["modules"]["blown_cover"]["preset"] == "run"


def test_classic_without_blown_cover_module_is_inert() -> None:
    session, clock = make_session(overrides={"head_start": {"enabled": False}})
    hider = uuid4()
    seeker = uuid4()
    session.add_player(hider, "Riley", True)
    session.add_player(seeker, "Jordan", False)
    session.set_role(hider, "hider")
    session.set_role(seeker, "seeker")
    session.start()
    session.record_location(hider, reading(meters(50, 50), clock))
    clock.advance(1)
    session.record_location(hider, reading(meters(90, 50), clock))
    assert _player_location(build_view(session, seeker), hider) is None