from __future__ import annotations

import math
from typing import TYPE_CHECKING, Any, ClassVar

from app.engine.blind_lobby import record_tag_reveal
from app.engine.geo import ACCURACY_CUTOFF_M, bearing_deg, distance_m
from app.engine.modules.base import BaseModule, TagClaim
from app.engine.modules.effects import has_effect
from app.engine.modules.points import grant_points
from app.engine.qr import parse_qr_token
from app.errors import ErrorCode, GameRuleError

if TYPE_CHECKING:
    from app.engine.session import GameSession
    from app.engine.state import PlayerState


class TagPolicyModule(BaseModule):
    module_id: ClassVar[str] = "tag_policy"

    def check_tag(self, s: GameSession, claim: TagClaim) -> ErrorCode | None:
        code = _check_participants(s, claim)
        if code is not None:
            return code
        if str(self.settings.get("method", "qr")) == "uwb_pulse":
            return _check_pulse(s, claim, self.settings)
        return _check_qr(s, claim)

    def apply_tag(self, s: GameSession, claim: TagClaim) -> None:
        result = _effective_tag_result(s, self.settings)
        hider = s.state.players[claim.hider_id]
        seeker = s.state.players[claim.seeker_id]
        if result == "convert":
            hider.role = "seeker"
            hider.status = "active"
            hider.converted_from_hider = True
        else:
            hider.status = "eliminated"
            hider.eliminated_at_game_s = s.state.game_elapsed_s
            seeker.eliminations += 1
        if _hunt_structure(s) == "assigned_targets":
            inherited = hider.current_target_id
            if inherited is not None:
                seeker.current_target_id = inherited
        record_tag_reveal(s.state.preset, s.state, seeker.player_id, hider.player_id)
        grant_points(seeker, 25)
        payload: dict = {
            "text": f"{seeker.display_name} tagged {hider.display_name}.",
            "announcement": "player_tagged",
            "subject_name": hider.display_name,
        }
        # Pulse tags name only the two people in the tag. The broadcast path
        # reads these ids and drops names for everyone else. Classic QR stays
        # a single named announce, so it does not carry the marker.
        if str(self.settings.get("method", "qr")) == "uwb_pulse":
            # A hit clears the miss timer so the next shot can go immediately.
            seeker.pulse_ready_at_s = None
            payload["tag_method"] = "uwb_pulse"
            payload["tagger_id"] = str(seeker.player_id)
            payload["target_id"] = str(hider.player_id)
        s.emit(
            "tag",
            payload,
            player_id=hider.player_id,
            tone="success",
        )


def _hunt_structure(s: GameSession) -> str:
    return str(s.module_settings("roles").get("hunt_structure", "teams"))


def _effective_tag_result(s: GameSession, tag_settings: dict[str, Any]) -> str:
    """FFA and Assigned Targets eliminate only; Teams honors pack convert/eliminate."""
    if _hunt_structure(s) in {"ffa", "assigned_targets"}:
        return "eliminate"
    return str(tag_settings.get("result", "eliminate"))


def require_tag_ok(s: GameSession, claim: TagClaim) -> None:
    for module in s.modules:
        code = module.check_tag(s, claim)
        if code is not None:
            raise GameRuleError(code)


