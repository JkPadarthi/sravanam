"""users.lang — the app language mails are sent in

Nullable on purpose: existing rows stay NULL (bilingual mail) until the app
reports a language; nothing is guessed.

Revision ID: c6f3a1d8e2b7
Revises: b5e7c2d4a913
Create Date: 2026-12-19
"""
from alembic import op
import sqlalchemy as sa

revision = "c6f3a1d8e2b7"
down_revision = "b5e7c2d4a913"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("users", sa.Column("lang", sa.String(2), nullable=True))
    op.create_check_constraint("ck_users_lang", "users", "lang IN ('te', 'en')")


def downgrade() -> None:
    op.drop_constraint("ck_users_lang", "users", type_="check")
    op.drop_column("users", "lang")
