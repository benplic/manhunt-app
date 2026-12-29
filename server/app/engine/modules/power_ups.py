"""Server-side purchase pipeline. Mirrors iOS PowerUpRules."""

from __future__ import annotations

from typing import TYPE_CHECKING, Any, ClassVar
from uuid import UUID, uuid4

from app.engine.arena import ArenaZone, CircleShape, ZoneKind, clip_arena
from app.engine.blind_lobby import blind_lobby_enabled, identity_visible, record_walkie_reveal
from app.engine.geo import ACCURACY_CUTOFF_M, GeoPoint, contains, distance_m
from app.engine.modules.base import BaseModule, TagClaim
from app.engine.modules.effects import add_effect, has_effect
from app.engine.modules.zone_shrink import advance_shrink_schedule, apply_scheduled_shrink
from app.engine.state import (
    FootprintPoint,
    FootprintTrail,
    LocationReading,
    PlayerState,
    RevealPin,
    TripwireBand,
)
from app.errors import ErrorCode, GameRuleError

if TYPE_CHECKING:
    from app.engine.session import GameSession

# Stealth-kit ids that never ship on Classic unless explicitly enabled in preset.
_INCOGNITO_ONLY_POWER_IDS = frozenset(
    {"scope", "listen", "tripwire", "footprints", "walkie"}
)


def _power_enabled_in_pack(s: GameSession, settings: dict[str, Any], power_id: str) -> bool:
    key = f"{power_id}_enabled"
    if key in settings:
        return bool(settings[key])
    # Incognito preset lists only stealth-kit rows; missing keys stay off.
    if str(s.module_settings("tag_policy").get("method", "qr")) == "uwb_pulse":
        return False
    if power_id in _INCOGNITO_ONLY_POWER_IDS:
        return False
    return True

_POWER_TITLES: dict[str, str] = {
    "ghost": "Ghost",
    "decoy": "Decoy",
    "radar": "Radar",
    "jammer": "Jammer",
    "shield": "Shield",
    "rescue": "Rescue",
    "create_safe": "Create safe",
    "scan": "Scan",
    "tracker": "Tracker",
    "lockdown": "Lockdown",
    "move_safe": "Move safe",
    "shrink_now": "Shrink now",
    "scope": "Scope",
    "listen": "Listen",
    "tripwire": "Tripwire",
    "footprints": "Footprints",
    "walkie": "Walkie-Talkie",
}

CATALOG: dict[str, dict[str, Any]] = {
    "ghost": {"role": "hider", "cost": 20, "duration": None, "cooldown": 20, "needs_target": False},
    "decoy": {
        "role": "hider",
        "cost": 40,
        "duration": None,
        "cooldown": 30,
        "needs_target": True,
        "target": "point",
    },
    "radar": {"role": "hider", "cost": 40, "duration": 20, "cooldown": 40, "needs_target": False},
    "jammer": {"role": "hider", "cost": 55, "duration": 60, "cooldown": 90, "needs_target": False},
    "shield": {"role": "hider", "cost": 70, "duration": 30, "cooldown": 60, "needs_target": False},
    "rescue": {
        "role": "hider",
        "cost": 120,
        "duration": 60,
        "cooldown": 90,
        "needs_target": True,
        "target": "player",
    },
    "create_safe": {
        "role": "hider",
        "cost": 110,
        "duration": 60,
        "cooldown": 90,
        "needs_target": True,
        "target": "point",
    },
    "scan": {"role": "seeker", "cost": 25, "duration": None, "cooldown": 30, "needs_target": False},
    "tracker": {
        "role": "seeker",
        "cost": 50,
        "duration": 180,
        "cooldown": 60,
        "needs_target": False,
    },
    "lockdown": {
        "role": "seeker",
        "cost": 75,
        "duration": 60,
        "cooldown": 120,
        "needs_target": False,
    },
    "move_safe": {
        "role": "seeker",
        "cost": 110,
        "duration": None,
        "cooldown": 90,
        "needs_target": True,
        "target": "zone_point",
    },
    "shrink_now": {
        "role": "seeker",
        "cost": 100,
        "duration": None,
        "cooldown": 120,
        "needs_target": False,
    },
    "scope": {
        "role": "seeker",
        "cost": 50,
        "duration": 60,
        "cooldown": 60,
        "needs_target": False,
    },
    "listen": {
        "role": "hider",
        "cost": 35,
        "duration": 10,
        "cooldown": 45,
        "needs_target": False,
    },
    "tripwire": {
        "role": "hider",
        "cost": 40,
        "duration": 90,
        "cooldown": 30,
        "needs_target": True,
        "target": "point",
    },
    "footprints": {
        "role": "seeker",
        "cost": 45,
        "duration": 30,
        "cooldown": 60,
        "needs_target": False,
        "target": "player_optional",
    },
    "walkie": {
        "role": "hider",
        "cost": 15,
        "duration": None,
        "cooldown": 0,
        "needs_target": False,
        "target": "player_optional",
    },
}


