"""Multi-floor enforcement — wrong-floor policy mirrors out-of-bounds when enabled."""

from __future__ import annotations

from typing import TYPE_CHECKING, ClassVar

from app.engine.modules.base import BaseModule

if TYPE_CHECKING:
    from app.engine.session import GameSession
    from app.engine.state import PlayerState


class FloorsModule(BaseModule):
    module_id: ClassVar[str] = "floors"

    def on_tick(self, s: GameSession) -> None:
        if not bool(self.settings.get("enforced", False)):
            return
        allowed = {floor.id for floor in s.state.arena.floors}
        if not allowed:
            return
        countdown = int(self.settings.get("wrong_floor_countdown", 15))
        unknown_grace_s = int(self.settings.get("unknown_grace_s", 30))
        active_elapsed = _active_elapsed_s(s)
        for player in s.state.players.values():
            wrong = _is_wrong_floor(player, allowed, unknown_grace_s, active_elapsed)
            if s.state.phase == "head_start":
                if wrong:
                    player.floor_phase = "warning"
                    player.floor_remaining_s = None
                else:
                    player.floor_phase = "inside"
                    player.floor_remaining_s = None
            else:
                _advance_floor(player, wrong, countdown)
                if (
                    player.role == "hider"
                    and player.floor_phase == "penalized"
                    and player.status == "active"
                ):
                    player.status = "eliminated"
                    s.emit(
                        "wrong_floor",
                        {
                            "text": f"{player.display_name} was tagged on the wrong floor.",
                            "announcement": "player_tagged_wrong_floor",
                            "subject_name": player.display_name,
                        },
                        player_id=player.player_id,
                        tone="warning",
                    )
            player.wrong_floor_revealed = (
                player.role == "seeker" and player.floor_phase != "inside"
            )


def _active_elapsed_s(s: GameSession) -> int:
    hs = s.module_settings("head_start")
    head_start_s = int(hs.get("duration", 60)) if bool(hs.get("enabled", True)) else 0
    return max(0, s.state.game_elapsed_s - head_start_s)


def _is_wrong_floor(
    player: PlayerState,
    allowed: set[str],
    unknown_grace_s: int,
    active_elapsed: int,
) -> bool:
    if player.floor_id in allowed:
        return False
    if player.floor_id is None and active_elapsed < unknown_grace_s:
        return False
    return True


def _advance_floor(player: PlayerState, is_wrong: bool, countdown: int) -> None:
    if not is_wrong:
        player.floor_phase = "inside"
        player.floor_remaining_s = None
        return
    if player.floor_phase == "inside":
        player.floor_phase = "warning"
        player.floor_remaining_s = None
    elif player.floor_phase == "warning":
        player.floor_phase = "countdown"
        player.floor_remaining_s = countdown
    elif player.floor_phase == "countdown":
        remaining = (player.floor_remaining_s or 1) - 1
        if remaining <= 0:
            player.floor_phase = "penalized"
            player.floor_remaining_s = None
        else:
            player.floor_remaining_s = remaining
    # penalized stays until they return to an allowed floor