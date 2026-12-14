from __future__ import annotations

from typing import TYPE_CHECKING, ClassVar

from app.engine.modules.base import BaseModule

if TYPE_CHECKING:
    from app.engine.session import GameSession


class RolesModule(BaseModule):
    module_id: ClassVar[str] = "roles"

    def on_start(self, s: GameSession) -> None:
        if str(self.settings.get("hunt_structure", "teams")) != "assigned_targets":
            return
        assign_target_ring(s)


def assign_target_ring(s: GameSession) -> None:
    """Shuffle players into a single ring: each hunter's pulse target is the next in order."""
    ids = list(s.state.players.keys())
    if len(ids) < 2:
        return
    order = ids[:]
    s.rng.shuffle(order)
    mapping: dict[str, str] = {}
    for index, player_id in enumerate(order):
        target_id = order[(index + 1) % len(order)]
        s.state.players[player_id].current_target_id = target_id
        mapping[str(player_id)] = str(target_id)
    s._note_input("assigned_targets_ring", {"targets": mapping})