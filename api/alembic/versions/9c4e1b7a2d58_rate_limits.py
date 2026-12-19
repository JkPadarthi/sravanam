"""rate_limits — fixed-window counters for login / register

Kept in Postgres rather than worker memory: prod runs two uvicorn workers, and a
per-process counter would quietly double every limit.

Revision ID: 9c4e1b7a2d58
Revises: 8b3d1f6c2a45
Create Date: 2026-12-19
"""
from alembic import op
import sqlalchemy as sa

revision = "9c4e1b7a2d58"
down_revision = "8b3d1f6c2a45"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "rate_limits",
        sa.Column("key", sa.String(length=120), primary_key=True),
        sa.Column("count", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_rate_limits_expires_at", "rate_limits", ["expires_at"])


def downgrade() -> None:
    op.drop_index("ix_rate_limits_expires_at", table_name="rate_limits")
    op.drop_table("rate_limits")