def shield_pulse_block(s: GameSession) -> bool:
    """Incognito Shield blocks one pulse then drops; Classic keeps timed immunity."""
    settings = s.module_settings("power_ups")
    return bool(settings.get("shield_pulse_block", False))


def tracker_allowed(
    reveal: dict[str, Any] | None = None,
    *,
    session: GameSession | None = None,
) -> bool:
    """Tracker is timed hot/cold. Forbid when hints already run always or pins never expire."""
    settings = reveal
    if settings is None:
        if session is None:
            return True
        settings = session.module_settings("reveal_fuzzy")
    mode = str(settings.get("location_mode", "fuzzy"))
    persistence = str(settings.get("persistence", "timed"))
    if mode == "hot_cold":
        return False
    if persistence == "persistent":
        return False
    return True


def resolve_power(s: GameSession, power_id: str) -> dict[str, Any]:
    base = CATALOG.get(power_id)
    if base is None:
        raise GameRuleError(ErrorCode.VALIDATION_FAILED, f"Unknown power-up {power_id}.")
    settings = s.module_settings("power_ups")
    if not bool(settings.get("enabled", True)):
        raise GameRuleError(ErrorCode.WRONG_PHASE, "Power-ups are off.")
    if not _power_enabled_in_pack(s, settings, power_id):
        raise GameRuleError(ErrorCode.WRONG_PHASE, "That power-up is not in this game.")
    if power_id == "tracker" and not tracker_allowed(session=s):
        raise GameRuleError(
            ErrorCode.WRONG_PHASE,
            "Tracker needs timed Fuzzy or Precise location (not Hot/cold or Persistent).",
        )
    if power_id == "walkie" and _hunt_structure(s) != "teams":
        raise GameRuleError(ErrorCode.WRONG_PHASE, "Walkie-Talkie is teams only.")
    spec = dict(base)
    spec["cost"] = int(settings.get(f"{power_id}_cost", base["cost"]))
    if power_id == "rescue":
        spec["duration"] = int(settings.get("rescue_duration", base["duration"]))
    return spec


class PowerUpsModule(BaseModule):
    module_id: ClassVar[str] = "power_ups"

    def on_tick(self, s: GameSession) -> None:
        _expire_created_safe_zones(s)
        _refresh_listen_bands(s)
        _tick_tripwires(s)
        _tick_footprints(s)

    def on_location(self, s: GameSession, p: PlayerState, r: LocationReading) -> None:
        _check_tripwire_crosses(s, p, r)
        _record_footprint_reading(s, p, r)

    def check_tag(self, s: GameSession, claim: TagClaim) -> ErrorCode | None:
        hider = s.state.players.get(claim.hider_id)
        if hider is None:
            return ErrorCode.TARGET_NOT_ACTIVE
        if hider.shield_until_s is not None and s.state.game_elapsed_s < hider.shield_until_s:
            return ErrorCode.TARGET_SHIELDED
        if has_effect(s, "shield", owner_id=claim.hider_id):
            return ErrorCode.TARGET_SHIELDED
        return None


def consume_shield(s: GameSession, player_id) -> None:
    """Drop timed shield on the player after it blocks one pulse."""
    player = s.state.players.get(player_id)
    if player is None:
        return
    player.shield_until_s = None
    live = []
    for effect in s.state.effects:
        if effect.type == "shield" and effect.owner_id == player_id:
            continue
        live.append(effect)
    s.state.effects = live


