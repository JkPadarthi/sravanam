"""download_ticket table

Revision ID: d9e3f2a1b8c4
Revises: b5e7c2d4a913
Create Date: 2026-12-19 17:30:00.000000

"""
from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

revision = "d9e3f2a1b8c4"
down_revision = "b5e7c2d4a913"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "download_tickets",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("user_id", sa.Integer(), nullable=False),
        sa.Column("item_id", sa.Integer(), nullable=False),
        sa.Column("ticket_hash", sa.String(64), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.text("now()"), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["item_id"], ["items.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("ticket_hash", name="uq_download_tickets_ticket_hash"),
    )
    op.create_index("ix_download_tickets_user_id", "download_tickets", ["user_id"])
    op.create_index("ix_download_tickets_item_id", "download_tickets", ["item_id"])
    op.create_index("ix_download_tickets_expires_at", "download_tickets", ["expires_at"])


def downgrade():
    op.drop_index("ix_download_tickets_expires_at", table_name="download_tickets")
    op.drop_index("ix_download_tickets_item_id", table_name="download_tickets")
    op.drop_index("ix_download_tickets_user_id", table_name="download_tickets")
    op.drop_table("download_tickets")
