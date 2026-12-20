"""merge: lang + download_ticket

Revision ID: de78ab875805
Revises: c6f3a1d8e2b7, d9e3f2a1b8c4
Create Date: 2026-12-19 17:39:31.045481

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = 'de78ab875805'
down_revision: Union[str, None] = ('c6f3a1d8e2b7', 'd9e3f2a1b8c4')
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    pass


def downgrade() -> None:
    pass