def apply_purchase(s: GameSession, player_id, power_id: str, **kwargs: Any) -> None:
    spec = resolve_power(s, power_id)
    player = s.state.players[player_id]
    if s.state.phase != "active":
        raise GameRuleError(ErrorCode.WRONG_PHASE)
    if power_id != "walkie" and player.role != spec["role"]:
        raise GameRuleError(ErrorCode.WRONG_ROLE)
    if player.status == "eliminated":
        raise GameRuleError(ErrorCode.ELIMINATED)
    ready_at = player.cooldowns.get(power_id, 0)
    if s.state.game_elapsed_s < ready_at:
        raise GameRuleError(ErrorCode.COOLING_DOWN)
    if player.points < spec["cost"]:
        raise GameRuleError(ErrorCode.INSUFFICIENT_POINTS)
    _require_target(spec, kwargs)
    if power_id == "decoy":
        point = GeoPoint(lat=float(kwargs["lat"]), lon=float(kwargs["lon"]))
        if not contains(point, s.state.arena.boundary):
            raise GameRuleError(ErrorCode.TARGET_OUTSIDE)
        player.decoy_point = point
    elif power_id == "rescue":
        _rescue(s, kwargs)
    elif power_id == "create_safe":
        _create_safe(s, kwargs)
    elif power_id == "move_safe":
        _move_safe(s, kwargs)
    elif power_id == "shrink_now":
        _shrink_now(s)
    player.points -= spec["cost"]
    cooldown = int(spec["cooldown"] or 0)
    player.cooldowns[power_id] = s.state.game_elapsed_s + cooldown
    duration = spec["duration"]
    if power_id == "ghost":
        player.ghost_next_reveal = True
    elif power_id == "radar":
        _arm_timed(s, player_id, "radar", int(duration), on=player)
    elif power_id == "jammer":
        _arm_timed(s, player_id, "jammer", int(duration), on=s.state)
    elif power_id == "shield":
        _arm_timed(s, player_id, "shield", int(duration), on=player)
    elif power_id == "tracker":
        _arm_timed(s, player_id, "tracker", int(duration), on=player)
    elif power_id == "lockdown":
        _arm_timed(s, player_id, "lockdown", int(duration), on=s.state)
    elif power_id == "scan":
        _scan(s, player_id)
    elif power_id == "scope":
        _arm_timed(s, player_id, "scope", int(duration), on=player)
    elif power_id == "listen":
        pu_settings = s.module_settings("power_ups")
        listen_s = int(pu_settings.get("listen_duration", duration or 10))
        _arm_timed(s, player_id, "listen", listen_s, on=player)
        player.listen_nearby_band = _listen_band(s, player_id)
    elif power_id == "tripwire":
        _place_tripwire(s, player_id, kwargs)
    elif power_id == "footprints":
        _start_footprints(s, player_id, kwargs)
    elif power_id == "walkie":
        _activate_walkie(s, player_id, kwargs)
    title = _POWER_TITLES.get(power_id, power_id.replace("_", " ").title())
    s.emit("purchase", {"power": power_id, "text": f"{player.display_name} armed {title}."})
    s._note_input("purchase", {"player_id": str(player_id), "power_id": power_id, **kwargs})


def _arm_timed(
    s: GameSession,
    owner_id,
    effect: str,
    duration_s: int,
    *,
    on: Any,
) -> None:
    """Set `{effect}_until_s` on player or state, then register the timed effect."""
    setattr(on, f"{effect}_until_s", s.state.game_elapsed_s + duration_s)
    add_effect(s, owner_id=owner_id, type=effect, duration_s=duration_s)


def _require_target(spec: dict[str, Any], kwargs: dict[str, Any]) -> None:
    if not spec["needs_target"]:
        if spec.get("target") == "player_optional":
            return
        return
    kind = spec.get("target", "point")
    if kind == "player":
        if kwargs.get("target_player_id") is None:
            raise GameRuleError(ErrorCode.NEEDS_TARGET)
    elif kind == "player_optional":
        return
    elif kind == "zone_point":
        if kwargs.get("zone_id") is None or kwargs.get("lat") is None or kwargs.get("lon") is None:
            raise GameRuleError(ErrorCode.NEEDS_TARGET)
    elif kwargs.get("lat") is None or kwargs.get("lon") is None:
        raise GameRuleError(ErrorCode.NEEDS_TARGET)


