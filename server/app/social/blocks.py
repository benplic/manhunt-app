"""Server-side player blocks for join refusal."""

from __future__ import annotations

from uuid import UUID

from sqlalchemy import and_, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import PlayerBlockRow
from app.errors import ApiError, ErrorCode


async def upsert_block(session: AsyncSession, blocker_id: UUID, blocked_id: UUID) -> None:
    if blocker_id == blocked_id:
        raise ApiError(ErrorCode.VALIDATION_FAILED, "Cannot block yourself.", status_code=422)
    existing = await session.scalar(
        select(PlayerBlockRow).where(
            PlayerBlockRow.blocker_id == blocker_id,
            PlayerBlockRow.blocked_id == blocked_id,
        )
    )
    if existing is None:
        session.add(PlayerBlockRow(blocker_id=blocker_id, blocked_id=blocked_id))


async def remove_block(session: AsyncSession, blocker_id: UUID, blocked_id: UUID) -> None:
    row = await session.scalar(
        select(PlayerBlockRow).where(
            PlayerBlockRow.blocker_id == blocker_id,
            PlayerBlockRow.blocked_id == blocked_id,
        )
    )
    if row is not None:
        await session.delete(row)


async def assert_can_play_together(
    session: AsyncSession, host_id: UUID, guest_id: UUID
) -> None:
    """Refuse when either player has blocked the other."""
    if host_id == guest_id:
        return
    row = await session.scalar(
        select(PlayerBlockRow).where(
            or_(
                and_(
                    PlayerBlockRow.blocker_id == host_id,
                    PlayerBlockRow.blocked_id == guest_id,
                ),
                and_(
                    PlayerBlockRow.blocker_id == guest_id,
                    PlayerBlockRow.blocked_id == host_id,
                ),
            )
        )
    )
    if row is not None:
        raise ApiError(
            ErrorCode.FORBIDDEN,
            "You cannot join this game.",
            status_code=403,
        )