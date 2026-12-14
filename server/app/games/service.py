from __future__ import annotations

import asyncio
import logging
import random
import unicodedata
from copy import deepcopy
from datetime import UTC, datetime
from typing import Any
from uuid import UUID, uuid4

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm.attributes import flag_modified

from app.db.models import (
    ArenaRow,
    AuditLog,
    DeviceToken,
    GameEventRow,
    GamePlayerRow,
    GameRow,
    User,
)
from app.demo.bots import BotDriver
from app.demo.state import DemoState
from app.engine.arena import (
    PLAY_CIRCLE_MAX_M,
    PLAY_CIRCLE_MIN_M,
    PLAY_CIRCLE_STEPS,
    Arena,
    ArenaFloor,
    ArenaZone,
    CircleShape,
    FloorOverlay,
    Landmark,
    PolygonShape,
    ZoneKind,
    arena_from_dict,
    arena_to_dict,
    validate_arena,
)
from app.engine.geo import GeoPoint, circle_sample_ring, offset_m
from app.engine.modules.base import TagClaim
from app.engine.qr import parse_qr_token
from app.engine.recovery import rebuild_session
from app.engine.session import GameSession
from app.engine.views import build_view
from app.errors import ApiError, ErrorCode, GameRuleError
from app.games.join_code import (
    INCOGNITO_SAMPLE_CODE,
    RESERVED_SAMPLE_CODES,
    SAMPLE_CODE,
    generate,
    is_reserved_sample,
    is_valid,
    normalize,
)
from app.games.join_limit import JoinRateLimiter
from app.limits import MAX_GAME_PLAYERS
from app.playtest_log import get_playtest_log
from app.presets.classic import classic_preset, validate_rule_edits
from app.presets.incognito import INCOGNITO_ID, apply_map_mode, incognito_preset
from app.presets.registry import resolve_preset
from app.realtime.manager import SessionManager, envelope

log = logging.getLogger("manhunt.games")

_SAMPLE_BOTS = (
    ("sample-bot-1", "Riley Chen"),
    ("sample-bot-2", "Jordan Blake"),
    ("sample-bot-3", "Quinn Adler"),
    ("sample-bot-4", "Sam Patel"),
    ("sample-bot-5", "Avery Nguyen"),
)


def _norm_name(name: str) -> str:
    # NFC first so a legacy decomposed name still matches its composed twin.
    return " ".join(unicodedata.normalize("NFC", name).strip().lower().split())


def _name_taken_message(name: str) -> str:
    return f'"{name.strip()}" is already in this lobby. Pick a different display name.'


def _check_zone_shrink(arena: Arena, zone_shrink: dict[str, Any]) -> None:
    """Zone shrink only makes sense on a circle that is bigger than the shrink floor."""
    if not bool(zone_shrink.get("enabled", False)):
        return
    if arena.boundary_circle is None:
        raise ApiError(
            ErrorCode.VALIDATION_FAILED,
            "Zone shrink requires a circle play area.",
            status_code=422,
            details={"field": "zone_shrink.enabled"},
        )
    min_r = float(zone_shrink.get("min_radius_m", 50))
    if arena.boundary_circle.radius_m <= min_r:
        raise ApiError(
            ErrorCode.VALIDATION_FAILED,
            "Play area radius must exceed the shrink minimum radius.",
            status_code=422,
            details={"field": "zone_shrink.min_radius_m"},
        )


def _reject_blind_lobby_after_join(game: GameSession, overrides: dict[str, dict[str, Any]]) -> None:
    """Blind Lobby may be turned on only while the host is alone."""
    fields = overrides.get("blind_lobby")
    if not isinstance(fields, dict) or fields.get("enabled") is not True:
        return
    if len(game.state.players) > 1:
        raise ApiError(
            ErrorCode.LOBBY_NOT_EMPTY,
            "Blind Lobby can only be enabled before anyone joins.",
            status_code=409,
        )


def _sample_arena() -> dict:
    # Circle centered on Riverside Green in Prospect Park so PARK42 exercises
    # zone shrink, spawn lock, safe zones, and OOB hazards without needing a phone at the park.
    center = GeoPoint(lat=40.6617, lon=-73.9690)
    radius_m = 210.0
    spawn = [
        offset_m(center, -7, -18),
        offset_m(center, -7, 18),
        offset_m(center, -43, 18),
        offset_m(center, -43, -18),
    ]
    pond = [
        offset_m(center, 22, 113),
        offset_m(center, 22, 147),
        offset_m(center, -22, 147),
        offset_m(center, -22, 113),
    ]
    arena = Arena(
        name="Sample park",
        boundary=circle_sample_ring(center, radius_m, steps=PLAY_CIRCLE_STEPS),
        boundary_circle=CircleShape(center=center, radius_m=radius_m),
        zones=[
            ArenaZone(
                id=UUID("00000000-0000-0000-0000-00000000d001"),
                name="Seeker Base",
                kind=ZoneKind.SEEKER_SPAWN,
                shape=PolygonShape(vertices=spawn),
            ),
            ArenaZone(
                id=UUID("00000000-0000-0000-0000-00000000d002"),
                name="North Pavilion",
                kind=ZoneKind.SAFE,
                shape=CircleShape(center=offset_m(center, 65, -25), radius_m=24.0),
            ),
            ArenaZone(
                id=UUID("00000000-0000-0000-0000-00000000d003"),
                name="East Pond",
                kind=ZoneKind.OUT_OF_BOUNDS,
                shape=PolygonShape(vertices=pond),
            ),
        ],
    )
    return arena_to_dict(arena)


