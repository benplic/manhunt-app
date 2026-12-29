"""Per-player filtered state. This is the anti-cheat boundary."""

from __future__ import annotations

from uuid import UUID

from app.engine.arena import ZoneKind, arena_to_dict
from app.engine.blind_lobby import blind_lobby_enabled, display_name_for, identity_visible
from app.engine.geo import ACCURACY_CUTOFF_M, GeoPoint, distance_m
from app.engine.modules.effects import has_effect
from app.engine.modules.head_start import spawn_clock_held
from app.engine.modules.zone_policy import safe_zones_active
from app.engine.modules.zone_shrink import zone_shrink_schedule
from app.engine.session import GameSession
from app.engine.state import PlayerState
from app.engine.uwb import select_uwb_peers

# Incognito lobby only. iOS shows: "You may be too close to someone..."
# No penalty, no other-player name, no map pins.
_LOBBY_PROXIMITY_WARNING_M = 5.0


def has_listen_effect(session: GameSession, viewer_id: UUID) -> bool:
    return has_effect(session, "listen", owner_id=viewer_id)


def _tripwire_alert_for(session: GameSession, viewer: PlayerState) -> dict | None:
    alert = viewer.tripwire_alert
    if not alert:
        return None
    expires = alert.get("expires_at_game_s")
    if expires is not None and session.state.game_elapsed_s >= int(expires):
        viewer.tripwire_alert = None
        return None
    return alert


def _listen_nearby_for(session: GameSession, viewer: PlayerState) -> int | None:
    if not has_listen_effect(session, viewer.player_id):
        return None
    from app.engine.modules.power_ups import _listen_band

    return _listen_band(session, viewer.player_id)


def _you_assigned_target(session: GameSession, viewer: PlayerState) -> dict[str, str]:
    """Expose ring target on ``you`` for Assigned Targets hunt structure."""
    structure = str(session.module_settings("roles").get("hunt_structure", "teams"))
    if structure != "assigned_targets":
        return {}
    target_id = viewer.current_target_id
    if target_id is None:
        return {}
    if session.state.phase not in {"head_start", "active", "paused"}:
        return {}
    return {"current_target_id": str(target_id)}


def _footprints_for(session: GameSession, viewer: PlayerState) -> dict | None:
    from app.engine.modules.power_ups import footprint_trail_for

    return footprint_trail_for(session, viewer.player_id)


