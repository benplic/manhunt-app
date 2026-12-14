"""Incognito blown cover: sustained over-speed movement pins the hider for everyone."""

from __future__ import annotations

from typing import TYPE_CHECKING, ClassVar

from app.engine.geo import GeoPoint, distance_m
from app.engine.modules.base import BaseModule
from app.engine.modules.effects import add_effect

if TYPE_CHECKING:
    from app.engine.session import GameSession
    from app.engine.state import LocationReading, PlayerState

# Stricter than the 30 m display/rules cutoff in geo.ACCURACY_CUTOFF_M.
BLOWN_COVER_ACCURACY_M = 15.0

# Host pack presets map to sustained speed limits (m/s).
SPEED_THRESHOLDS_MPS: dict[str, float | None] = {
    "speedwalk": 1.6,
    "jog": 2.8,
    "run": 4.0,
    "never": None,
}


class BlownCoverModule(BaseModule):
    module_id: ClassVar[str] = "blown_cover"

    def on_location(self, s: GameSession, p: PlayerState, r: LocationReading) -> None:
        if not self._active():
            return
        if s.state.phase != "active":
            return
        if p.role != "hider" or p.status != "active":
            return
        threshold = self._threshold_mps()
        if threshold is None:
            return
        now = s.state.game_elapsed_s
        if p.blown_cover_until_s is not None and now < p.blown_cover_until_s:
            _store_good_ref(p, r)
            return
        if r.accuracy_m > BLOWN_COVER_ACCURACY_M:
            p.blown_cover_fast_since_at = None
            return
        speed = _speed_mps(p, r)
        _store_good_ref(p, r)
        if speed is None:
            return
        sustain_s = int(self.settings.get("sustain_s", 5))
        if speed > threshold:
            if p.blown_cover_fast_since_at is None:
                p.blown_cover_fast_since_at = r.recorded_at
            elif (r.recorded_at - p.blown_cover_fast_since_at).total_seconds() >= sustain_s:
                _apply_blown_cover(s, p, int(self.settings.get("pin_s", 15)))
        else:
            p.blown_cover_fast_since_at = None

    def _active(self) -> bool:
        preset = str(self.settings.get("preset", "never"))
        if preset == "never":
            return False
        return bool(self.settings.get("enabled", False))

    def _threshold_mps(self) -> float | None:
        preset = str(self.settings.get("preset", "never"))
        return SPEED_THRESHOLDS_MPS.get(preset)


def _speed_mps(player: PlayerState, reading: LocationReading) -> float | None:
    ref_at = player.blown_cover_ref_at
    if ref_at is None or player.blown_cover_ref_lat is None or player.blown_cover_ref_lon is None:
        return None
    elapsed = (reading.recorded_at - ref_at).total_seconds()
    if elapsed <= 0:
        return None
    prev = GeoPoint(lat=player.blown_cover_ref_lat, lon=player.blown_cover_ref_lon)
    dist = distance_m(prev, reading.point)
    return dist / elapsed


def _store_good_ref(player: PlayerState, reading: LocationReading) -> None:
    if reading.accuracy_m > BLOWN_COVER_ACCURACY_M:
        return
    player.blown_cover_ref_lat = reading.lat
    player.blown_cover_ref_lon = reading.lon
    player.blown_cover_ref_at = reading.recorded_at


def _apply_blown_cover(s: GameSession, player: PlayerState, duration_s: int) -> None:
    now = s.state.game_elapsed_s
    player.blown_cover_until_s = now + duration_s
    player.blown_cover_fast_since_at = None
    add_effect(s, owner_id=player.player_id, type="blown_cover", duration_s=duration_s)
    s.emit(
        "blown_cover",
        {"text": f"{player.display_name} blew cover — moving too fast."},
        player_id=player.player_id,
        tone="warning",
    )