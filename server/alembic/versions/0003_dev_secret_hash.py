"""Bind dev accounts to a server-issued device secret.

Revision ID: 0003_dev_secret_hash
Revises: 0002_device_tokens
Create Date: 2026-12-27

"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "0003_dev_secret_hash"
down_revision: str | None = "0002_device_tokens"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column("users", sa.Column("dev_secret_hash", sa.String(length=64), nullable=True))


def downgrade() -> None:
    op.drop_column("users", "dev_secret_hash")