def build_view(
    session: GameSession,
    viewer_id: UUID,
    *,
    demo_controls_enabled: bool = True,
) -> dict:
    state = session.state
    viewer = state.players[viewer_id]
    players = [
        _player_row(session, viewer, player) for player in state.players.values()
    ]
    reveal_settings = session.module_settings("reveal_fuzzy")
    seeker_reveal_settings = session.module_settings("reveal_seekers")
    # Dark (location_mode off) never ships hunt pins, even if a tick left one behind.
    hider_pins_off = str(reveal_settings.get("location_mode", "fuzzy")) == "off"
    seeker_pins_off = str(seeker_reveal_settings.get("location_mode", "off")) == "off"
    reveals: list[dict] = []
    if not hider_pins_off:
        reveals = [
            _reveal_row(session, viewer, pin)
            for pin in state.reveals
            if viewer.role == "seeker" or pin.player_id == viewer_id
        ]
    # Seeker pins are for hiders. Seekers keep seeing only hider pins.
    if viewer.role == "hider" and not seeker_pins_off:
        reveals.extend(_reveal_row(session, viewer, pin) for pin in state.seeker_reveals)
    you_safe = None
    if viewer.safe_zone_id is not None:
        you_safe = {
            "zone_id": str(viewer.safe_zone_id),
            "remaining_s": viewer.safe_remaining_s,
        }
    result = None
    if state.result is not None:
        result = {
            "winner": state.result.winner,
            "reason": state.result.reason,
            "ended_at": state.result.ended_at.isoformat() if state.result.ended_at else None,
        }
    seeker_lock, spawn_lock = _spawn_lock(session, viewer_id)
    now = state.game_elapsed_s
    taunt_ready = viewer.taunt_cooldown_until_s
    taunt_cooldown_s = max(0, taunt_ready - now) if taunt_ready is not None else 0
    cooldowns = {
        power_id: max(0, ready_at - now)
        for power_id, ready_at in viewer.cooldowns.items()
        if ready_at > now
    }
    view: dict = {
        "game_id": str(state.game_id),
        "join_code": state.join_code,
        "phase": state.phase,
        "tag_method": str(session.module_settings("tag_policy").get("method", "qr")),
        "seeker_lock": seeker_lock,
        "spawn_lock": spawn_lock,
        "phase_remaining_s": state.phase_remaining_s,
        "lobby_starts_in_s": state.lobby_starts_in_s,
        "game_elapsed_s": state.game_elapsed_s,
        "time_limit_remaining_s": state.time_limit_remaining_s,
        "timers": _build_timers(session),
        "you": {
            "player_id": str(viewer.player_id),
            "role": viewer.role,
            "status": viewer.status,
            "is_host": viewer.is_host,
            "bounds": {
                "phase": viewer.bounds_phase,
                "remaining_s": viewer.bounds_remaining_s,
            },
            "floor_id": viewer.floor_id,
            "floor": {
                "phase": viewer.floor_phase,
                "remaining_s": viewer.floor_remaining_s,
            },
            "safe_zone": you_safe,
            "points": viewer.points,
            "points_earned": viewer.points_earned,
            "hint": viewer.hint,
            "effects": _effects_for(state, viewer),
            # Remaining seconds for effects on you (including shared lockdown).
            "effect_remaining": _effect_remaining_for(state, viewer),
            "cooldowns": cooldowns,
            "taunt_cooldown_s": taunt_cooldown_s,
            "taunt_enabled": bool(session.module_settings("points").get("taunt_enabled", True)),
            "proximity_warning": _lobby_proximity_warning(session, viewer),
            "listen_nearby": _listen_nearby_for(session, viewer),
            "tripwire_alert": _tripwire_alert_for(session, viewer),
            "footprints": _footprints_for(session, viewer),
            **_you_assigned_target(session, viewer),
        },
        "arena": _arena_for_view(session),
        "players": players,
        "player_count": len(state.players),
        "blind_lobby": blind_lobby_enabled(state.preset),
        # Rule config, not a secret. Clients hide role labels for ffa / assigned_targets.
        "hunt_structure": str(session.module_settings("roles").get("hunt_structure", "teams")),
        "map_mode": str(session.module_settings("map_mode").get("mode", "periodic")),
        # Bumps on every role shuffle so every client can announce it, host and players alike.
        "roles_shuffle_seq": state.roles_shuffle_seq,
        "reveals": reveals,
        "banners": [
            {
                "banner_id": str(b.banner_id),
                "tone": b.tone,
                "title": b.title,
                "detail": b.detail,
                "player_id": str(b.player_id) if b.player_id else None,
            }
            for b in state.banners
        ],
        # Public timed effects (shield, lockdown, …) so every role can show a countdown.
        "active_effects": _active_effects(session, viewer),
        "result": result,
        "power_ups": _power_ups_for(session, viewer),
        "demo": _build_demo(session, viewer, demo_controls_enabled=demo_controls_enabled),
    }
    if peers := _uwb_peers_for_view(session, viewer_id):
        view["uwb_peers"] = peers
    return view


def _uwb_peers_for_view(session: GameSession, viewer_id: UUID) -> list[dict[str, str]] | None:
    """Closest opposite-role NI tokens during Incognito hunt phases only."""
    if not _is_incognito(session):
        return None
    if session.state.phase not in {"head_start", "active"}:
        return None
    selected = select_uwb_peers(session.state.players.values())
    peers = selected.get(viewer_id)
    if not peers:
        return None
    return peers


def _floor_id_row(
    session: GameSession, viewer: PlayerState, player: PlayerState
) -> dict[str, str | None]:
    """Expose floor_id only when the viewer would see this player's map pin."""
    if player.player_id == viewer.player_id:
        return {"floor_id": player.floor_id}
    if _visible_location(session, viewer, player) is not None:
        return {"floor_id": player.floor_id}
    return {}


def _player_row(session: GameSession, viewer: PlayerState, player: PlayerState) -> dict:
    # Incognito secrecy contract: other players' role is JSON null (Python None).
    # The viewer still gets their own role on you.role and on their own row.
    # Classic ignores show_roles_globally and keeps labels. A missing flag means show.
    state = session.state
    role = player.role
    if _hide_other_role(session, viewer, player):
        role = None
    return {
        "player_id": str(player.player_id),
        "display_name": display_name_for(state.preset, state, viewer, player),
        # Wired for clients; photo upload is intentionally not shipped yet.
        "avatar_url": None,
        "role": role,
        "status": player.status,
        "is_host": player.is_host,
        "points": player.points,
        "points_earned": player.points_earned,
        # Hiders need this to pick a Rescue target; seekers gain nothing sensitive.
        "converted_from_hider": bool(player.converted_from_hider),
        "location": _visible_location(session, viewer, player),
        **_floor_id_row(session, viewer, player),
    }


