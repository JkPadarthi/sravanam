"""Sravanam ingest — scan MEDIA_ROOT tree into speakers/series/items (idempotent).

Run inside the api container:
    docker compose exec api python -m app.ingest [--dry-run]

Layout:  /media/<Category>/<Series>/<episode>.mp3
         e.g. /media/Sampoorna_Ramayanam/Sundara_Kanda/Sundara_7.mp3

The whole scan runs in one transaction: --dry-run rolls it back, so nothing is
persisted. Items whose file has disappeared are reported as `missing` but not
deleted, because progress/download/request rows reference them.
"""
import argparse
import sys
from pathlib import Path

from mutagen.mp3 import MP3

from app import models
from app.config import settings
from app.db import SessionLocal

SPEAKER = "Chaganti Koteswara Rao"
SKIP_DIRS = {"kanda_clips", "_mono", "waste"}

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


class IngestError(RuntimeError):
    pass


def _human(name: str) -> str:
    return name.replace("_", " ").strip()


def _item_index(stem: str) -> int:
    """'Sundara_7' -> 7 ; 'Adi_12_old' -> 0 (fallback to filename order)."""
    tail = stem.split("_")[-1]
    return int(tail) if tail.isdigit() else 0


def _ensure_speaker(db, name: str) -> models.Speaker:
    sp = db.query(models.Speaker).filter(models.Speaker.name == name).first()
    if sp is None:
        sp = models.Speaker(name=name)
        db.add(sp)
        db.flush()
    return sp


def ingest(dry_run: bool) -> dict:
    root = Path(settings.media_root)
    if not root.is_dir():
        raise IngestError(f"media_root {root} not found")

    stats = {"created": 0, "updated": 0, "watched": 0, "series_created": 0,
             "missing": 0, "dry_run": dry_run}
    seen: set[str] = set()
    db = SessionLocal()
    try:
        speaker = _ensure_speaker(db, SPEAKER)

        for top in sorted(d for d in root.iterdir() if d.is_dir()):
            if top.name in SKIP_DIRS:
                continue
            category = top.name

            for series_dir in sorted(d for d in top.iterdir() if d.is_dir()):
                if series_dir.name in SKIP_DIRS:
                    continue
                mp3s = sorted(series_dir.glob("*.mp3"))
                if not mp3s:
                    continue

                title = _human(series_dir.name)
                sort_order = ORDER_MAP.get(title.split()[0], 999)

                series = (
                    db.query(models.Series)
                    .filter(models.Series.title == title, models.Series.category == category)
                    .first()
                )
                if series is None:
                    series = models.Series(title=title, category=category,
                                           speaker_id=speaker.id, sort_order=sort_order)
                    db.add(series)
                    db.flush()
                    stats["series_created"] += 1
                else:
                    series.speaker_id = speaker.id
                    series.sort_order = sort_order

                for f in mp3s:
                    idx = _item_index(f.stem)
                    rel = str(f.relative_to(root))
                    seen.add(rel)
                    try:
                        duration = MP3(str(f)).info.length
                    except Exception:
                        duration = 0.0
                    size = f.stat().st_size
                    ep_title = f"{title} — {idx}" if idx else _human(f.stem)

                    existing = db.query(models.Item).filter(models.Item.file_path == rel).first()
                    if existing:
                        existing.series_id = series.id
                        existing.title = ep_title
                        existing.index_no = idx
                        existing.duration_s = duration
                        existing.size_bytes = size
                        stats["updated"] += 1
                    else:
                        db.add(models.Item(series_id=series.id, title=ep_title, index_no=idx,
                                           duration_s=duration, size_bytes=size, file_path=rel))
                        stats["created"] += 1
                    stats["watched"] += 1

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
          f"{s['missing']} catalogue items missing on disk")
    if args.dry_run:
        print("(--dry-run: rolled back, nothing was persisted)")