def _rescuable(target) -> bool:
    """A converted seeker still hunting, or an eliminated hider.

    Convert tags leave a hider hunting as a seeker, so Rescue turns them back. Eliminate
    tags (Classic default and the PARK42 demo) leave no converted seeker, so Rescue brings
    an eliminated hider back into the hunt instead.
    """
    if target.role == "seeker":
        return target.converted_from_hider and target.status == "active"
    return target.role == "hider" and target.status == "eliminated"


def _rescue(s: GameSession, kwargs: dict[str, Any]) -> None:
    target_id = UUID(str(kwargs["target_player_id"]))
    target = s.state.players.get(target_id)
    if target is None or not _rescuable(target):
        raise GameRuleError(ErrorCode.TARGET_NOT_ACTIVE)
    settings = s.module_settings("power_ups")
    immunity_s = int(settings.get("rescue_duration", CATALOG["rescue"]["duration"]))
    target.role = "hider"
    target.status = "active"
    target.converted_from_hider = False
    # A revived hider must not carry the old out-of-bounds countdown into the next tick.
    target.bounds_phase = "inside"
    target.bounds_remaining_s = None
    target.oob_revealed = False
    target.shield_until_s = s.state.game_elapsed_s + immunity_s
    add_effect(s, owner_id=target_id, type="shield", duration_s=immunity_s)
    s.emit(
        "rescue",
        {"text": f"{target.display_name} was rescued.", "player_id": str(target_id)},
        player_id=target_id,
        tone="success",
    )


def _next_safe_name(zones: list[ArenaZone]) -> str:
    existing = sum(1 for z in zones if z.kind == ZoneKind.SAFE)
    return f"Safe {existing + 1}"


def _create_safe(s: GameSession, kwargs: dict[str, Any]) -> None:
    point = GeoPoint(lat=float(kwargs["lat"]), lon=float(kwargs["lon"]))
    if not contains(point, s.state.arena.boundary):
        raise GameRuleError(ErrorCode.TARGET_OUTSIDE)
    settings = s.module_settings("power_ups")
    radius_m = float(settings.get("create_safe_radius_m", 30))
    zone = ArenaZone(
        id=uuid4(),
        name=_next_safe_name(s.state.arena.zones),
        kind=ZoneKind.SAFE,
        shape=CircleShape(center=point, radius_m=radius_m),
    )
    arena = s.state.arena
    arena.zones = list(arena.zones) + [zone]
    s.state.arena = clip_arena(arena)
    kept = next((z for z in s.state.arena.zones if z.id == zone.id), None)
    if kept is None:
        raise GameRuleError(ErrorCode.TARGET_OUTSIDE, "Safe zone could not fit in the play area.")
    spec = resolve_power(s, "create_safe")
    duration_s = int(spec.get("duration") or 60)
    s.state.created_safe_expires_at[zone.id] = s.state.game_elapsed_s + duration_s
    s.emit(
        "safe_created",
        {
            "text": "A new safe zone appeared.",
            "zone_id": str(zone.id),
            "lat": point.lat,
            "lon": point.lon,
            "radius_m": radius_m,
        },
        tone="info",
    )


def _expire_created_safe_zones(s: GameSession) -> None:
    now = s.state.game_elapsed_s
    expired_ids = [
        zone_id for zone_id, ends_at in s.state.created_safe_expires_at.items() if ends_at <= now
    ]
    if not expired_ids:
        return
    expired_set = set(expired_ids)
    for zone_id in expired_ids:
        s.state.created_safe_expires_at.pop(zone_id, None)
    arena = s.state.arena
    before = len(arena.zones)
    arena.zones = [zone for zone in arena.zones if zone.id not in expired_set]
    if len(arena.zones) < before:
        s.state.arena = arena
        s.emit("safe_expired", {"text": "A temporary safe zone faded."}, tone="info")


