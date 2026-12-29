"""Mutable in-memory session state. Timers use game_elapsed_s except signal-loss."""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import datetime
from typing import Any
from uuid import UUID

from app.engine.arena import Arena
from app.engine.geo import GeoPoint


@dataclass
class LocationReading:
    lat: float
    lon: float
    accuracy_m: float
    recorded_at: datetime
    battery: float | None = None
    flag: str = "normal"

    @property
    def point(self) -> GeoPoint:
        return GeoPoint(lat=self.lat, lon=self.lon)


@dataclass
class TripwireBand:
    wire_id: UUID
    owner_id: UUID
    lat: float
    lon: float
    inner_radius_m: float
    outer_radius_m: float
    expires_at_game_s: int
    # Crossers who already triggered this wire (one alert each).
    tripped_player_ids: set[UUID] = field(default_factory=set)
    # Players currently inside the annulus (for enter detection).
    inside_player_ids: set[UUID] = field(default_factory=set)


@dataclass
class FootprintPoint:
    lat: float
    lon: float
    recorded_at_game_s: int


@dataclass
class FootprintTrail:
    owner_id: UUID
    target_id: UUID
    expires_at_game_s: int
    points: list[FootprintPoint] = field(default_factory=list)


@dataclass
class RevealPin:
    reveal_id: UUID
    player_id: UUID
    lat: float
    lon: float
    radius_m: float
    expires_at_game_s: int


@dataclass
class Banner:
    banner_id: UUID
    tone: str
    title: str
    detail: str
    player_id: UUID | None = None


@dataclass
class Effect:
    effect_id: UUID
    owner_id: UUID
    target_id: UUID | None
    type: str
    expires_at_game_s: int | None
    payload: dict[str, Any] = field(default_factory=dict)


@dataclass
class PlayerState:
    player_id: UUID
    display_name: str
    is_host: bool
    role: str = "unassigned"
    status: str = "active"
    # True after tag_policy convert: a former hider now hunting as seeker.
    converted_from_hider: bool = False
    points: int = 0
    points_earned: int = 0
    # Successful eliminate tags (pulse or QR) for FFA / Assigned Targets scoring.
    eliminations: int = 0
    # Game second when status became eliminated; used for survival tiebreaks.
    eliminated_at_game_s: int | None = None
    location: LocationReading | None = None
    last_precise: LocationReading | None = None
    bounds_phase: str = "inside"
    bounds_remaining_s: int | None = None
    oob_revealed: bool = False
    floor_id: str | None = None
    rel_alt_m: float | None = None
    floor_phase: str = "inside"
    floor_remaining_s: int | None = None
    wrong_floor_revealed: bool = False
    safe_zone_id: UUID | None = None
    safe_remaining_s: int | None = None
    safe_expired: bool = False
    safe_cooldown_until_s: int | None = None
    last_location_at: datetime | None = None
    # When flag=reset last replaced the pin. A second reset inside 60s is a normal move.
    last_location_reset_at: datetime | None = None
    ghost_next_reveal: bool = False
    decoy_point: GeoPoint | None = None
    shield_until_s: int | None = None
    radar_until_s: int | None = None
    jammer_until_s: int | None = None
    tracker_until_s: int | None = None
    scope_until_s: int | None = None
    listen_until_s: int | None = None
    # While Listen is active: 0, 1, or 2 meaning 2+ others in the UWB bubble.
    listen_nearby_band: int | None = None
    # Set when someone trips this player's wire; private to owner in build_view.
    tripwire_alert: dict[str, Any] | None = None
    lockdown_until_s: int | None = None
    taunt_until_s: int | None = None
    # Game second when another taunt is allowed. Separate from the reveal window.
    taunt_cooldown_until_s: int | None = None
    blown_cover_until_s: int | None = None
    # Wall time when consecutive over-threshold samples started (not game seconds).
    blown_cover_fast_since_at: datetime | None = None
    blown_cover_ref_lat: float | None = None
    blown_cover_ref_lon: float | None = None
    blown_cover_ref_at: datetime | None = None
    # Game second when the next UWB pulse is allowed. None means ready now.
    # A rejected in-bubble pulse sets this; a successful pulse clears it.
    pulse_ready_at_s: int | None = None
    # Nearby Interaction discovery token from this phone. Not logged or persisted.
    uwb_token: str | None = None
    cooldowns: dict[str, int] = field(default_factory=dict)
    close_near_since_s: int | None = None
    last_survival_award_s: int = 0
    hint: dict[str, Any] | None = None
    # Game second when the current hint was published. None means "recompute".
    hint_at_s: int | None = None
    hint_until_s: int | None = None
    battery: float | None = None
    # Consecutive accurate in-spawn location fixes. Spawn lock needs 2 before counting.
    spawn_in_streak: int = 0
    # Blind Lobby: player ids whose display names this viewer may see after a tag they joined.
    blind_lobby_known: set[UUID] = field(default_factory=set)
    # Walkie-Talkie: pending mutual-activate window ends at this game second.
    walkie_armed_until_s: int | None = None
    # Walkie-Talkie: permanent name + location share for the rest of the hunt.
    walkie_linked: set[UUID] = field(default_factory=set)
    # Assigned Targets hunt structure: whom this player may pulse-tag next.
    current_target_id: UUID | None = None


@dataclass
class WinResult:
    winner: str
    reason: str
    ended_at: datetime | None = None


@dataclass
class GameState:
    game_id: UUID
    join_code: str
    arena: Arena
    preset: dict[str, Any]
    seed: int
    phase: str = "lobby"
    paused_from: str | None = None
    game_elapsed_s: int = 0
    phase_remaining_s: int | None = None
    # Sample lobby countdown. The realtime loop writes it; the engine does not.
    lobby_starts_in_s: int | None = None
    time_limit_remaining_s: int | None = None
    players: dict[UUID, PlayerState] = field(default_factory=dict)
    tripwires: list[TripwireBand] = field(default_factory=list)
    footprint_trails: list[FootprintTrail] = field(default_factory=list)
    reveals: list[RevealPin] = field(default_factory=list)
    # Seeker pins for hiders. Separate from `reveals` so the two intervals do not share a list.
    seeker_reveals: list[RevealPin] = field(default_factory=list)
    banners: list[Banner] = field(default_factory=list)
    result: WinResult | None = None
    next_seq: int = 1
    # Counts random role shuffles. Replay re-applies the same inputs, so it rebuilds the count.
    roles_shuffle_seq: int = 0
    last_reveal_at_s: int | None = None
    # Game second of the last seeker pulse. Independent of last_reveal_at_s.
    last_seeker_reveal_at_s: int | None = None
    qr_by_hider: dict[UUID, tuple[str, datetime]] = field(default_factory=dict)
    effects: list[Effect] = field(default_factory=list)
    event_log: list = field(default_factory=list)
    last_tag: dict[str, Any] | None = None
    safety_needs_ack: bool = False
    lockdown_until_s: int | None = None
    jammer_until_s: int | None = None
    inputs: list[dict[str, Any]] = field(default_factory=list)
    initial_radius_m: float | None = None
    last_zone_warned_step: int = 0
    # Extra seconds added to zone_shrink_schedule elapsed (Shrink Now).
    zone_shrink_ahead_s: int = 0
    # create_safe zones: game second when each temporary safe circle is removed from the arena.
    created_safe_expires_at: dict[UUID, int] = field(default_factory=dict)