def _sample_mall_arena() -> dict:
    # Circle near Queens Center Mall so MERC42 exercises incognito rules on a mall layout.
    center = GeoPoint(lat=40.7348, lon=-73.8688)
    radius_m = 210.0
    spawn = [
        offset_m(center, -7, -18),
        offset_m(center, -7, 18),
        offset_m(center, -43, 18),
        offset_m(center, -43, -18),
    ]
    loading_dock = [
        offset_m(center, 22, 113),
        offset_m(center, 22, 147),
        offset_m(center, -22, 147),
        offset_m(center, -22, 113),
    ]
    arena = Arena(
        name="Sample mall",
        boundary=circle_sample_ring(center, radius_m, steps=PLAY_CIRCLE_STEPS),
        boundary_circle=CircleShape(center=center, radius_m=radius_m),
        zones=[
            ArenaZone(
                id=UUID("00000000-0000-0000-0000-00000000e001"),
                name="Service Corridor",
                kind=ZoneKind.SEEKER_SPAWN,
                shape=PolygonShape(vertices=spawn),
            ),
            ArenaZone(
                id=UUID("00000000-0000-0000-0000-00000000e002"),
                name="Food Court",
                kind=ZoneKind.SAFE,
                shape=CircleShape(center=offset_m(center, 65, -25), radius_m=24.0),
            ),
            ArenaZone(
                id=UUID("00000000-0000-0000-0000-00000000e003"),
                name="Loading Dock",
                kind=ZoneKind.OUT_OF_BOUNDS,
                shape=PolygonShape(vertices=loading_dock),
            ),
        ],
        default_floor_id="L1",
        floors=[
            ArenaFloor(
                id="L1",
                name="Level 1",
                overlay=FloorOverlay(
                    asset="hide42_l1",
                    north_west=GeoPoint(lat=40.7356, lon=-73.8700),
                    south_east=GeoPoint(lat=40.7340, lon=-73.8676),
                    bearing_deg=0.0,
                ),
                landmarks=[
                    Landmark(
                        id="food_court",
                        name="Food Court",
                        lat=40.7350,
                        lon=-73.8690,
                        kind="landmark",
                    ),
                    Landmark(
                        id="center_court",
                        name="Center Court",
                        lat=40.7348,
                        lon=-73.8688,
                        kind="landmark",
                    ),
                    Landmark(
                        id="apple",
                        name="Apple Store",
                        lat=40.7346,
                        lon=-73.8685,
                        kind="store",
                    ),
                    Landmark(
                        id="parking",
                        name="Parking Entrance",
                        lat=40.7343,
                        lon=-73.8692,
                        kind="entrance",
                    ),
                    Landmark(
                        id="restroom",
                        name="Restrooms",
                        lat=40.7351,
                        lon=-73.8686,
                        kind="amenity",
                    ),
                ],
            )
        ],
    )
    return arena_to_dict(arena)


def _http_for_rule(exc: GameRuleError) -> ApiError:
    status = 409
    if exc.code in {ErrorCode.UNAUTHORIZED, ErrorCode.TOKEN_INVALID, ErrorCode.TOKEN_EXPIRED}:
        status = 401
    return ApiError(exc.code, exc.message, status_code=status)