def _move_safe(s: GameSession, kwargs: dict[str, Any]) -> None:
    zone_id = UUID(str(kwargs["zone_id"]))
    point = GeoPoint(lat=float(kwargs["lat"]), lon=float(kwargs["lon"]))
    if not contains(point, s.state.arena.boundary):
        raise GameRuleError(ErrorCode.TARGET_OUTSIDE)
    zone = next((z for z in s.state.arena.zones if z.id == zone_id), None)
    if zone is None or zone.kind != ZoneKind.SAFE:
        raise GameRuleError(ErrorCode.VALIDATION_FAILED, "Unknown safe zone.")
    if not isinstance(zone.shape, CircleShape):
        # TODO: translate polygon safe zones when the editor supports live reshape.
        raise GameRuleError(ErrorCode.VALIDATION_FAILED, "Only circle safe zones can move.")
    radius_m = zone.shape.radius_m
    zone.shape = CircleShape(center=point, radius_m=radius_m)
    s.state.arena = clip_arena(s.state.arena)
    kept = next((z for z in s.state.arena.zones if z.id == zone_id), None)
    if kept is None:
        raise GameRuleError(ErrorCode.TARGET_OUTSIDE, "Safe zone could not fit in the play area.")
    s.emit(
        "safe_moved",
        {
            "text": f"{zone.name} moved.",
            "zone_id": str(zone_id),
            "lat": point.lat,
            "lon": point.lon,
            "radius_m": radius_m,
        },
        tone="info",
    )


def _shrink_now(s: GameSession) -> None:
    if not advance_shrink_schedule(s):
        raise GameRuleError(ErrorCode.WRONG_PHASE, "No zone shrink is available.")
    apply_scheduled_shrink(s, emit_warning=False)


def _refresh_listen_bands(s: GameSession) -> None:
    for player in s.state.players.values():
        if has_effect(s, "listen", owner_id=player.player_id):
            player.listen_nearby_band = _listen_band(s, player.player_id)
        elif player.listen_nearby_band is not None:
            player.listen_nearby_band = None


def _listen_band(s: GameSession, viewer_id) -> int:
    """Bucketed count of other active players inside the pulse bubble (GPS)."""
    viewer = s.state.players[viewer_id]
    radius_m = float(s.module_settings("tag_policy").get("radius_m", 3))
    count = 0
    viewer_fix = viewer.location
    for other in s.state.players.values():
        if other.player_id == viewer_id or other.status != "active":
            continue
        other_fix = other.location or other.last_precise
        if viewer_fix is None or other_fix is None:
            continue
        if (
            viewer_fix.accuracy_m > ACCURACY_CUTOFF_M
            or other_fix.accuracy_m > ACCURACY_CUTOFF_M
        ):
            continue
        if distance_m(viewer_fix.point, other_fix.point) > radius_m:
            continue
        count += 1
    if count >= 2:
        return 2
    return count


def _tripwire_settings(s: GameSession) -> dict[str, Any]:
    return s.module_settings("power_ups")


def _place_tripwire(s: GameSession, owner_id, kwargs: dict[str, Any]) -> None:
    settings = _tripwire_settings(s)
    max_active = int(settings.get("tripwire_max_active", 2))
    owned = [w for w in s.state.tripwires if w.owner_id == owner_id]
    if len(owned) >= max_active:
        raise GameRuleError(ErrorCode.VALIDATION_FAILED, "Too many tripwires active.")
    point = GeoPoint(lat=float(kwargs["lat"]), lon=float(kwargs["lon"]))
    if not contains(point, s.state.arena.boundary):
        raise GameRuleError(ErrorCode.TARGET_OUTSIDE)
    duration = int(settings.get("tripwire_duration", CATALOG["tripwire"]["duration"] or 90))
    inner_m = float(settings.get("tripwire_inner_m", 4))
    outer_m = float(settings.get("tripwire_outer_m", 12))
    s.state.tripwires.append(
        TripwireBand(
            wire_id=uuid4(),
            owner_id=owner_id,
            lat=point.lat,
            lon=point.lon,
            inner_radius_m=inner_m,
            outer_radius_m=outer_m,
            expires_at_game_s=s.state.game_elapsed_s + duration,
        )
    )


def _tick_tripwires(s: GameSession) -> None:
    now = s.state.game_elapsed_s
    live: list[TripwireBand] = []
    for wire in s.state.tripwires:
        owner = s.state.players.get(wire.owner_id)
        if owner is None:
            continue
        if owner.bounds_phase != "inside":
            continue
        if wire.expires_at_game_s > now:
            live.append(wire)
    s.state.tripwires = live


def _in_tripwire_band(wire: TripwireBand, reading: LocationReading) -> bool:
    center = GeoPoint(lat=wire.lat, lon=wire.lon)
    dist = distance_m(center, reading.point)
    return wire.inner_radius_m <= dist <= wire.outer_radius_m