def _is_incognito(session: GameSession) -> bool:
    tag_method = str(session.module_settings("tag_policy").get("method", "qr"))
    preset_id = str(session.state.preset.get("id", ""))
    return tag_method == "uwb_pulse" or preset_id == "incognito"


def _hide_other_role(session: GameSession, viewer: PlayerState, player: PlayerState) -> bool:
    """True when this row must omit role for Incognito secrecy."""
    if player.player_id == viewer.player_id:
        return False
    preset = session.state.preset
    if blind_lobby_enabled(preset) and not identity_visible(preset, viewer, player):
        return True
    roles = session.module_settings("roles")
    if not _is_incognito(session):
        return False
    # Free-for-all and Assigned Targets (ring) have no teams, so role labels carry no meaning.
    # Never expose them, even with show_roles_globally on.
    if str(roles.get("hunt_structure", "teams")) != "teams":
        return True
    if roles.get("show_roles_globally", True) is not False:
        return False
    # Everyone is blind in the lobby, the host included when they play. Teammate labels
    # appear only once the hunt is under way.
    if session.state.phase == "lobby":
        return True
    if roles.get("teammates_know_teams", True) is not False:
        # Teammates share a role label; unassigned is not a team.
        if (
            viewer.role == player.role
            and viewer.role != "unassigned"
            and player.role != "unassigned"
        ):
            return False
    return True


def _lobby_proximity_warning(session: GameSession, viewer: PlayerState) -> bool:
    state = session.state
    if state.phase != "lobby" or not _is_incognito(session):
        return False
    viewer_fix = viewer.location or viewer.last_precise
    if viewer_fix is None or viewer_fix.accuracy_m > ACCURACY_CUTOFF_M:
        return False
    here = GeoPoint(lat=viewer_fix.lat, lon=viewer_fix.lon)
    for other in state.players.values():
        if other.player_id == viewer.player_id:
            continue
        other_fix = other.location or other.last_precise
        if other_fix is None or other_fix.accuracy_m > ACCURACY_CUTOFF_M:
            continue
        there = GeoPoint(lat=other_fix.lat, lon=other_fix.lon)
        if distance_m(here, there) <= _LOBBY_PROXIMITY_WARNING_M:
            return True
    return False


def _reveal_row(session: GameSession, viewer: PlayerState, pin) -> dict:
    state = session.state
    player = state.players.get(pin.player_id)
    name = ""
    if player is not None:
        name = display_name_for(state.preset, state, viewer, player)
    return {
        "reveal_id": str(pin.reveal_id),
        "player_id": str(pin.player_id),
        "lat": pin.lat,
        "lon": pin.lon,
        "radius_m": pin.radius_m,
        "expires_in_s": max(0, pin.expires_at_game_s - state.game_elapsed_s),
        "display_name": name,
    }


# Effects every viewer may see with a countdown. Keep this tight: attributed
# jammer/taunt would leak tactics seekers did not already have. Radar/tracker
# stay owner-only via you.effects.
_PUBLIC_EFFECT_TYPES = frozenset({"shield", "lockdown", "blown_cover"})


def _effects_for(state, viewer: PlayerState) -> list[str]:
    """Owner effects plus shared lockdown so every phone can fade safe zones."""
    owned = [e.type for e in state.effects if e.owner_id == viewer.player_id]
    if state.lockdown_until_s is not None and "lockdown" not in owned:
        owned.append("lockdown")
    return owned


def _remaining_s(effect, now: int) -> int:
    if effect.expires_at_game_s is None:
        return 0
    return max(0, int(effect.expires_at_game_s) - now)


def _effect_remaining_for(state, viewer: PlayerState) -> dict[str, int]:
    """Map effect type → seconds left for effects listed on you.effects."""
    now = state.game_elapsed_s
    remaining: dict[str, int] = {}
    for effect in state.effects:
        left = _remaining_s(effect, now)
        if left <= 0:
            continue
        if effect.owner_id == viewer.player_id:
            remaining[effect.type] = max(remaining.get(effect.type, 0), left)
        elif effect.type == "lockdown":
            remaining["lockdown"] = max(remaining.get("lockdown", 0), left)
    if state.lockdown_until_s is not None and "lockdown" not in remaining:
        # Tick keeps lockdown_until_s as now+1 while an effect is live.
        left = max(0, int(state.lockdown_until_s) - now)
        if left > 0:
            remaining["lockdown"] = left
    return remaining


