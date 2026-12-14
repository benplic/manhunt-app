"""Blind Lobby: redact other players' identities until a successful tag involves the viewer."""

from __future__ import annotations

from typing import Any
from uuid import UUID

from app.engine.state import GameState, PlayerState


def blind_lobby_enabled(preset: dict[str, Any]) -> bool:
    if not _is_incognito_preset(preset):
        return False
    modules = preset.get("modules", {})
    blind = modules.get("blind_lobby", {})
    return bool(blind.get("enabled", False))


def blind_lobby_label(state: GameState, player_id: UUID) -> str:
    order = sorted(state.players.keys(), key=lambda uid: str(uid))
    index = order.index(player_id) + 1
    return f"Player #{index}"


def identity_visible(
    preset: dict[str, Any], viewer: PlayerState, player: PlayerState
) -> bool:
    if player.player_id == viewer.player_id:
        return True
    if not blind_lobby_enabled(preset):
        return True
    return player.player_id in viewer.blind_lobby_known


def display_name_for(
    preset: dict[str, Any], state: GameState, viewer: PlayerState, player: PlayerState
) -> str:
    if identity_visible(preset, viewer, player):
        return player.display_name
    return blind_lobby_label(state, player.player_id)


def record_tag_reveal(
    preset: dict[str, Any], state: GameState, seeker_id: UUID, hider_id: UUID
) -> None:
    """After a successful tag, the two participants may see each other's names."""
    if not blind_lobby_enabled(preset):
        return
    _mutual_blind_lobby_known(state, seeker_id, hider_id)


def record_walkie_reveal(
    preset: dict[str, Any], state: GameState, player_a: UUID, player_b: UUID
) -> None:
    """Walkie-Talkie mutual unlock breaks Blind Lobby between the two players."""
    if not blind_lobby_enabled(preset):
        return
    _mutual_blind_lobby_known(state, player_a, player_b)


def _mutual_blind_lobby_known(state: GameState, player_a: UUID, player_b: UUID) -> None:
    a = state.players.get(player_a)
    b = state.players.get(player_b)
    if a is not None:
        a.blind_lobby_known.add(player_b)
    if b is not None:
        b.blind_lobby_known.add(player_a)


def _is_incognito_preset(preset: dict[str, Any]) -> bool:
    modules = preset.get("modules", {})
    tag_method = str(modules.get("tag_policy", {}).get("method", "qr"))
    return tag_method == "uwb_pulse" or preset.get("id") == "incognito"