def resolve_pulse_target(
    s: GameSession,
    seeker_id: Any,
    candidates: list[tuple[Any, ...]],
    *,
    heading_deg: float | None = None,
) -> tuple[Any, float]:
    """Pick the nearest eligible target in the pulse volume.

    `candidates` are `(player_id, peer_range_m, ...)`. Bubble volume ignores
    heading. Cone volume requires `heading_deg` and keeps only targets whose
    GPS bearing from the seeker is within `cone_half_angle_deg`.

    Nobody inside the radius is NEEDS_TARGET and does not spend the cooldown.
    Someone inside the radius who fails GPS pairing is NOT_IN_PAIRING_RANGE
    and does spend it. After pairing, a target a dry check_tag would reject
    (safe zone, shield, and the other vetoes) is skipped. The nearest target
    who would pass is tagged. If every paired candidate is vetoed, the pulse is
    NEEDS_TARGET and does not start the timer.

    Enemies (opposing role) always win over teammates in the same bubble.
    Friendly fire off: teammates in the bubble do not count as targets.
    Friendly fire on: a teammate may be tagged only when no enemy is in volume.
    """
    seeker = s.state.players.get(seeker_id)
    if seeker is None:
        raise GameRuleError(ErrorCode.TARGET_NOT_ACTIVE)
    if seeker.role != "seeker":
        raise GameRuleError(ErrorCode.WRONG_ROLE)
    if s.state.phase != "active":
        raise GameRuleError(ErrorCode.WRONG_PHASE)
    if pulse_is_cooling(s, seeker):
        raise GameRuleError(ErrorCode.COOLING_DOWN)

    settings = s.module_settings("tag_policy")
    friendly_fire = bool(settings.get("friendly_fire", False))
    radius, pairing_m, _cooldown = _pulse_limits(s, seeker_id)
    volume = str(settings.get("volume", "bubble"))
    cone_half_angle = float(settings.get("cone_half_angle_deg", 30))
    structure = _hunt_structure(s)
    in_bubble_enemies: list[tuple[float, Any, PlayerState]] = []
    in_bubble_teammates: list[tuple[float, Any, PlayerState]] = []
    in_bubble_ffa: list[tuple[float, Any, PlayerState]] = []
    in_bubble_any: list[tuple[float, Any, PlayerState]] = []
    in_bubble_assigned: list[tuple[float, Any, PlayerState]] = []
    current_target_id = seeker.current_target_id
    for raw in candidates:
        player_id = raw[0]
        range_m = float(raw[1])
        # NaN compares false to both bounds, so it must be dropped before the
        # bubble test or it sorts ahead of a real peer range.
        if not math.isfinite(range_m) or range_m < 0 or range_m > radius:
            continue
        if player_id == seeker_id:
            continue
        target = s.state.players.get(player_id)
        if target is None or target.status != "active":
            continue
        # A pulse without Nearby Interaction discovery is a forged range.
        from app.engine.uwb import token_ok

        if not getattr(s, "replaying", False) and (
            not token_ok(seeker.uwb_token or "") or not token_ok(target.uwb_token or "")
        ):
            continue
        if volume == "cone" and not _candidate_in_cone(
            seeker, target, heading_deg, cone_half_angle
        ):
            continue
        if structure == "ffa":
            in_bubble_ffa.append((range_m, player_id, target))
            continue
        if structure == "assigned_targets":
            in_bubble_any.append((range_m, player_id, target))
            if current_target_id is not None and player_id == current_target_id:
                in_bubble_assigned.append((range_m, player_id, target))
            continue
        if target.role == seeker.role:
            if not friendly_fire:
                continue
            in_bubble_teammates.append((range_m, player_id, target))
        elif target.role in {"hider", "seeker"}:
            in_bubble_enemies.append((range_m, player_id, target))
    if structure == "ffa":
        if not in_bubble_ffa:
            raise GameRuleError(ErrorCode.NEEDS_TARGET)
        picked = _nearest_pulse_target(
            s, seeker, seeker_id, in_bubble_ffa, pairing_m, heading_deg=heading_deg
        )
        if picked is None:
            raise GameRuleError(ErrorCode.NEEDS_TARGET)
        return picked
    if structure == "assigned_targets":
        if not in_bubble_any or not in_bubble_assigned:
            raise GameRuleError(ErrorCode.NEEDS_TARGET)
        picked = _nearest_pulse_target(
            s, seeker, seeker_id, in_bubble_assigned, pairing_m, heading_deg=heading_deg
        )
        if picked is None:
            raise GameRuleError(ErrorCode.NEEDS_TARGET)
        return picked
    if not in_bubble_enemies and not in_bubble_teammates:
        raise GameRuleError(ErrorCode.NEEDS_TARGET)

    for pool in (in_bubble_enemies, in_bubble_teammates):
        if not pool:
            continue
        picked = _nearest_pulse_target(
            s, seeker, seeker_id, pool, pairing_m, heading_deg=heading_deg
        )
        if picked is not None:
            return picked
    raise GameRuleError(ErrorCode.NEEDS_TARGET)


