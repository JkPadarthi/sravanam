"""series cover art

Revision ID: 3c1f2a9b7d10
Revises: 8418e72832b5
Create Date: 2026-11-27 23:30:00

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "3c1f2a9b7d10"
down_revision: Union[str, None] = "8418e72832b5"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column("series", sa.Column("cover_path", sa.String(length=500), nullable=True))


def downgrade() -> None:
    op.drop_column("series", "cover_path")
