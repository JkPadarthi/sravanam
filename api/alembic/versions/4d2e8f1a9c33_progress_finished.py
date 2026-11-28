"""progress.finished — keep the row, flag the end

Revision ID: 4d2e8f1a9c33
Revises: 3c1f2a9b7d10
Create Date: 2026-11-28
"""
from alembic import op
import sqlalchemy as sa

revision = "4d2e8f1a9c33"
down_revision = "3c1f2a9b7d10"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "progress",
        sa.Column("finished", sa.Boolean(), nullable=False, server_default=sa.false()),
    )
    op.create_index("ix_progress_finished", "progress", ["finished"])
    # Rows the old clients left parked at the very end are finished chapters.
    op.execute(
        """
        UPDATE progress p
           SET finished = true
          FROM items i
         WHERE i.id = p.item_id
           AND i.duration_s >= 60
           AND p.position_s >= i.duration_s - 20
        """
    )


def downgrade() -> None:
    op.drop_index("ix_progress_finished", table_name="progress")
    op.drop_column("progress", "finished")