def _nearest_pulse_target(
    s: GameSession,
    seeker: PlayerState,
    seeker_id: Any,
    in_bubble: list[tuple[float, Any, PlayerState]],
    pairing_m: float,
    *,
    heading_deg: float | None = None,
) -> tuple[Any, float] | None:
    eligible = [
        (range_m, player_id)
        for range_m, player_id, target in in_bubble
        if gps_pairing_ok(seeker, target, pairing_m)
    ]
    if not eligible:
        arm_pulse_cooldown(s, seeker)
        raise GameRuleError(ErrorCode.NOT_IN_PAIRING_RANGE)
    taggable = [
        (range_m, player_id)
        for range_m, player_id in eligible
        if _pulse_claim_would_pass(s, seeker_id, player_id, range_m, heading_deg=heading_deg)
    ]
    if not taggable:
        from app.engine.modules.power_ups import shield_pulse_block

        if shield_pulse_block(s):
            shielded = [
                (range_m, player_id)
                for range_m, player_id in eligible
                if _target_is_shielded(s, player_id)
            ]
            if shielded:
                shielded.sort(key=lambda item: (item[0], str(item[1])))
                range_m, player_id = shielded[0]
                return player_id, range_m
        return None
    taggable.sort(key=lambda item: (item[0], str(item[1])))
    range_m, player_id = taggable[0]
    return player_id, range_m


def _target_is_shielded(s: GameSession, player_id: Any) -> bool:
    from app.engine.modules.effects import has_effect

    player = s.state.players.get(player_id)
    if player is None:
        return False
    if player.shield_until_s is not None and s.state.game_elapsed_s < player.shield_until_s:
        return True
    return has_effect(s, "shield", owner_id=player_id)


def _pulse_claim_would_pass(
    s: GameSession,
    seeker_id: Any,
    hider_id: Any,
    range_m: float,
    *,
    heading_deg: float | None = None,
) -> bool:
    """Dry check_tag. Does not arm cooldown or apply the tag.

    The nearest in-bubble hider can be in a safe zone or shielded. Falling
    through to the next hider who passes is what claim_tag would accept.
    """
    claim = TagClaim(
        seeker_id, hider_id, peer_range_m=range_m, heading_deg=heading_deg
    )
    return all(module.check_tag(s, claim) is None for module in s.modules)


def _angular_delta_deg(a: float, b: float) -> float:
    """Smallest separation between two headings on a circle, in degrees."""
    return abs((a - b + 180.0) % 360.0 - 180.0)


def _candidate_in_cone(
    seeker: PlayerState,
    target: PlayerState,
    heading_deg: float | None,
    half_angle_deg: float,
) -> bool:
    """True when GPS bearing to the target lies inside the cone around the aim line."""
    if heading_deg is None or not math.isfinite(heading_deg):
        return False
    seeker_fix = seeker.location
    target_fix = target.location
    if seeker_fix is None or target_fix is None:
        return False
    if (
        seeker_fix.accuracy_m > ACCURACY_CUTOFF_M
        or target_fix.accuracy_m > ACCURACY_CUTOFF_M
    ):
        return False
    toward = bearing_deg(seeker_fix.point, target_fix.point)
    aim = heading_deg % 360.0
    return _angular_delta_deg(aim, float(toward)) <= half_angle_deg


def effective_pulse_radius_m(s: GameSession, seeker_id: Any) -> float:
    """Default bubble radius; Scope effect swaps in power_ups.scope_radius_m."""
    settings = s.module_settings("tag_policy")
    base = float(settings.get("radius_m", 3))
    if not has_effect(s, "scope", owner_id=seeker_id):
        return base
    power = s.module_settings("power_ups")
    return float(power.get("scope_radius_m", 8))


def arm_pulse_cooldown(s: GameSession, seeker: PlayerState) -> None:
    """Start the miss timer. A later successful pulse clears it."""
    _radius, _pairing, cooldown_s = _pulse_limits(s, seeker.player_id)
    seeker.pulse_ready_at_s = s.state.game_elapsed_s + cooldown_s
    s._note_input(
        "pulse_cooldown",
        {"seeker_id": str(seeker.player_id), "ready_at_s": seeker.pulse_ready_at_s},
    )


def pulse_is_cooling(s: GameSession, seeker: PlayerState) -> bool:
    ready = seeker.pulse_ready_at_s
    return ready is not None and s.state.game_elapsed_s < ready


def gps_pairing_ok(seeker: PlayerState, hider: PlayerState, pairing_m: float) -> bool:
    """Recorded fixes only. A claim cannot supply its own coordinates."""
    seeker_fix = seeker.location
    hider_fix = hider.location
    if seeker_fix is None or hider_fix is None:
        return False
    if seeker_fix.accuracy_m > ACCURACY_CUTOFF_M or hider_fix.accuracy_m > ACCURACY_CUTOFF_M:
        return False
    return distance_m(seeker_fix.point, hider_fix.point) <= pairing_m


