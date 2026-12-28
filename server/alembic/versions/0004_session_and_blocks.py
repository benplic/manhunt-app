"""Session invalidation timestamp and server-side player blocks.

Revision ID: 0004_session_and_blocks
Revises: 0003_dev_secret_hash
Create Date: 2026-12-28

"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "0004_session_and_blocks"
down_revision: str | None = "0003_dev_secret_hash"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column(
        "users",
        sa.Column("session_invalid_before", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_table(
        "player_blocks",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("blocker_id", sa.Uuid(), nullable=False),
        sa.Column("blocked_id", sa.Uuid(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.func.now()),
        sa.ForeignKeyConstraint(["blocker_id"], ["users.id"]),
        sa.ForeignKeyConstraint(["blocked_id"], ["users.id"]),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("blocker_id", "blocked_id"),
    )


def downgrade() -> None:
    op.drop_table("player_blocks")
    op.drop_column("users", "session_invalid_before")