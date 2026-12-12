"""Sravanam ingest — scan MEDIA_ROOT tree into speakers/series/items (idempotent).

Run inside the api container:
    docker compose exec api python -m app.ingest [--dry-run]

Layout:  /media/<Category>/<Series>/<episode>.mp3
         e.g. /media/Sampoorna_Ramayanam/Sundara_Kanda/Sundara_7.mp3
     or  /media/<Collection>/<episode>.mp3   (a flat collection is one series)
         e.g. /media/Bhagavad_Gita/001 - 1. Bhagavad Gita part 1 by ....mp3

The whole scan runs in one transaction: --dry-run rolls it back, so nothing is
persisted. Items whose file has disappeared are reported as `missing` but not
deleted, because progress/download/request rows reference them.
"""
import argparse
import re
import sys
from pathlib import Path

from mutagen.mp3 import MP3

from app import models
from app.config import settings
from app.db import SessionLocal

SPEAKER = "Chaganti Koteswara Rao"
SKIP_DIRS = {"kanda_clips", "_mono", "waste", "covers"}
# First match wins; case-insensitive. Square images look best.
COVER_NAMES = ("cover", "folder", "front", "artwork")
COVER_EXTS = (".jpg", ".jpeg", ".png", ".webp")

PARVA_ORDER = [
    "Adi", "Sabha", "Aranya", "Virata", "Udyoga", "Bheeshma", "Drona", "Karna",
    "Salya", "Sauptika", "Stree", "Shanti", "Anushasana", "Aswamedha",
    "Ashramavasa", "Mausala", "Mahaprasthanika", "Svargarohana",
]
KANDA_ORDER = ["Bala", "Ayodhya", "Aranya", "Kishkindha", "Sundara", "Yuddha"]

ORDER_MAP = {}
for _map in (PARVA_ORDER, KANDA_ORDER):
    for _i, _name in enumerate(_map):
        ORDER_MAP[_name] = _i

# Series that own the library list, in reading order. A flat collection does not
# become a series of its own — it is one work, i.e. a book of `GRANTHA_SERIES`.
# See docs/BOOKS.md for the model and the migration that established it.
EPIC_ORDER = {"Sampoorna_Ramayanam": 0, "Mahabharatam_Chaganti": 1}
GRANTHA_SERIES = "Granthas"
GRANTHA_ORDER = 900  # last, so the epics own the start of the library


class IngestError(RuntimeError):
    pass


def _human(name: str) -> str:
    return name.replace("_", " ").strip()


_LEADING_NUMBER = re.compile(r"^\s*(\d+)\s*[-._ ]")


def _item_index(stem: str) -> int:
    """'001 - 1. Bhagavad Gita part 1 …' -> 1 (leading number wins: the playlist
    position, which stays right even when the title text is mislabelled);
    'Sundara_7' -> 7 ; 'Adi_12_old' -> 0 (fallback to filename order)."""
    m = _LEADING_NUMBER.match(stem)
    if m:
        return int(m.group(1))
    tail = stem.split("_")[-1]
    return int(tail) if tail.isdigit() else 0


def find_cover(series_dir: Path) -> Path | None:
    # A series may have no folder of its own (the Granthas live in one folder per
    # book), so a missing directory is "no art", not a crash.
    if not series_dir.is_dir():
        return None
    files = {f.name.lower(): f for f in series_dir.iterdir() if f.is_file()}
    for stem in COVER_NAMES:
        for ext in COVER_EXTS:
            if stem + ext in files:
                return files[stem + ext]
    return None


def _ensure_speaker(db, name: str) -> models.Speaker:
    sp = db.query(models.Speaker).filter(models.Speaker.name == name).first()
    if sp is None:
        sp = models.Speaker(name=name)
        db.add(sp)
        db.flush()
    return sp


def _collections(root: Path):
    """Yield (collection_dir, book_dir_or_None, mp3s) — the tree as it really is.

    Two shapes exist on disk:

        Sampoorna_Ramayanam/Bala_Kanda/Bala_1.mp3   collection → book
        Bhagavad_Gita/Gita_1.mp3                    flat: the collection IS one work

    A flat collection is a single grantha, and granthas are books of one series
    (see `docs/BOOKS.md`) — so the middle level is never dropped again. Dropping it
    is what made a kanda look like a whole series.
    """
    for top in sorted(d for d in root.iterdir() if d.is_dir()):
        if top.name in SKIP_DIRS:
            continue
        flat = sorted(top.glob("*.mp3"))
        if flat:
            yield top, None, flat
        for book_dir in sorted(d for d in top.iterdir() if d.is_dir()):
            if book_dir.name in SKIP_DIRS:
                continue
            mp3s = sorted(book_dir.glob("*.mp3"))
            if mp3s:
                yield top, book_dir, mp3s


