"""FastAPI router for PARK42 demo controls."""

from __future__ import annotations

import logging
from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends
from pydantic import BaseModel, ConfigDict
from sqlalchemy.ext.asyncio import AsyncSession

from app.demo.controls import apply_demo_action
from app.engine.views import build_view
from app.errors import ApiError, ErrorCode, GameRuleError
from app.games.join_limit import HostActionRateLimiter
from app.games.service import GameService

log = logging.getLogger("manhunt.demo")

# Any member may call these even when demo controls are globally disabled.
_MEMBER_DEMO_ACTIONS = frozenset({"move_me", "demo_seeker_tag"})

DEMO_ACTIONS = frozenset(
    {
        "set_speed",
        "skip",
        "force_tag",
        "switch_team",
        "end_phase",
        "force_reveal",
        "add_points",
        "bot_go_dark",
        "bot_oob",
        "move_me",
        "lobby_hold",
        "set_seeker_lock",
        "go_to_bot",
        "freeze_bots",
        "blow_cover",
        "demo_seeker_tag",
        "bot_walkie_answer",
    }
)


class DemoActionIn(BaseModel):
    model_config = ConfigDict(extra="allow")
    action: str


def bind_demo_routes(get_session, current_user, service: GameService, get_settings):
    router = APIRouter(prefix="/v1", tags=["demo"])
    demo_limiter = HostActionRateLimiter(limit=60)

    @router.post("/games/{game_id}/demo")
    async def demo_action(
        game_id: UUID,
        body: DemoActionIn,
        session: AsyncSession = Depends(get_session),
        user=Depends(current_user),
    ) -> dict[str, Any]:
        settings = get_settings()
        action = body.action.strip()
        if action not in DEMO_ACTIONS:
            raise ApiError(
                ErrorCode.VALIDATION_FAILED,
                "Unknown demo action.",
                status_code=422,
            )
        controls_on = settings.demo_controls_enabled
        if not controls_on and action not in _MEMBER_DEMO_ACTIONS:
            raise ApiError(ErrorCode.GAME_NOT_FOUND, "Not found.", status_code=404)

        demo_limiter.hit_user(user.id)

        await service.require_member(session, game_id, user)
        game = service.manager.get(game_id)
        if game is None or game.demo is None:
            raise ApiError(
                ErrorCode.GAME_NOT_FOUND,
                "Demo controls are only available in the sample lobby.",
                status_code=404,
            )

        player = game.state.players.get(user.id)
        if player is None:
            raise ApiError(ErrorCode.NOT_A_MEMBER, "You are not in this game.", status_code=403)
        if action not in _MEMBER_DEMO_ACTIONS and not player.is_host:
            raise ApiError(
                ErrorCode.NOT_HOST, "Only the host can use demo controls.", status_code=403
            )

        params = body.model_dump(exclude={"action"})
        log.info("demo_action game_id=%s", game_id)
        try:
            apply_demo_action(game, user.id, action, params)
        except GameRuleError as exc:
            status = 422 if exc.code == ErrorCode.VALIDATION_FAILED else 409
            raise ApiError(exc.code, exc.message, status_code=status) from exc

        await service.persist_game(session, game, commit=True)
        await service.manager.broadcast(game_id)
        return build_view(
            game,
            user.id,
            demo_controls_enabled=controls_on,
        )

    return router