def _tripwire_crosser_ok(s: GameSession, owner_id, crosser: PlayerState) -> bool:
    if crosser.player_id == owner_id or crosser.status != "active":
        return False
    owner = s.state.players.get(owner_id)
    if owner is None or owner.status != "active":
        return False
    if owner.role == crosser.role and owner.role not in {"unassigned"}:
        return False
    if owner.role == "unassigned" or crosser.role == "unassigned":
        return False
    return owner.role != crosser.role


def _check_tripwire_crosses(s: GameSession, mover: PlayerState, reading: LocationReading) -> None:
    if mover.status != "active":
        return
    for wire in s.state.tripwires:
        inside_now = _in_tripwire_band(wire, reading)
        was_inside = mover.player_id in wire.inside_player_ids
        if inside_now:
            wire.inside_player_ids.add(mover.player_id)
        else:
            wire.inside_player_ids.discard(mover.player_id)
        if not inside_now or was_inside:
            continue
        if mover.player_id in wire.tripped_player_ids:
            continue
        if not _tripwire_crosser_ok(s, wire.owner_id, mover):
            continue
        wire.tripped_player_ids.add(mover.player_id)
        owner = s.state.players.get(wire.owner_id)
        if owner is not None:
            owner.tripwire_alert = {
                "anonymous": True,
                "expires_at_game_s": s.state.game_elapsed_s + 15,
            }


def _resolve_footprint_target(s: GameSession, seeker_id, kwargs: dict[str, Any]) -> UUID:
    raw = kwargs.get("target_player_id")
    if raw is not None:
        target_id = UUID(str(raw))
        target = s.state.players.get(target_id)
        if target is None or target.status != "active":
            raise GameRuleError(ErrorCode.TARGET_NOT_ACTIVE)
        if target.player_id == seeker_id:
            raise GameRuleError(ErrorCode.NEEDS_TARGET)
        return target_id
    seeker = s.state.players[seeker_id]
    preset = s.state.preset
    blind = blind_lobby_enabled(preset)
    candidates: list[tuple[float, UUID]] = []
    seeker_fix = seeker.location or seeker.last_precise
    for other in s.state.players.values():
        if other.player_id == seeker_id or other.status != "active":
            continue
        if blind and identity_visible(preset, seeker, other):
            continue
        if not blind and other.role == seeker.role and seeker.role != "unassigned":
            continue
        fix = other.location or other.last_precise
        if seeker_fix is None or fix is None:
            dist = float("inf")
        else:
            dist = distance_m(seeker_fix.point, fix.point)
        candidates.append((dist, other.player_id))
    if not candidates:
        raise GameRuleError(ErrorCode.NEEDS_TARGET)
    candidates.sort(key=lambda item: (item[0], str(item[1])))
    return candidates[0][1]


def _start_footprints(s: GameSession, seeker_id, kwargs: dict[str, Any]) -> None:
    settings = _tripwire_settings(s)
    target_id = _resolve_footprint_target(s, seeker_id, kwargs)
    window_s = int(settings.get("footprints_window_s", CATALOG["footprints"]["duration"] or 30))
    s.state.footprint_trails = [
        t for t in s.state.footprint_trails if t.owner_id != seeker_id
    ]
    s.state.footprint_trails.append(
        FootprintTrail(
            owner_id=seeker_id,
            target_id=target_id,
            expires_at_game_s=s.state.game_elapsed_s + window_s,
        )
    )


def _tick_footprints(s: GameSession) -> None:
    now = s.state.game_elapsed_s
    window_s = int(_tripwire_settings(s).get("footprints_window_s", 30))
    cutoff = now - window_s
    live: list[FootprintTrail] = []
    for trail in s.state.footprint_trails:
        target = s.state.players.get(trail.target_id)
        if target is None or target.status == "signal_lost":
            continue
        if trail.expires_at_game_s <= now:
            continue
        trail.points = [p for p in trail.points if p.recorded_at_game_s >= cutoff]
        live.append(trail)
    s.state.footprint_trails = live


def _record_footprint_reading(
    s: GameSession, mover: PlayerState, reading: LocationReading
) -> None:
    now = s.state.game_elapsed_s
    for trail in s.state.footprint_trails:
        if trail.target_id != mover.player_id or trail.expires_at_game_s <= now:
            continue
        trail.points.append(
            FootprintPoint(
                lat=reading.lat,
                lon=reading.lon,
                recorded_at_game_s=now,
            )
        )


