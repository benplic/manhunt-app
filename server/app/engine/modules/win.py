from __future__ import annotations

from typing import TYPE_CHECKING, Any, ClassVar

from app.engine.modules.base import BaseModule
from app.engine.state import PlayerState, WinResult

if TYPE_CHECKING:
    from app.engine.session import GameSession


class WinModule(BaseModule):
    module_id: ClassVar[str] = "win"

    def on_start(self, s: GameSession) -> None:
        limit_min = int(self.settings.get("time_limit", 30))
        s.state.time_limit_remaining_s = limit_min * 60

    def on_tick(self, s: GameSession) -> None:
        if s.state.time_limit_remaining_s is None:
            return
        if s.state.phase in {"active", "head_start"}:
            s.state.time_limit_remaining_s = max(0, s.state.time_limit_remaining_s - 1)

    def check_win(self, s: GameSession) -> WinResult | None:
        if not bool(self.settings.get("enabled", True)):
            return None
        if s.state.phase in {"lobby", "ended"}:
            return None
        structure = str(s.module_settings("roles").get("hunt_structure", "teams"))
        if structure == "assigned_targets":
            standing = _check_last_standing(s)
            if standing is not None:
                return standing
            return _check_timeout_leader(s)
        if structure == "ffa":
            if bool(self.settings.get("ffa_last_standing", False)):
                standing = _check_last_standing(s)
                if standing is not None:
                    return standing
            return _check_timeout_leader(s)
        return _check_teams_win(s, self.settings)


def _alive_players(s: GameSession) -> list[PlayerState]:
    return [p for p in s.state.players.values() if p.status != "eliminated"]


def _check_last_standing(s: GameSession) -> WinResult | None:
    alive = _alive_players(s)
    if len(s.state.players) < 2 or len(alive) != 1:
        return None
    return _player_win(s, alive[0], "Last player standing.")


def _timed_out(s: GameSession) -> bool:
    remaining = s.state.time_limit_remaining_s
    return remaining is not None and remaining <= 0 and s.state.phase == "active"


def _check_timeout_leader(s: GameSession) -> WinResult | None:
    if not _timed_out(s):
        return None
    players = list(s.state.players.values())
    leader = _rank_by_score(s, players)[0]
    return _player_win(s, leader, "Time ran out — most tags.")


def _rank_by_score(s: GameSession, players: list[PlayerState]) -> list[PlayerState]:
    def survival_score(player: PlayerState) -> int:
        if player.status == "eliminated":
            return player.eliminated_at_game_s or 0
        return s.state.game_elapsed_s

    return sorted(
        players,
        key=lambda p: (-p.eliminations, survival_score(p), str(p.player_id)),
    )


def _player_win(s: GameSession, player: PlayerState, reason: str) -> WinResult:
    return WinResult(
        winner=str(player.player_id),
        reason=f"{player.display_name} wins. {reason}",
    )


def _check_teams_win(s: GameSession, settings: dict[str, Any]) -> WinResult | None:
    condition = settings.get("condition", "either")
    hiders = [p for p in s.state.players.values() if p.role == "hider"]
    still_in = [p for p in hiders if p.status != "eliminated"]
    all_caught = bool(hiders) and not still_in
    timed_out = _timed_out(s)
    if all_caught and condition in {"all_caught", "either"}:
        return WinResult(winner="seekers", reason="All hiders were tagged.")
    if timed_out and condition in {"time_limit", "either"}:
        return WinResult(winner="hiders", reason="Time ran out.")
    return None