def ingest(dry_run: bool) -> dict:
    root = Path(settings.media_root)
    if not root.is_dir():
        raise IngestError(f"media_root {root} not found")

    stats = {"created": 0, "updated": 0, "watched": 0, "series_created": 0,
             "books_created": 0, "covers_changed": 0, "missing": 0, "dry_run": dry_run}
    seen: set[str] = set()
    db = SessionLocal()
    try:
        speaker = _ensure_speaker(db, SPEAKER)

        for collection, book_dir, mp3s in _collections(root):
            if book_dir is None:
                # A flat collection is one work: a book of the Granthas series.
                series_title, category = GRANTHA_SERIES, GRANTHA_SERIES
                series_sort = GRANTHA_ORDER
                book_title, book_sort = _human(collection.name), 0
                cover_dir = collection
            else:
                series_title, category = _human(collection.name), collection.name
                series_sort = EPIC_ORDER.get(collection.name, 800)
                book_title = _human(book_dir.name)
                book_sort = ORDER_MAP.get(book_title.split()[0], 999)
                cover_dir = book_dir

            series = (
                db.query(models.Series)
                .filter(models.Series.title == series_title,
                        models.Series.category == category)
                .first()
            )
            if series is None:
                series = models.Series(title=series_title, category=category,
                                       speaker_id=speaker.id, sort_order=series_sort)
                db.add(series)
                db.flush()
                stats["series_created"] += 1
            else:
                series.speaker_id = speaker.id
                series.sort_order = series_sort

            # The series' own cover is deliberate, not borrowed during a scan: only an
            # artwork placed at the collection root counts. Falling back to "whichever
            # book we happen to be iterating" would rewrite the epic's cover on every
            # pass (24 changes per scan) and make it depend on folder order. The API
            # falls back to the FIRST book for display; that is deterministic.
            # A flat collection IS a book of the Granthas series, so its folder holds
            # that book's art — the series needs its own home: media_root/Granthas/.
            series_cover = (
                find_cover(collection)
                if book_dir is not None
                else find_cover(root / GRANTHA_SERIES)
            )
            new_series_cover = (
                str(series_cover.relative_to(root)) if series_cover else None
            )
            if new_series_cover != series.cover_path:
                series.cover_path = new_series_cover
                stats["covers_changed"] += 1

            book = (
                db.query(models.Book)
                .filter(models.Book.series_id == series.id,
                        models.Book.title == book_title)
                .first()
            )
            if book is None:
                book = models.Book(series_id=series.id, title=book_title,
                                   sort_order=book_sort)
                db.add(book)
                db.flush()
                stats["books_created"] += 1
            else:
                book.sort_order = book_sort

            cover = find_cover(cover_dir)
            new_cover = str(cover.relative_to(root)) if cover else None
            if new_cover != book.cover_path:
                book.cover_path = new_cover

            for f in mp3s:
                idx = _item_index(f.stem)
                rel = str(f.relative_to(root))
                seen.add(rel)
                try:
                    duration = MP3(str(f)).info.length
                except Exception:
                    duration = 0.0
                size = f.stat().st_size
                ep_title = f"{book_title} — {idx}" if idx else _human(f.stem)

                existing = db.query(models.Item).filter(models.Item.file_path == rel).first()
                if existing:
                    existing.series_id = series.id
                    existing.book_id = book.id
                    existing.title = ep_title
                    existing.index_no = idx
                    existing.duration_s = duration
                    existing.size_bytes = size
                    stats["updated"] += 1
                else:
                    db.add(models.Item(series_id=series.id, book_id=book.id,
                                       title=ep_title, index_no=idx,
                                       duration_s=duration, size_bytes=size, file_path=rel))
                    stats["created"] += 1
                stats["watched"] += 1

        # index_no is the chapter's position in the WHOLE series, not in its book:
        # the clients both sort by it, and per-book numbering (1–7 inside every
        # kanda) would interleave Bala/Ayodhya/Aranya on any client that sorts.
        for (series_id,) in db.query(models.Series.id).all():
            ordered = (
                db.query(models.Item)
                .outerjoin(models.Book, models.Book.id == models.Item.book_id)
                .filter(models.Item.series_id == series_id)
                .order_by(models.Book.sort_order, models.Item.index_no, models.Item.id)
                .all()
            )
            for position, chapter in enumerate(ordered, start=1):
                chapter.index_no = position

        stats["missing"] = sum(
            1 for (fp,) in db.query(models.Item.file_path) if fp not in seen
        )

        if dry_run:
            db.rollback()
        else:
            db.commit()
    except Exception:
        db.rollback()
        raise
    finally:
        db.close()
    return stats


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()
    try:
        s = ingest(args.dry_run)
    except IngestError as e:
        print(f"ERROR: {e}", file=sys.stderr)
        sys.exit(1)
    print(f"ingest: {s['created']} created, {s['updated']} updated, "
          f"{s['watched']} files watched, {s['series_created']} new series, "
          f"{s['covers_changed']} covers changed, "
          f"{s['missing']} catalogue items missing on disk")
    if args.dry_run:
        print("(--dry-run: rolled back, nothing was persisted)")