def _active_effects(session: GameSession, viewer: PlayerState) -> list[dict]:
    """Timed effects visible on the HUD. Owner always sees own; everyone sees public types."""
    state = session.state
    now = state.game_elapsed_s
    rows: list[dict] = []
    for effect in state.effects:
        left = _remaining_s(effect, now)
        if left <= 0:
            continue
        if effect.type not in _PUBLIC_EFFECT_TYPES and effect.owner_id != viewer.player_id:
            continue
        owner = state.players.get(effect.owner_id)
        owner_name = ""
        if owner is not None:
            owner_name = display_name_for(state.preset, state, viewer, owner)
        rows.append(
            {
                "type": effect.type,
                "owner_id": str(effect.owner_id),
                "display_name": owner_name,
                "remaining_s": left,
            }
        )
    return rows


def _arena_for_view(session: GameSession) -> dict:
    packed = arena_to_dict(session.state.arena)
    if safe_zones_active(session):
        return packed
    packed["zones"] = [zone for zone in packed["zones"] if zone["kind"] != ZoneKind.SAFE]
    return packed


def _power_ups_for(session: GameSession, viewer: PlayerState) -> list[dict]:
    from app.engine.modules.power_ups import CATALOG, tracker_allowed

    settings = session.module_settings("power_ups")
    if not bool(settings.get("enabled", True)):
        return []
    titles = {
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
    tracker_ok = tracker_allowed(session=session)
    hunt_structure = str(session.module_settings("roles").get("hunt_structure", "teams"))
    rows = []
    for power_id, base in CATALOG.items():
        if power_id == "walkie":
            if hunt_structure != "teams":
                continue
        elif base["role"] != viewer.role:
            continue
        from app.engine.modules.power_ups import _power_enabled_in_pack

        if not _power_enabled_in_pack(session, settings, power_id):
            continue
        # Still list a forbidden Tracker so the dock can grey it with a clear denial.
        available = True
        if power_id == "tracker" and not tracker_ok:
            available = False
        row_role = viewer.role if power_id == "walkie" else base["role"]
        rows.append(
            {
                "id": power_id,
                "title": titles[power_id],
                "cost": int(settings.get(f"{power_id}_cost", base["cost"])),
                "role": row_role,
                "available": available,
            }
        )
    return rows


def _build_demo(
    session: GameSession,
    viewer: PlayerState,
    *,
    demo_controls_enabled: bool,
) -> dict | None:
    demo = session.demo
    if demo is None:
        return None
    bots = []
    for bot_id in demo.bot_ids:
        bot = session.state.players.get(bot_id)
        if bot is None:
            continue
        bots.append(
            {
                "player_id": str(bot.player_id),
                "display_name": bot.display_name,
                "role": bot.role,
                "status": bot.status,
                "mode": demo.bot_modes.get(bot_id, "auto"),
            }
        )
    vloc = viewer.location
    return {
        "speed": demo.speed,
        "lobby_hold": demo.lobby_hold,
        "seeker_lock": str(session.module_settings("head_start").get("seeker_lock", "locked_map")),
        "controls_enabled": bool(demo_controls_enabled and viewer.is_host),
        "virtual_location": {"lat": vloc.lat, "lon": vloc.lon} if vloc is not None else None,
        "bots_frozen": demo.bots_frozen,
        "bots": bots,
    }


def _visible_location(session: GameSession, viewer: PlayerState, other: PlayerState) -> dict | None:
    state = session.state
    if state.phase == "lobby":
        return None
    loc = other.last_precise or other.location
    if loc is None:
        return None

    def pack(kind: str) -> dict:
        return {
            "lat": loc.lat,
            "lon": loc.lon,
            "accuracy_m": loc.accuracy_m,
            "at": loc.recorded_at.isoformat(),
            "kind": kind,
        }

    if other.player_id == viewer.player_id:
        return pack("exact")
    if state.phase == "ended":
        return pack("last_known" if other.status == "signal_lost" else "exact")
    if other.status == "signal_lost":
        return pack("last_known")
    # Classic: same-role teammates are a live radar. Incognito: labels only, not GPS.
    if (
        not _is_incognito(session)
        and other.role == viewer.role
        and other.role != "unassigned"
    ):
        return pack("exact")
    if other.player_id in viewer.walkie_linked:
        return pack("exact")
    # Seeker OOB is shown to everyone. Wrong-floor reveal applies to either role
    # when floors.hider_penalty / seeker_penalty request forced_reveal.
    if other.role == "seeker" and other.oob_revealed:
        return pack("exact")
    if other.wrong_floor_revealed:
        return pack("exact")
    now = state.game_elapsed_s
    if (
        viewer.role == "hider"
        and other.role == "seeker"
        and viewer.radar_until_s is not None
        and viewer.radar_until_s > now
    ):
        return pack("exact")
    if other.role == "hider" and other.taunt_until_s is not None and other.taunt_until_s > now:
        return pack("exact")
    if (
        other.role == "hider"
        and other.blown_cover_until_s is not None
        and other.blown_cover_until_s > now
    ):
        return pack("exact")
    return None


def _spawn_lock(session: GameSession, viewer_id: UUID) -> tuple[str | None, dict | None]:
    """Spawn geometry rides on the view so a joiner does not need a local arena copy."""
    state = session.state
    if state.phase != "head_start":
        return None, None
    seeker_lock = str(session.module_settings("head_start").get("seeker_lock", "locked_map"))
    if seeker_lock != "spawn_zone":
        return seeker_lock, None
    outside = any(
        banner.player_id == viewer_id and banner.title == "Stay in spawn"
        for banner in state.banners
    )
    zones = [
        zone
        for zone in arena_to_dict(state.arena)["zones"]
        if zone["kind"] == ZoneKind.SEEKER_SPAWN
    ]
    return seeker_lock, {
        "outside": outside,
        "zones": zones,
        "holding": spawn_clock_held(session),
    }


def _next_pulse_in_s(state, interval_s: int | None, last_at: int | None) -> int | None:
    """Seconds until the next pulse. Lobby shows the full interval; ended shows nothing."""
    if interval_s is None or state.phase == "ended":
        return None
    if state.phase == "lobby":
        return interval_s
    next_at = interval_s if last_at is None else last_at + interval_s
    return max(0, next_at - state.game_elapsed_s)


def _build_timers(session: GameSession) -> dict:
    state = session.state
    head_start = session.module_settings("head_start")
    head_start_enabled = bool(head_start.get("enabled", True))
    head_start_s = int(head_start.get("duration", 60)) if head_start_enabled else 0
    win = session.module_settings("win")
    time_limit_s = int(win.get("time_limit", 30)) * 60
    reveal = session.module_settings("reveal_fuzzy")
    reveal_mode = str(reveal.get("location_mode", "fuzzy"))
    # Dark has no hunt pulse, so the countdown stays null (same rule as seeker Off).
    reveal_enabled = bool(reveal.get("enabled", True)) and reveal_mode != "off"
    reveal_interval_s = int(reveal.get("interval", 60)) if reveal_enabled else None
    next_reveal_in_s = _next_pulse_in_s(state, reveal_interval_s, state.last_reveal_at_s)
    seeker_reveal = session.module_settings("reveal_seekers")
    seeker_mode = str(seeker_reveal.get("location_mode", "off"))
    # Missing module or Off: hiders get no seeker countdown.
    seeker_reveal_interval_s = (
        int(seeker_reveal.get("interval", 60))
        if seeker_reveal and seeker_mode != "off"
        else None
    )
    next_seeker_reveal_in_s = _next_pulse_in_s(
        state, seeker_reveal_interval_s, state.last_seeker_reveal_at_s
    )
    zone_timer = None
    if (schedule := zone_shrink_schedule(session)) is not None:
        zone_timer = {
            "radius_m": schedule["current_radius_m"],
            "next_radius_m": schedule["next_radius_m"],
            "shrinks_in_s": schedule["shrinks_in_s"],
            "interval_s": schedule["interval_s"],
        }
    return {
        "head_start_s": head_start_s,
        "time_limit_s": time_limit_s,
        "reveal_interval_s": reveal_interval_s,
        "next_reveal_in_s": next_reveal_in_s,
        "seeker_reveal_interval_s": seeker_reveal_interval_s,
        "next_seeker_reveal_in_s": next_seeker_reveal_in_s,
        "zone": zone_timer,
    }