def _pulse_limits(s: GameSession, seeker_id: Any | None = None) -> tuple[float, float, int]:
    settings = s.module_settings("tag_policy")
    radius = (
        effective_pulse_radius_m(s, seeker_id)
        if seeker_id is not None
        else float(settings.get("radius_m", 3))
    )
    return (
        radius,
        float(settings.get("pairing_m", 30)),
        int(settings.get("pulse_cooldown_s", 20)),
    )


def _check_participants(s: GameSession, claim: TagClaim) -> ErrorCode | None:
    seeker = s.state.players.get(claim.seeker_id)
    hider = s.state.players.get(claim.hider_id)
    if seeker is None or hider is None:
        return ErrorCode.TARGET_NOT_ACTIVE
    if seeker.role != "seeker":
        return ErrorCode.WRONG_ROLE
    if hider.status != "active":
        return ErrorCode.TARGET_NOT_ACTIVE
    tag_settings = s.module_settings("tag_policy")
    pulse = str(tag_settings.get("method", "qr")) == "uwb_pulse"
    friendly_fire = bool(tag_settings.get("friendly_fire", False))
    structure = _hunt_structure(s)
    if structure in {"ffa", "assigned_targets"}:
        if claim.seeker_id == claim.hider_id:
            return ErrorCode.TARGET_NOT_ACTIVE
        if structure == "assigned_targets" and seeker.current_target_id != claim.hider_id:
            return ErrorCode.TARGET_NOT_ACTIVE
    elif hider.role != "hider":
        if not (pulse and friendly_fire and hider.role == "seeker" and seeker.role == "seeker"):
            return ErrorCode.TARGET_NOT_ACTIVE
    if s.state.phase not in {"active"}:
        return ErrorCode.WRONG_PHASE
    return None


def _check_qr(s: GameSession, claim: TagClaim) -> ErrorCode | None:
    # The scanned code is the proximity check. GPS distance used to reject
    # a real tag when the web pin was stuck on a desk seed.
    if not claim.qr_token:
        return ErrorCode.TOKEN_INVALID
    hid = parse_qr_token(
        claim.qr_token,
        game_id=s.state.game_id,
        key=s.qr_signing_key,
        now=s.clock.now(),
    )
    if hid != claim.hider_id:
        return ErrorCode.TOKEN_INVALID
    return None


def _check_pulse(s: GameSession, claim: TagClaim, settings: dict[str, Any]) -> ErrorCode | None:
    seeker = s.state.players[claim.seeker_id]
    hider = s.state.players[claim.hider_id]
    if pulse_is_cooling(s, seeker):
        return ErrorCode.COOLING_DOWN
    radius = effective_pulse_radius_m(s, claim.seeker_id)
    peer = claim.peer_range_m
    # Missing or non-finite range is a malformed claim, not a spent shot.
    # Out of radius is a miss. NaN compares false to both bounds.
    if peer is None or not math.isfinite(peer) or peer < 0 or peer > radius:
        return ErrorCode.NOT_IN_RANGE
    pairing_m = float(settings.get("pairing_m", 30))
    if not gps_pairing_ok(seeker, hider, pairing_m):
        return ErrorCode.NOT_IN_PAIRING_RANGE
    from app.engine.uwb import token_ok

    if not getattr(s, "replaying", False) and (
        not token_ok(seeker.uwb_token or "") or not token_ok(hider.uwb_token or "")
    ):
        return ErrorCode.NOT_IN_RANGE
    if str(settings.get("volume", "bubble")) == "cone":
        heading = claim.heading_deg
        if heading is None or not math.isfinite(heading):
            return ErrorCode.NOT_IN_RANGE
        half_angle = float(settings.get("cone_half_angle_deg", 30))
        if not _candidate_in_cone(seeker, hider, heading, half_angle):
            return ErrorCode.NOT_IN_RANGE
    # Windup is enforced on the final claim. Dry pairing checks omit windup_s.
    if has_effect(s, "scope", owner_id=claim.seeker_id) and claim.windup_s is not None:
        if claim.windup_s < 1.0:
            return ErrorCode.WINDUP_INCOMPLETE
    return None