class GameService:
    def __init__(
        self,
        manager: SessionManager,
        join_limiter: JoinRateLimiter | None = None,
    ) -> None:
        self.manager = manager
        # Fresh limiter per process. Tests build a new app, so counters do not leak.
        self.join_limiter = join_limiter or JoinRateLimiter()
        # Serialize persist+commit per live game so tick and HTTP cannot double-insert.
        self._persist_locks: dict[UUID, asyncio.Lock] = {}
        # One host rematch at a time per ended game.
        self._rematch_locks: dict[UUID, asyncio.Lock] = {}

    def _persist_lock(self, game_id: UUID) -> asyncio.Lock:
        lock = self._persist_locks.get(game_id)
        if lock is None:
            lock = asyncio.Lock()
            self._persist_locks[game_id] = lock
        return lock

    async def create(
        self,
        session: AsyncSession,
        host: User,
        arena_id: UUID,
        preset_id: str,
        overrides: dict[str, dict[str, Any]] | None,
    ) -> GameRow:
        arena_row = await session.get(ArenaRow, arena_id)
        if arena_row is None:
            raise ApiError(ErrorCode.ARENA_NOT_FOUND, "Arena not found.", status_code=404)
        if arena_row.owner_id != host.id:
            raise ApiError(ErrorCode.FORBIDDEN, "Not your arena.", status_code=403)
        preset = resolve_preset(preset_id, overrides, validate=True)
        arena = arena_from_dict(arena_row.data)
        issues = validate_arena(arena)
        if issues:
            raise ApiError(
                ErrorCode.ARENA_INVALID,
                "Arena is not playable.",
                status_code=422,
                details={"issues": [i.code for i in issues]},
            )
        _check_zone_shrink(arena, preset["modules"].get("zone_shrink", {}))
        join_code = await self._unique_code(session)
        seed = random.SystemRandom().randint(1, 2**31 - 1)
        row = GameRow(
            id=uuid4(),
            join_code=join_code,
            host_id=host.id,
            status="lobby",
            arena_snapshot=arena_to_dict(arena),
            preset_snapshot=preset,
            seed=seed,
            inputs=[],
        )
        session.add(row)
        session.add(GamePlayerRow(game_id=row.id, user_id=host.id, role="unassigned"))
        await session.commit()
        game = self.manager.register(
            row.id, row.arena_snapshot, row.preset_snapshot, seed, join_code
        )
        game.add_player(host.id, host.display_name, is_host=True)
        await self.persist_inputs(session, game)
        await session.commit()
        get_playtest_log().emit(
            "game_created",
            game_id=row.id,
            player_id=host.id,
            join_code=join_code,
            host_name=host.display_name,
            preset_id=preset_id,
        )
        return row

    async def join(
        self,
        session: AsyncSession,
        user: User,
        code: str,
        client_ip: str | None = None,
    ) -> GameRow:
        # Count the attempt before we look the code up, including misses.
        self.join_limiter.hit(user.id, client_ip=client_ip)
        code_norm = normalize(code)
        if not is_valid(code):
            raise ApiError(ErrorCode.INVALID_JOIN_CODE, "Codes are 6 characters.", status_code=422)
        if is_reserved_sample(code_norm):
            existing = await session.scalar(
                select(GameRow).where(
                    GameRow.join_code == code_norm,
                    GameRow.status.notin_(["ended", "abandoned"]),
                )
            )
            # Reserved sample codes are singleton demos. Once the sample leaves lobby,
            # new phones cannot sit down (WRONG_PHASE). Retire that hunt and
            # mint a fresh lobby unless this user is already on the roster.
            if existing is not None:
                membership = await session.get(GamePlayerRow, (existing.id, user.id))
                live = self.manager.get(existing.id)
                phase = live.state.phase if live is not None else existing.status
                if membership is None and phase != "lobby":
                    await self._retire_sample(session, existing, live)
                    existing = None
            if existing is None:
                if code_norm == INCOGNITO_SAMPLE_CODE:
                    return await self._create_incognito_sample(session, user)
                return await self._create_sample(session, user)
        row = await session.scalar(
            select(GameRow).where(
                GameRow.join_code == normalize(code),
                GameRow.status.notin_(["ended", "abandoned"]),
            )
        )
        if row is None:
            raise ApiError(ErrorCode.GAME_NOT_FOUND, "No game is using that code.", status_code=404)
        existing = await session.get(GamePlayerRow, (row.id, user.id))
        if existing is None:
            from sqlalchemy import func

            count = await session.scalar(
                select(func.count())
                .select_from(GamePlayerRow)
                .where(GamePlayerRow.game_id == row.id)
            )
            if (count or 0) >= MAX_GAME_PLAYERS:
                raise ApiError(ErrorCode.GAME_FULL, "This lobby is full.", status_code=409)
            game = self._live(row)
            # Check before the membership row is written. A refused join after the commit
            # left a seat the live game never had, and every later view of it raised a 500.
            if game.state.phase != "lobby":
                raise ApiError(
                    ErrorCode.WRONG_PHASE,
                    "This hunt has already started.",
                    status_code=409,
                )
            self._reject_duplicate_display_name(game, user)
            session.add(GamePlayerRow(game_id=row.id, user_id=user.id))
            await session.commit()
            game.add_player(user.id, user.display_name, is_host=False)
            if game.demo is not None:
                BotDriver.seed_positions(game)
            await self.persist_inputs(session, game)
            await session.commit()
            get_playtest_log().emit(
                "player_joined",
                game_id=row.id,
                player_id=user.id,
                join_code=row.join_code,
                display_name=user.display_name,
                roster_size=len(game.state.players),
            )
            # The host is already on the socket. Push the new roster instead of
            # waiting for the next tick, which tests leave disabled.
            await self.manager.broadcast(row.id)
        return row

    def _live(self, row: GameRow) -> GameSession:
        game = self.manager.get(row.id)
        if game is None and row.inputs:
            # Safety net if lifespan restore missed a row.
            from app.crypto import TrailKeyError, open_inputs

            key, _key_id = self._trail_material()
            try:
                logged = open_inputs(key, row.inputs)
            except TrailKeyError as exc:
                raise ApiError(
                    ErrorCode.INTERNAL,
                    "This game's replay log could not be opened.",
                    status_code=500,
                ) from exc
            game = rebuild_session(
                game_id=row.id,
                arena=arena_from_dict(row.arena_snapshot),
                preset=row.preset_snapshot,
                seed=row.seed,
                join_code=row.join_code,
                inputs=logged,
                qr_key=self.manager.qr_key,
            )
            self.manager.sessions[row.id] = game
        if game is None:
            game = self.manager.register(
                row.id, row.arena_snapshot, row.preset_snapshot, row.seed, row.join_code
            )
        return game

    async def require_member(
        self, session: AsyncSession, game_id: UUID, user: User
    ) -> tuple[GameRow, GamePlayerRow]:
        row = await session.get(GameRow, game_id)
        if row is None:
            raise ApiError(ErrorCode.GAME_NOT_FOUND, "Game not found.", status_code=404)
        member = await session.get(GamePlayerRow, (game_id, user.id))
        if member is None:
            raise ApiError(ErrorCode.NOT_A_MEMBER, "You are not in this game.", status_code=403)
        # Any member HTTP call counts as the group still being here.
        self.manager.note_activity(game_id)
        return row, member

    async def require_host(self, session: AsyncSession, game_id: UUID, user: User) -> GameRow:
        row, _ = await self.require_member(session, game_id, user)
        if row.host_id != user.id:
            raise ApiError(ErrorCode.NOT_HOST, "Only the host can do that.", status_code=403)
        return row

    async def set_roles(
        self,
        session: AsyncSession,
        user: User,
        game_id: UUID,
        body: dict[str, Any],
    ) -> GameSession:
        row = await self.require_host(session, game_id, user)
        game = self._live(row)
        mode = body.get("mode")
        if mode == "random":
            roles_body = body
            if "seeker_count" in roles_body:
                game.assign_roles_random(int(roles_body.get("seeker_count", 1)))
            elif "hider_count" in roles_body:
                game.assign_hiders_random(int(roles_body.get("hider_count", 1)))
            else:
                game.assign_roles_random(1)
        elif mode == "manual":
            for player_id, role in (body.get("assignments") or {}).items():
                game.set_role(UUID(str(player_id)), str(role))
        else:
            raise ApiError(
                ErrorCode.VALIDATION_FAILED, "mode must be random or manual.", status_code=422
            )
        for player in game.state.players.values():
            member = await session.get(GamePlayerRow, (game_id, player.player_id))
            if member:
                member.role = player.role
        await self.persist_inputs(session, game)
        await session.commit()
        get_playtest_log().emit(
            "roles_assigned",
            game_id=game_id,
            player_id=user.id,
            join_code=row.join_code,
            mode=mode,
            roles={
                str(player.player_id): player.role for player in game.state.players.values()
            },
        )
        await self.manager.broadcast(game_id)
        return game

    async def set_lobby_circle(
        self,
        session: AsyncSession,
        user: User,
        game_id: UUID,
        *,
        radius_m: float,
        center: dict[str, float] | None = None,
    ) -> GameSession:
        """Host resizes the play circle while still in lobby (web + friends)."""
        row = await self.require_host(session, game_id, user)
        if row.status != "lobby":
            raise ApiError(
                ErrorCode.WRONG_PHASE,
                "Play area can only change in the lobby.",
                status_code=409,
            )
        radius = float(radius_m)
        if radius < PLAY_CIRCLE_MIN_M or radius > PLAY_CIRCLE_MAX_M:
            raise ApiError(
                ErrorCode.VALIDATION_FAILED,
                f"Radius must be between {int(PLAY_CIRCLE_MIN_M)} and {int(PLAY_CIRCLE_MAX_M)} m.",
                status_code=422,
            )
        current = arena_from_dict(row.arena_snapshot)
        if center is not None:
            mid = GeoPoint(lat=float(center["lat"]), lon=float(center["lon"]))
        elif current.boundary_circle is not None:
            mid = current.boundary_circle.center
        else:
            # A polygon arena would be silently replaced by a circle and lose its shape.
            # Only convert it when the host names a center on purpose.
            raise ApiError(
                ErrorCode.ARENA_INVALID,
                "This play area is not a circle. Pick a center to replace it with one.",
                status_code=422,
            )
        arena = Arena(
            name=current.name or "Park circle",
            boundary=circle_sample_ring(mid, radius, steps=PLAY_CIRCLE_STEPS),
            boundary_circle=CircleShape(center=mid, radius_m=radius),
            zones=current.zones,
            id=current.id,
        )
        issues = validate_arena(arena)
        if issues:
            raise ApiError(
                ErrorCode.ARENA_INVALID,
                "Arena is not playable.",
                status_code=422,
                details={"issues": [i.code for i in issues]},
            )
        # Shrinking the circle must not undercut a zone shrink the host already enabled.
        _check_zone_shrink(arena, row.preset_snapshot["modules"].get("zone_shrink", {}))
        packed = arena_to_dict(arena)
        row.arena_snapshot = packed
        game = self._live(row)
        game.state.arena = arena
        await self.persist_inputs(session, game)
        await session.commit()
        await self.manager.broadcast(game_id)
        return game

    async def set_lobby_rules(
        self,
        session: AsyncSession,
        user: User,
        game_id: UUID,
        overrides: dict[str, dict[str, Any]],
    ) -> GameSession:
        """Host changes preset values while the game is still in the lobby.

        The preset snapshot is what a crash rebuild and a rematch both read, so the row is
        updated together with the live session. Roles and players are never touched.
        """
        row = await self.require_host(session, game_id, user)
        if row.status != "lobby":
            raise ApiError(
                ErrorCode.WRONG_PHASE,
                "Rules can only change in the lobby.",
                status_code=409,
            )
        validate_rule_edits(overrides)
        game = self._live(row)
        _reject_blind_lobby_after_join(game, overrides)
        if game.state.phase != "lobby":
            raise ApiError(
                ErrorCode.WRONG_PHASE,
                "Rules can only change in the lobby.",
                status_code=409,
            )
        # The live preset is the source of truth for what the players see, so the saved copy
        # is derived from it. Two quick edits then cannot overwrite each other in the row.
        candidate = deepcopy(game.state.preset)
        for module_id, fields in overrides.items():
            candidate["modules"].setdefault(module_id, {}).update(fields)
        _check_zone_shrink(game.state.arena, candidate["modules"].get("zone_shrink", {}))
        # Modules hold a reference to their settings dict, so mutate in place instead of
        # swapping the preset.
        for module_id, fields in overrides.items():
            game.state.preset["modules"].setdefault(module_id, {}).update(fields)
        if (
            game.state.preset.get("id") == INCOGNITO_ID
            and "map_mode" in overrides
        ):
            apply_map_mode(game.state.preset["modules"])
        # `_live` may have handed the session the row's own dict, in which case the in-place
        # update above already changed the row's value and SQLAlchemy would see no change.
        # Assign a copy and flag it so the UPDATE is always emitted.
        row.preset_snapshot = deepcopy(game.state.preset)
        flag_modified(row, "preset_snapshot")
        await self.persist_inputs(session, game)
        await session.commit()
        get_playtest_log().emit(
            "rules_edited",
            game_id=game_id,
            player_id=user.id,
            join_code=row.join_code,
            modules=sorted(overrides),
        )
        await self.manager.broadcast(game_id)
        return game

    async def start(self, session: AsyncSession, user: User, game_id: UUID) -> GameSession:
        row = await self.require_host(session, game_id, user)
        game = self._live(row)
        try:
            game.start()
        except GameRuleError as exc:
            raise _http_for_rule(exc) from exc
        row.status = game.state.phase
        row.started_at = datetime.now(UTC)
        async with self._persist_lock(game_id):
            await self._persist_events(session, game)
            from app.notify import notifier

            for player in game.state.players.values():
                if player.player_id != user.id:
                    token_row = await session.get(DeviceToken, player.player_id)
                    notifier.notify(
                        player.player_id,
                        "Game starting",
                        "The hunt is starting. Open Manhunt.",
                        {
                            "game_id": str(game_id),
                            "device_token": token_row.token if token_row else None,
                        },
                    )
            await session.commit()
            self.finalize_persist(game)
        get_playtest_log().emit(
            "game_started",
            game_id=game_id,
            player_id=user.id,
            join_code=row.join_code,
            phase=game.state.phase,
            roster_size=len(game.state.players),
            roles={
                str(player.player_id): player.role for player in game.state.players.values()
            },
        )
        # The host already has this view from the HTTP response. Everyone else
        # is still on the lobby socket, and the tick loop is off in tests.
        await self.manager.broadcast(game_id)
        return game

    async def pause(self, session: AsyncSession, user: User, game_id: UUID) -> GameSession:
        row = await self.require_host(session, game_id, user)
        game = self._live(row)
        try:
            game.pause()
        except GameRuleError as exc:
            raise _http_for_rule(exc) from exc
        row.status = game.state.phase
        await self.persist_inputs(session, game)
        await session.commit()
        await self.manager.broadcast(game_id)
        return game

    async def resume(self, session: AsyncSession, user: User, game_id: UUID) -> GameSession:
        row = await self.require_host(session, game_id, user)
        game = self._live(row)
        try:
            game.resume()
        except GameRuleError as exc:
            raise _http_for_rule(exc) from exc
        row.status = game.state.phase
        await self.persist_inputs(session, game)
        await session.commit()
        await self.manager.broadcast(game_id)
        return game

    async def end(self, session: AsyncSession, user: User, game_id: UUID) -> GameSession:
        row = await self.require_host(session, game_id, user)
        game = self._live(row)
        async with self._persist_lock(game_id):
            game.end("The host ended the hunt.", winner="none")
            row.status = "ended"
            if row.ended_at is None:
                row.ended_at = datetime.now(UTC)
            # The results screen reads the event log. Tick events (reveal, bounds,
            # signal loss) live in memory until something flushes them.
            await self._persist_events(session, game)
            await session.commit()
            self.finalize_persist(game)
        get_playtest_log().emit(
            "game_ended",
            game_id=game_id,
            player_id=user.id,
            join_code=row.join_code,
            reason="host_ended",
            winner=game.state.result.winner if game.state.result else "none",
            scores={
                str(player.player_id): {
                    "name": player.display_name,
                    "role": player.role,
                    "points": player.points,
                    "status": player.status,
                }
                for player in game.state.players.values()
            },
        )
        await self.manager.broadcast(game_id)
        return game

    async def rematch(self, session: AsyncSession, user: User, game_id: UUID) -> GameSession:
        """Host opens a fresh lobby; guests join it once the host has rematched."""
        row, _ = await self.require_member(session, game_id, user)
        if row.status != "ended":
            raise ApiError(
                ErrorCode.WRONG_PHASE,
                "Rematch is only available after the hunt ends.",
                status_code=409,
            )
        is_host = row.host_id == user.id
        if is_host:
            return await self._host_rematch(session, user, row)

        rematch_raw = (row.result or {}).get("rematch_game_id")
        if not rematch_raw:
            raise ApiError(
                ErrorCode.REMATCH_NOT_READY,
                "Host hasn't started a rematch yet.",
                status_code=409,
            )
        try:
            rematch_id = UUID(str(rematch_raw))
        except (TypeError, ValueError) as exc:
            raise ApiError(
                ErrorCode.INTERNAL,
                "Rematch lobby id is corrupt.",
                status_code=500,
            ) from exc
        return await self._join_rematch_lobby(session, user, rematch_id)

    def _rematch_lock(self, ended_game_id: UUID) -> asyncio.Lock:
        lock = self._rematch_locks.get(ended_game_id)
        if lock is None:
            lock = asyncio.Lock()
            self._rematch_locks[ended_game_id] = lock
        return lock

    async def _rematch_code(self, session: AsyncSession, ended: GameRow) -> str:
        """The join code for a rematch lobby: the ended game's own, when it is free.

        The code was released the moment the hunt ended, because lookups and the partial
        unique index both ignore ended/abandoned rows. A different live game may have
        picked it up since, in which case the host gets a fresh code and the clients
        show whatever the response says.
        """
        if ended.join_code in RESERVED_SAMPLE_CODES:
            # Reserved demo codes are singleton samples. join() may retire a live row, so
            # a normal rematch lobby must never sit on PARK42 or MERC42.
            return await self._unique_code(session)
        taken = await session.scalar(
            select(GameRow.id).where(
                GameRow.join_code == ended.join_code,
                GameRow.status.notin_(["ended", "abandoned"]),
                GameRow.id != ended.id,
            )
        )
        if taken is None:
            return ended.join_code
        log.info(
            "rematch_code_taken game_id=%s code=%s held_by=%s", ended.id, ended.join_code, taken
        )
        return await self._unique_code(session)

    async def _host_rematch(
        self, session: AsyncSession, user: User, row: GameRow
    ) -> GameSession:
        ended_id = row.id
        # Copy what we need now. A rollback below expires ORM instances, and touching
        # an expired attribute on an async session raises instead of reloading.
        host_id, host_name = user.id, user.display_name
        # Serialize per ended game so two taps (or host + retry) create one lobby.
        # TODO: this lock is per process. With more than one replica, the partial unique
        # index on join_code is the backstop and the IntegrityError path picks a new code.
        async with self._rematch_lock(ended_id):
            # Another request may have committed while we waited, from its own session.
            await session.refresh(row)
            existing = (row.result or {}).get("rematch_game_id")
            if existing:
                # Idempotent: host tapping twice returns the same lobby.
                return await self._join_rematch_lobby(
                    session, user, UUID(str(existing)), as_host=True
                )

            arena_snapshot = deepcopy(row.arena_snapshot)
            preset_snapshot = deepcopy(row.preset_snapshot)
            seed = random.SystemRandom().randint(1, 2**31 - 1)
            join_code = await self._rematch_code(session, row)
            new_id = uuid4()
            for attempt in range(2):
                session.add(
                    GameRow(
                        id=new_id,
                        join_code=join_code,
                        host_id=host_id,
                        status="lobby",
                        arena_snapshot=arena_snapshot,
                        preset_snapshot=preset_snapshot,
                        seed=seed,
                        inputs=[],
                    )
                )
                session.add(GamePlayerRow(game_id=new_id, user_id=host_id, role="unassigned"))
                ended_row = await session.get(GameRow, ended_id)
                if ended_row is not None:
                    # Merge into whatever is stored now, not the copy taken before the awaits.
                    ended_row.result = {**(ended_row.result or {}), "rematch_game_id": str(new_id)}
                try:
                    await session.commit()
                    break
                except IntegrityError:
                    # Another live game took the code between our check and the commit.
                    await session.rollback()
                    if attempt == 1:
                        raise ApiError(
                            ErrorCode.INTERNAL,
                            "Could not allocate a join code.",
                            status_code=500,
                        ) from None
                    log.warning("rematch_code_race game_id=%s code=%s", ended_id, join_code)
                    join_code = await self._unique_code(session)
            game = self.manager.register(new_id, arena_snapshot, preset_snapshot, seed, join_code)
            game.add_player(host_id, host_name, is_host=True)
            await self.persist_inputs(session, game)
            await session.commit()
            get_playtest_log().emit(
                "rematch_created",
                game_id=ended_id,
                player_id=host_id,
                join_code=join_code,
                new_game_id=new_id,
            )
            return game

    async def _join_rematch_lobby(
        self,
        session: AsyncSession,
        user: User,
        rematch_id: UUID,
        *,
        as_host: bool = False,
    ) -> GameSession:
        new_row = await session.get(GameRow, rematch_id)
        if new_row is None or new_row.status not in {"lobby"}:
            raise ApiError(
                ErrorCode.GAME_NOT_FOUND,
                "The rematch lobby is gone.",
                status_code=404,
            )
        game = self._live(new_row)
        if user.id in game.state.players:
            return game
        from sqlalchemy import func

        count = await session.scalar(
            select(func.count())
            .select_from(GamePlayerRow)
            .where(GamePlayerRow.game_id == rematch_id)
        )
        if (count or 0) >= MAX_GAME_PLAYERS:
            raise ApiError(ErrorCode.GAME_FULL, "This lobby is full.", status_code=409)
        self._reject_duplicate_display_name(game, user)
        member = await session.get(GamePlayerRow, (rematch_id, user.id))
        if member is None:
            session.add(GamePlayerRow(game_id=rematch_id, user_id=user.id, role="unassigned"))
        game.add_player(
            user.id,
            user.display_name,
            is_host=as_host and new_row.host_id == user.id,
        )
        await self.persist_inputs(session, game)
        await session.commit()
        await self.manager.broadcast(rematch_id)
        return game

    async def remove_player(
        self, session: AsyncSession, user: User, game_id: UUID, player_id: UUID
    ) -> GameSession:
        row = await self.require_host(session, game_id, user)
        game = self._live(row)
        try:
            game.remove_player(player_id)
        except GameRuleError as exc:
            raise _http_for_rule(exc) from exc
        member = await session.get(GamePlayerRow, (game_id, player_id))
        if member:
            await session.delete(member)
        await self.persist_inputs(session, game)
        await session.commit()
        get_playtest_log().emit(
            "player_removed",
            game_id=game_id,
            player_id=player_id,
            join_code=row.join_code,
            by_host=str(user.id),
        )
        await self._close_socket(game_id, player_id, removed_reason="host_removed")
        await self.manager.broadcast(game_id)
        return game

    async def leave(self, session: AsyncSession, user: User, game_id: UUID) -> GameRow:
        """Drop the membership row and the live socket. HTTP alone is not enough."""
        row, member = await self.require_member(session, game_id, user)
        game = self._live(row)
        if user.id in game.state.players:
            game.leave_player(user.id)
        await session.delete(member)
        await self.persist_inputs(session, game)
        await session.commit()
        get_playtest_log().emit(
            "player_left",
            game_id=game_id,
            player_id=user.id,
            join_code=row.join_code,
        )
        await self._close_socket(game_id, user.id)
        return row

    async def _close_socket(
        self, game_id: UUID, player_id: UUID, *, removed_reason: str | None = None
    ) -> None:
        socket = self.manager.detach(game_id, player_id)
        if socket is None:
            return
        try:
            if removed_reason is not None:
                await socket.send_json(envelope("removed", {"reason": removed_reason}))
            await socket.close(code=4403)
        except Exception:
            # The phone may already be gone. Detach is what stops the next view.
            log.warning("socket_close_failed game_id=%s player_id=%s", game_id, player_id)

    async def undo_tag(self, session: AsyncSession, user: User, game_id: UUID) -> GameSession:
        row = await self.require_host(session, game_id, user)
        game = self._live(row)
        try:
            game.undo_tag()
        except GameRuleError as exc:
            raise _http_for_rule(exc) from exc
        await self.persist_inputs(session, game)
        await session.commit()
        return game

    async def purchase(
        self, session: AsyncSession, user: User, game_id: UUID, power_id: str, extra: dict
    ) -> GameSession:
        row, _ = await self.require_member(session, game_id, user)
        game = self._live(row)
        before = game.state.players[user.id].points
        try:
            game.purchase(user.id, power_id, **extra)
        except GameRuleError as exc:
            raise _http_for_rule(exc) from exc
        after = game.state.players[user.id].points
        await self.persist_inputs(session, game)
        await session.commit()
        get_playtest_log().emit(
            "score_change",
            game_id=game_id,
            player_id=user.id,
            join_code=row.join_code,
            reason="purchase",
            power_id=power_id,
            points_before=before,
            points_after=after,
            delta=after - before,
        )
        # Shield / lockdown timers must show on every phone while the effect is live.
        await self.manager.broadcast(game_id)
        return game

    async def taunt(self, session: AsyncSession, user: User, game_id: UUID) -> GameSession:
        row, _ = await self.require_member(session, game_id, user)
        game = self._live(row)
        before = game.state.players[user.id].points
        try:
            game.taunt(user.id)
        except GameRuleError as exc:
            raise _http_for_rule(exc) from exc
        after = game.state.players[user.id].points
        await self.persist_inputs(session, game)
        await session.commit()
        get_playtest_log().emit(
            "score_change",
            game_id=game_id,
            player_id=user.id,
            join_code=row.join_code,
            reason="taunt",
            points_before=before,
            points_after=after,
            delta=after - before,
        )
        return game

    async def ack_safety(self, session: AsyncSession, user: User, game_id: UUID) -> GameSession:
        row = await self.require_host(session, game_id, user)
        game = self._live(row)
        try:
            game.ack_safety(user.id)
        except GameRuleError as exc:
            raise _http_for_rule(exc) from exc
        await self.persist_inputs(session, game)
        await session.commit()
        return game

    async def qr_tag(
        self, session: AsyncSession, user: User, game_id: UUID, token: str
    ) -> GameSession:
        """Apply a QR tag, persist, and push views so the tagged phone drops immediately."""
        row, _ = await self.require_member(session, game_id, user)
        game = self._live(row)
        try:
            hider_id = parse_qr_token(
                token, game_id=game.state.game_id, key=game.qr_signing_key, now=game.clock.now()
            )
            game.claim_tag(TagClaim(user.id, hider_id, qr_token=token))
        except GameRuleError as exc:
            raise _http_for_rule(exc) from exc
        async with self._persist_lock(game_id):
            await self._persist_events(session, game)
            row.status = game.state.phase
            await session.commit()
            self.finalize_persist(game)
        get_playtest_log().emit(
            "tag_claimed",
            game_id=game_id,
            player_id=user.id,
            join_code=row.join_code,
            method="qr",
            phase=game.state.phase,
        )
        # Do not wait for the 1s tick — tagged web/iOS clients must see eliminated now.
        await self.manager.broadcast(game_id)
        return game

    async def pulse_tag(
        self,
        session: AsyncSession,
        user: User,
        game_id: UUID,
        candidates: list[tuple[UUID, float]],
        *,
        heading_deg: float | None = None,
        windup_s: float | None = None,
    ) -> GameSession:
        """Resolve UWB candidates server-side, then persist even on a spent miss."""
        row, _ = await self.require_member(session, game_id, user)
        game = self._live(row)
        method = str(game.module_settings("tag_policy").get("method", "qr"))
        if method != "uwb_pulse":
            raise ApiError(
                ErrorCode.VALIDATION_FAILED,
                "Pulse tagging is not enabled for this game.",
                status_code=422,
            )
        seeker_state = game.state.players.get(user.id)
        cooldown_before = seeker_state.pulse_ready_at_s if seeker_state else None
        try:
            game.claim_pulse(
                user.id, candidates, heading_deg=heading_deg, windup_s=windup_s
            )
        except GameRuleError as exc:
            cooldown_after = (
                game.state.players[user.id].pulse_ready_at_s
                if user.id in game.state.players
                else None
            )
            if cooldown_after != cooldown_before:
                async with self._persist_lock(game_id):
                    await self._persist_events(session, game)
                    row.status = game.state.phase
                    await session.commit()
                    self.finalize_persist(game)
                await self.manager.broadcast(game_id)
            raise _http_for_rule(exc) from exc
        async with self._persist_lock(game_id):
            await self._persist_events(session, game)
            row.status = game.state.phase
            await session.commit()
            self.finalize_persist(game)
        get_playtest_log().emit(
            "tag_claimed",
            game_id=game_id,
            player_id=user.id,
            join_code=row.join_code,
            method="uwb_pulse",
            phase=game.state.phase,
        )
        await self.manager.broadcast(game_id)
        return game

    def _trail_material(self) -> tuple[bytes | None, str]:
        from app.config import get_settings
        from app.crypto import TrailKeyError, load_trail_key

        settings = get_settings()
        try:
            return load_trail_key(settings.manhunt_trail_key), settings.manhunt_trail_key_id
        except TrailKeyError:
            return None, settings.manhunt_trail_key_id

    async def persist_inputs(self, session: AsyncSession, game: GameSession) -> None:
        row = await session.get(GameRow, game.state.game_id)
        if row is not None:
            from app.crypto import TrailKeyError, seal_inputs

            key, key_id = self._trail_material()
            if key is None:
                raise ApiError(
                    ErrorCode.INTERNAL,
                    "The trail key is not configured.",
                    status_code=500,
                )
            try:
                row.inputs = seal_inputs(key, list(game.state.inputs), key_id)
            except TrailKeyError as exc:
                raise ApiError(
                    ErrorCode.INTERNAL,
                    "The replay log could not be sealed.",
                    status_code=500,
                ) from exc
            row.status = game.state.phase
            if game.state.result:
                # Merge, never replace: the row also carries rematch_game_id, which only
                # the rematch flow writes, and this runs on every persist of an ended game.
                row.result = {
                    **(row.result or {}),
                    "winner": game.state.result.winner,
                    "reason": game.state.result.reason,
                }

    async def persist_game(
        self, session: AsyncSession, game: GameSession, *, commit: bool = False
    ) -> None:
        async with self._persist_lock(game.state.game_id):
            await self._persist_events(session, game)
            if commit:
                await session.commit()
                self.finalize_persist(game)

    def finalize_persist(self, game: GameSession) -> None:
        """Advance the DB watermark after commit; broadcast owns pending delivery."""
        high = getattr(game, "_persist_high_seq", None)
        if high is not None and high > game.last_persisted_seq:
            game.last_persisted_seq = int(high)
        game._persist_high_seq = None

    async def _persist_events(self, session: AsyncSession, game: GameSession) -> None:
        """Stage new game_events. Caller must hold `_persist_lock` through commit."""
        from app.config import get_settings
        from app.crypto import encrypt_payload, load_trail_key

        settings = get_settings()
        try:
            key = load_trail_key(settings.manhunt_trail_key)
        except Exception:
            key = None
        floor = int(game.last_persisted_seq or 0)
        # Persist from the full log so a WebSocket broadcast that drained
        # _pending cannot drop sensitive location events.
        rows: list[dict[str, Any]] = []
        high = floor
        for event in game.state.event_log:
            if event.seq <= floor:
                continue
            payload: dict = {"text": event.text, "tone": event.tone}
            for field in ("announcement", "subject_name", "tag_method", "tagger_id", "target_id"):
                if field in event.payload:
                    payload[field] = event.payload[field]
            if event.hide_from_actor and event.player_id is not None:
                # Stored so the timeline can drop it for the actor after a restart.
                payload["hide_from_actor"] = True
                payload["actor_id"] = str(event.player_id)
            if event.sensitive:
                if key is None:
                    continue
                payload = encrypt_payload(key, event.payload, settings.manhunt_trail_key_id)
            rows.append(
                {
                    "game_id": game.state.game_id,
                    "seq": event.seq,
                    "type": event.type,
                    "payload": payload,
                    "sensitive": event.sensitive,
                }
            )
            if event.seq > high:
                high = event.seq
        if rows:
            bind = session.get_bind()
            dialect_name = bind.dialect.name
            if dialect_name == "sqlite":
                from sqlalchemy.dialects.sqlite import insert as dialect_insert
            else:
                from sqlalchemy.dialects.postgresql import insert as dialect_insert
            stmt = (
                dialect_insert(GameEventRow)
                .values(rows)
                .on_conflict_do_nothing(index_elements=["game_id", "seq"])
            )
            await session.execute(stmt)
        game._persist_high_seq = high
        # Drain only after the caller's successful commit via finalize_persist.
        await self.persist_inputs(session, game)

    async def read_trail(self, session: AsyncSession, user: User, game_id: UUID) -> dict:
        await self.require_host(session, game_id, user)
        from app.config import get_settings
        from app.crypto import decrypt_payload, load_trail_key

        settings = get_settings()
        key = load_trail_key(settings.manhunt_trail_key)
        rows = (
            await session.execute(
                select(GameEventRow)
                .where(GameEventRow.game_id == game_id, GameEventRow.sensitive.is_(True))
                .order_by(GameEventRow.seq)
            )
        ).scalars()
        events = []
        for row in rows:
            try:
                payload = decrypt_payload(key, row.payload)
            except Exception:
                # TODO: handle trail key rotation; skip rows this process cannot open.
                continue
            events.append({"seq": row.seq, "type": row.type, "payload": payload})
        session.add(AuditLog(actor_id=user.id, action="trail_read", detail=str(game_id)))
        await session.commit()
        log.info("trail_read game_id=%s actor_id=%s count=%s", game_id, user.id, len(events))
        return {"events": events}

    async def notify_invite(self, session: AsyncSession, user: User, game_id: UUID) -> None:
        row, _ = await self.require_member(session, game_id, user)
        members = (
            await session.execute(select(GamePlayerRow).where(GamePlayerRow.game_id == game_id))
        ).scalars()
        from app.notify import notifier

        for member in members:
            if member.user_id == user.id:
                continue
            token_row = await session.get(DeviceToken, member.user_id)
            notifier.notify(
                member.user_id,
                "Manhunt invite",
                f"Join with code {row.join_code}.",
                {
                    "game_id": str(game_id),
                    "join_code": row.join_code,
                    "device_token": token_row.token if token_row else None,
                },
            )

    async def view(self, session: AsyncSession, user: User, game_id: UUID) -> dict:
        row, _ = await self.require_member(session, game_id, user)
        # Abandoned rows must not rebuild as a fresh lobby on refresh/rejoin.
        if row.status == "abandoned":
            raise ApiError(
                ErrorCode.GAME_NOT_FOUND,
                "That hunt is closed.",
                status_code=404,
            )
        game = self._live(row)
        # Rebuild players if the process just started.
        if not game.state.players:
            members = (
                await session.execute(select(GamePlayerRow).where(GamePlayerRow.game_id == game_id))
            ).scalars()
            for member in members:
                person = await session.get(User, member.user_id)
                if person:
                    player = game.add_player(
                        person.id, person.display_name, person.id == row.host_id
                    )
                    player.role = member.role
                    player.status = member.status
        return build_view(
            game,
            user.id,
            demo_controls_enabled=self.manager.demo_controls_enabled,
        )

    def _reject_duplicate_display_name(self, game: GameSession, user: User) -> None:
        """Block a new seat when another roster member already uses this display name."""
        wanted = _norm_name(user.display_name)
        for player in game.state.players.values():
            if player.player_id == user.id:
                continue
            if _norm_name(player.display_name) == wanted:
                raise ApiError(
                    ErrorCode.DISPLAY_NAME_TAKEN,
                    _name_taken_message(user.display_name),
                    status_code=409,
                )

    async def _retire_sample(
        self,
        session: AsyncSession,
        row: GameRow,
        live: GameSession | None,
    ) -> None:
        """End an in-progress sample so the reserved code can open a new lobby."""
        if live is not None and live.state.phase != "ended":
            live.end(
                f"Sample lobby recycled for a new {row.join_code} join.",
                winner="none",
            )
            await self._persist_events(session, live)
            self.finalize_persist(live)
        row.status = "ended"
        if row.ended_at is None:
            row.ended_at = datetime.now(UTC)
        await session.commit()

    async def _create_sample(self, session: AsyncSession, host: User) -> GameRow:
        """PARK42: the host, five stable bots, classic rules, start after 30 lobby seconds."""
        bots = await self._sample_bots(session)
        host_key = _norm_name(host.display_name)
        for _, bot_name in _SAMPLE_BOTS:
            if _norm_name(bot_name) == host_key:
                raise ApiError(
                    ErrorCode.DISPLAY_NAME_TAKEN,
                    _name_taken_message(host.display_name),
                    status_code=409,
                )
        seed = random.SystemRandom().randint(1, 2**31 - 1)
        preset = classic_preset(
            {
                "head_start": {"enabled": True, "duration": 60, "seeker_lock": "spawn_zone"},
                "zone_shrink": {
                    "enabled": True,
                    "every": 1,
                    "shrink_to": 75,
                    "min_radius_m": 60,
                },
            }
        )
        row = GameRow(
            id=uuid4(),
            join_code=SAMPLE_CODE,
            host_id=host.id,
            status="lobby",
            arena_snapshot=_sample_arena(),
            preset_snapshot=preset,
            seed=seed,
            inputs=[],
        )
        session.add(row)
        session.add(GamePlayerRow(game_id=row.id, user_id=host.id, role="unassigned"))
        for bot in bots:
            session.add(GamePlayerRow(game_id=row.id, user_id=bot.id, role="unassigned"))
        await session.commit()
        game = self.manager.register(
            row.id, row.arena_snapshot, row.preset_snapshot, seed, SAMPLE_CODE
        )
        game.add_player(host.id, host.display_name, is_host=True)
        order = list(bots)
        game.rng.shuffle(order)
        for bot in order:
            game.add_player(bot.id, bot.display_name, is_host=False)
        roles = preset.get("modules", {}).get("roles", {})
        player_count = len(game.state.players)
        if player_count >= 2:
            if "seeker_count" in roles:
                seekers = max(1, min(int(roles["seeker_count"]), player_count - 1))
                game.assign_roles_random(seekers)
            else:
                hiders = max(1, min(int(roles.get("hider_count", 1)), player_count - 1))
                game.assign_hiders_random(hiders)
        for player in game.state.players.values():
            member = await session.get(GamePlayerRow, (row.id, player.player_id))
            if member is not None:
                member.role = player.role
        game.sample_start_after_s = 30
        game.state.lobby_starts_in_s = 30
        game.demo = DemoState.initial(game, bot_ids=[b.id for b in order])
        BotDriver.seed_positions(game)
        # TODO: a restart during this countdown does not re-arm the 30s start.
        await self.persist_inputs(session, game)
        await session.commit()
        await self.manager.broadcast(row.id)
        return row

    async def _create_incognito_sample(self, session: AsyncSession, host: User) -> GameRow:
        """MERC42: the host, five stable bots, incognito rules, start after 30 lobby seconds."""
        bots = await self._sample_bots(session)
        host_key = _norm_name(host.display_name)
        for _, bot_name in _SAMPLE_BOTS:
            if _norm_name(bot_name) == host_key:
                raise ApiError(
                    ErrorCode.DISPLAY_NAME_TAKEN,
                    _name_taken_message(host.display_name),
                    status_code=409,
                )
        seed = random.SystemRandom().randint(1, 2**31 - 1)
        preset = incognito_preset(
            {
                "head_start": {"enabled": True, "duration": 60, "seeker_lock": "spawn_zone"},
                "zone_shrink": {
                    "enabled": True,
                    "every": 1,
                    "shrink_to": 75,
                    "min_radius_m": 60,
                },
                "floors": {"enforced": True},
            }
        )
        row = GameRow(
            id=uuid4(),
            join_code=INCOGNITO_SAMPLE_CODE,
            host_id=host.id,
            status="lobby",
            arena_snapshot=_sample_mall_arena(),
            preset_snapshot=preset,
            seed=seed,
            inputs=[],
        )
        session.add(row)
        session.add(GamePlayerRow(game_id=row.id, user_id=host.id, role="unassigned"))
        for bot in bots:
            session.add(GamePlayerRow(game_id=row.id, user_id=bot.id, role="unassigned"))
        await session.commit()
        game = self.manager.register(
            row.id,
            row.arena_snapshot,
            row.preset_snapshot,
            seed,
            INCOGNITO_SAMPLE_CODE,
        )
        game.add_player(host.id, host.display_name, is_host=True)
        order = list(bots)
        game.rng.shuffle(order)
        for bot in order:
            game.add_player(bot.id, bot.display_name, is_host=False)
        roles = preset.get("modules", {}).get("roles", {})
        player_count = len(game.state.players)
        if player_count >= 2:
            if "seeker_count" in roles:
                seekers = max(1, min(int(roles["seeker_count"]), player_count - 1))
                game.assign_roles_random(seekers)
            else:
                hiders = max(1, min(int(roles.get("hider_count", 1)), player_count - 1))
                game.assign_hiders_random(hiders)
        for player in game.state.players.values():
            member = await session.get(GamePlayerRow, (row.id, player.player_id))
            if member is not None:
                member.role = player.role
        game.sample_start_after_s = 30
        game.state.lobby_starts_in_s = 30
        game.demo = DemoState.initial(game, bot_ids=[b.id for b in order])
        BotDriver.seed_positions(game)
        # TODO: a restart during this countdown does not re-arm the 30s start.
        await self.persist_inputs(session, game)
        await session.commit()
        await self.manager.broadcast(row.id)
        return row

    async def _sample_bots(self, session: AsyncSession) -> list[User]:
        bots: list[User] = []
        for handle, name in _SAMPLE_BOTS:
            row = await session.scalar(select(User).where(User.dev_handle == handle))
            if row is None:
                row = User(id=uuid4(), dev_handle=handle, display_name=name)
                session.add(row)
                await session.flush()
            bots.append(row)
        return bots

    async def _unique_code(self, session: AsyncSession) -> str:
        for _ in range(20):
            code = generate()
            taken = await session.scalar(
                select(GameRow.id).where(
                    GameRow.join_code == code,
                    GameRow.status.notin_(["ended", "abandoned"]),
                )
            )
            if taken is None:
                return code
        raise ApiError(ErrorCode.INTERNAL, "Could not allocate a join code.", status_code=500)
