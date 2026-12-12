"""items.index_no becomes the chapter's position in the whole epic

`index_no` does double duty in the clients: it is the "Episode N" label and the
sort key. Books renumbered it per kanda (1–7 in Bala, then 1–7 again in Ayodhya),
and the app sorts by it — so an installed 1.8.6 build would interleave the six
kandas: Bala 1, Ayodhya 1, Aranya 1, …

Renumbering series-wide (Bala 1–7, Ayodhya 8–14, …) keeps the order right on every
client, including the ones already installed. Within a book the new clients count
for themselves, so the label stays useful.

Revision ID: 8b3d1f6c2a45
Revises: 7a2c9e5b4f11
Create Date: 2026-12-12
"""
from alembic import op
import sqlalchemy as sa

revision = "8b3d1f6c2a45"
down_revision = "7a2c9e5b4f11"
branch_labels = None
depends_on = None


def upgrade() -> None:
    # Order by the book first, then the chapter within it, then id as a tiebreak:
    # exactly the order the server hands out and the client should reproduce.
    op.execute(
        """
        WITH ordered AS (
            SELECT i.id,
                   row_number() OVER (
                       PARTITION BY i.series_id
                       ORDER BY b.sort_order NULLS LAST, i.index_no, i.id
                   ) AS rn
              FROM items i
              LEFT JOIN books b ON b.id = i.book_id
        )
        UPDATE items SET index_no = ordered.rn
          FROM ordered
         WHERE items.id = ordered.id
        """
    )


def downgrade() -> None:
    """Back to numbering within each book."""
    op.execute(
        """
        WITH ordered AS (
            SELECT i.id,
                   row_number() OVER (
                       PARTITION BY i.series_id, i.book_id
                       ORDER BY i.index_no, i.id
                   ) AS rn
              FROM items i
        )
        UPDATE items SET index_no = ordered.rn
          FROM ordered
         WHERE items.id = ordered.id
        """
    )