def footprint_trail_for(s: GameSession, viewer_id) -> dict[str, Any] | None:
    now = s.state.game_elapsed_s
    for trail in s.state.footprint_trails:
        if trail.owner_id != viewer_id or trail.expires_at_game_s <= now:
            continue
        target = s.state.players.get(trail.target_id)
        if target is None or target.status == "signal_lost":
            return None
        viewer = s.state.players[viewer_id]
        target_name = display_name_for_view(s, viewer, target)
        return {
            "target_name": target_name,
            "points": [
                {"lat": p.lat, "lon": p.lon, "age_s": max(0, now - p.recorded_at_game_s)}
                for p in trail.points
            ],
        }
    return None


def display_name_for_view(s: GameSession, viewer: PlayerState, player: PlayerState) -> str:
    from app.engine.blind_lobby import display_name_for

    return display_name_for(s.state.preset, s.state, viewer, player)


def _scan(s: GameSession, seeker_id) -> None:
    settings = s.module_settings("power_ups")
    radius_m = float(settings.get("scan_radius_m", 30))
    pin_count = max(1, int(settings.get("scan_count", 1)))
    hiders = [
        p
        for p in s.state.players.values()
        if p.role == "hider" and p.status == "active" and (p.last_precise or p.location)
    ]
    if not hiders:
        return
    picks = s.rng.sample(hiders, min(pin_count, len(hiders)))
    for target in picks:
        reading = target.last_precise or target.location
        assert reading is not None
        s.state.reveals.append(
            RevealPin(
                reveal_id=uuid4(),
                player_id=target.player_id,
                lat=reading.lat,
                lon=reading.lon,
                radius_m=radius_m,
                expires_at_game_s=s.state.game_elapsed_s + 10,
            )
        )


def _hunt_structure(s: GameSession) -> str:
    return str(s.module_settings("roles").get("hunt_structure", "teams"))


def _walkie_radius_m(s: GameSession) -> float:
    return float(s.module_settings("tag_policy").get("radius_m", 3))


def _walkie_near_ok(s: GameSession, player_a: PlayerState, player_b: PlayerState) -> bool:
    radius_m = _walkie_radius_m(s)
    fix_a = player_a.location or player_a.last_precise
    fix_b = player_b.location or player_b.last_precise
    if fix_a is None or fix_b is None:
        return False
    if fix_a.accuracy_m > ACCURACY_CUTOFF_M or fix_b.accuracy_m > ACCURACY_CUTOFF_M:
        return False
    return distance_m(fix_a.point, fix_b.point) <= radius_m


def _activate_walkie(s: GameSession, player_id, kwargs: dict[str, Any]) -> None:
    player = s.state.players[player_id]
    target_raw = kwargs.get("target_player_id")
    now = s.state.game_elapsed_s
    if target_raw is not None:
        target_id = UUID(str(target_raw))
        partner = s.state.players.get(target_id)
        if partner is None or partner.status != "active" or target_id == player_id:
            raise GameRuleError(ErrorCode.TARGET_NOT_ACTIVE)
        if target_id in player.walkie_linked:
            raise GameRuleError(ErrorCode.WRONG_PHASE, "Already linked on walkie.")
        armed_until = partner.walkie_armed_until_s
        if armed_until is None or armed_until <= now:
            raise GameRuleError(ErrorCode.WRONG_PHASE, "Partner is not on walkie.")
        if not _walkie_near_ok(s, player, partner):
            raise GameRuleError(ErrorCode.NOT_IN_RANGE)
        _complete_walkie_link(s, player_id, target_id)
        return
    player.walkie_armed_until_s = now + int(
        s.module_settings("power_ups").get("walkie_arm_s", 45)
    )


def _complete_walkie_link(s: GameSession, player_a_id, player_b_id) -> None:
    a = s.state.players[player_a_id]
    b = s.state.players[player_b_id]
    a.walkie_linked.add(player_b_id)
    b.walkie_linked.add(player_a_id)
    a.walkie_armed_until_s = None
    b.walkie_armed_until_s = None
    record_walkie_reveal(s.state.preset, s.state, player_a_id, player_b_id)
    s.emit(
        "walkie_linked",
        {
            "text": "Walkie-Talkie linked.",
            "player_ids": [str(player_a_id), str(player_b_id)],
        },
        tone="info",
    )
