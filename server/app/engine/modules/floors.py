"""Multi-floor enforcement. Wrong-floor policy is implemented in Task 10."""

from __future__ import annotations

from typing import TYPE_CHECKING, ClassVar

from app.engine.modules.base import BaseModule

if TYPE_CHECKING:
    from app.engine.session import GameSession


class FloorsModule(BaseModule):
    module_id: ClassVar[str] = "floors"

    def on_tick(self, s: GameSession) -> None:
        # TODO: Task 10 — wrong-floor warning, countdown, and penalties.
        return None