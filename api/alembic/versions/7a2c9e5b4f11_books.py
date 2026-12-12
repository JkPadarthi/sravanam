"""books — the middle level of series → book → chapter

Jk named the model: "ramayanam — series, kanda — book, audio files as chapters."
The media tree always had those three levels; ingest flattened the middle one into
`series`, so each kanda became its own series and finishing Bala 7 ended the epic.

This migration keeps every `items.id` — progress, downloads and requests point at
items, and re-ingesting would have destroyed them.

Revision ID: 7a2c9e5b4f11
Revises: 4d2e8f1a9c33
Create Date: 2026-12-11
"""
from alembic import op
import sqlalchemy as sa

revision = "7a2c9e5b4f11"
down_revision = "4d2e8f1a9c33"
branch_labels = None
depends_on = None

# Epic ordering for the library list: the two itihasas first, miscellany last.
EPIC_ORDER = {"Sampoorna_Ramayanam": 0, "Mahabharatam_Chaganti": 1}
# Single-work collections move into one "Granthas" series as books, per Jk:
# "make them book level, instead of series level" — D, with each work's own art.
GRANTHA_CATEGORY = "Granthas"
GRANTHA_CATEGORIES = ("Bhagavad_Gita", "Srimad_Bhagavatam")
GRANTHA_ORDER = 900


def _human(name: str) -> str:
    return name.replace("_", " ").strip()


def upgrade() -> None:
    op.create_table(
        "books",
        sa.Column("id", sa.Integer(), primary_key=True),
        sa.Column("series_id", sa.Integer(), sa.ForeignKey("series.id"), nullable=False),
        sa.Column("title", sa.String(length=200), nullable=False),
        sa.Column("sort_order", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("cover_path", sa.String(length=500), nullable=True),
    )
    op.create_index("ix_books_series_id", "books", ["series_id"])
    op.add_column("items", sa.Column("book_id", sa.Integer(), sa.ForeignKey("books.id"), nullable=True))
    op.create_index("ix_items_book_id", "items", ["book_id"])

    bind = op.get_bind()
    rows = bind.execute(
        sa.text(
            "SELECT id, title, category, sort_order, speaker_id, cover_path "
            "FROM series ORDER BY category, sort_order, title"
        )
    ).mappings().all()
    if not rows:  # fresh database: nothing to migrate
        return

    groups: dict[str, list] = {}
    for r in rows:
        groups.setdefault(r["category"] or "", []).append(r)

    def new_series(title: str, category: str, sort_order: int, speaker_id) -> int:
        return bind.execute(
            sa.text(
                "INSERT INTO series (title, category, sort_order, speaker_id) "
                "VALUES (:t, :c, :o, :s) RETURNING id"
            ),
            {"t": title, "c": category, "o": sort_order, "s": speaker_id},
        ).scalar_one()

    def new_book(series_id: int, title: str, sort_order: int, cover_path) -> int:
        return bind.execute(
            sa.text(
                "INSERT INTO books (series_id, title, sort_order, cover_path) "
                "VALUES (:s, :t, :o, :c) RETURNING id"
            ),
            {"s": series_id, "t": title, "o": sort_order, "c": cover_path},
        ).scalar_one()

    moved: list[tuple[int, int, int]] = []  # (old series id, new series id, book id)

    # 1. The two epics: one series each, books in ORDER_MAP order.
    for category, members in groups.items():
        if category in GRANTHA_CATEGORIES:
            continue
        epic_id = new_series(
            _human(category), category, EPIC_ORDER.get(category, 800), members[0]["speaker_id"]
        )
        for m in members:
            book_id = new_book(epic_id, m["title"], m["sort_order"], m["cover_path"])
            moved.append((m["id"], epic_id, book_id))

    # 2. Gita and Bhagavatam become books of one "Granthas" series.
    granthas = [m for c in GRANTHA_CATEGORIES if c in groups for m in groups[c]]
    if granthas:
        holder = new_series(
            GRANTHA_CATEGORY, GRANTHA_CATEGORY, GRANTHA_ORDER, granthas[0]["speaker_id"]
        )
        for order, m in enumerate(granthas):
            book_id = new_book(holder, m["title"], order, m["cover_path"])
            moved.append((m["id"], holder, book_id))

    # 3. Repoint the chapters, keeping their ids.
    for old_id, new_series_id, book_id in moved:
        bind.execute(
            sa.text("UPDATE items SET series_id = :s, book_id = :b WHERE series_id = :o"),
            {"s": new_series_id, "b": book_id, "o": old_id},
        )

    # 4. Only now drop the flattened rows.
    old_ids = [old for old, _, _ in moved]
    bind.execute(sa.text("DELETE FROM series WHERE id = ANY(:ids)"), {"ids": old_ids})


def downgrade() -> None:
    """Put each book back where it was as its own series, then drop the table."""
    bind = op.get_bind()
    books = bind.execute(
        sa.text(
            "SELECT b.id, b.title, b.sort_order, b.cover_path, s.category, s.speaker_id, "
            "       s.description "
            "FROM books b JOIN series s ON s.id = b.series_id "
            "ORDER BY b.series_id, b.sort_order"
        )
    ).mappings().all()

    for b in books:
        old_id = bind.execute(
            sa.text(
                "INSERT INTO series (title, category, sort_order, speaker_id, description, cover_path) "
                "VALUES (:t, :c, :o, :s, :d, :cv) RETURNING id"
            ),
            {
                "t": b["title"],
                "c": b["category"],
                "o": b["sort_order"],
                "s": b["speaker_id"],
                "d": b["description"],
                "cv": b["cover_path"],
            },
        ).scalar_one()
        bind.execute(
            sa.text("UPDATE items SET series_id = :s, book_id = NULL WHERE book_id = :b"),
            {"s": old_id, "b": b["id"]},
        )

    # Series rows that exist only because books were merged into them. This has to
    # run AFTER the books table is gone: books.series_id still references them, and
    # a foreign key does not care that the child rows are about to be dropped.
    op.drop_index("ix_items_book_id", table_name="items")
    op.drop_column("items", "book_id")
    op.drop_index("ix_books_series_id", table_name="books")
    op.drop_table("books")

    bind.execute(
        sa.text(
            "DELETE FROM series s WHERE NOT EXISTS (SELECT 1 FROM items i WHERE i.series_id = s.id)"
        )
    )
