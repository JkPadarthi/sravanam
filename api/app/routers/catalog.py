import hashlib
import os
import tempfile
from pathlib import Path

from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import FileResponse
from sqlalchemy import func
from sqlalchemy.orm import Session, joinedload

from app import models, schemas
from app.config import settings
from app.db import get_db

router = APIRouter(prefix="/catalog", tags=["catalog"])


def _path_file(rel: str | None) -> Path | None:
    """Resolve a cover path, refusing anything outside MEDIA_ROOT."""
    if not rel:
        return None
    root = Path(settings.media_root).resolve()
    full = (root / rel).resolve()
    if not full.is_relative_to(root) or not full.is_file():
        return None
    return full


def _cover_file(s: models.Series) -> Path | None:
    """The series' own art, else the first book's.

    After the books migration the art lives on the books (each kanda folder has its
    own cover.png) and the epic itself has no file of its own — without this fallback
    every epic in the library list renders a blank tile.
    """
    own = _path_file(s.cover_path)
    if own is not None:
        return own
    for b in sorted(s.books, key=lambda b: b.sort_order):
        art = _path_file(b.cover_path)
        if art is not None:
            return art
    return None


def _cover_url(s: models.Series) -> str | None:
    f = _cover_file(s)
    # mtime in the URL: replacing cover.jpg busts browser caches automatically
    return f"/catalog/series/{s.id}/cover?v={int(f.stat().st_mtime)}" if f else None


def _book_cover_url(b: models.Book) -> str | None:
    f = _path_file(b.cover_path)
    return f"/catalog/books/{b.id}/cover?v={int(f.stat().st_mtime)}" if f else None


def _series_out(
    s: models.Series, item_count: int, duration_s: float, book_count: int = 0
) -> schemas.SeriesOut:
    return schemas.SeriesOut(
        id=s.id,
        title=s.title,
        speaker=(s.speaker.name if s.speaker else ""),
        category=s.category,
        description=s.description,
        sort_order=s.sort_order,
        item_count=item_count,
        duration_s=duration_s or 0.0,
        cover_url=_cover_url(s),
        book_count=book_count,
    )


@router.get("/series", response_model=list[schemas.SeriesOut])
def list_series(db: Session = Depends(get_db)):
    rows = (
        db.query(models.Series)
        .options(joinedload(models.Series.speaker))
        .order_by(models.Series.sort_order, models.Series.id)
        .all()
    )
    stats = {
        sid: (n, d)
        for sid, n, d in db.query(
            models.Item.series_id, func.count(), func.sum(models.Item.duration_s)
        ).group_by(models.Item.series_id)
    }
    books = {
        sid: n
        for sid, n in db.query(models.Book.series_id, func.count()).group_by(
            models.Book.series_id
        )
    }
    return [
        _series_out(s, *stats.get(s.id, (0, 0.0)), book_count=books.get(s.id, 0))
        for s in rows
    ]


@router.get("/series/{series_id}", response_model=schemas.SeriesDetail)
def series_detail(series_id: int, db: Session = Depends(get_db)):
    s = db.get(models.Series, series_id, options=[joinedload(models.Series.speaker)])
    if s is None:
        raise HTTPException(404, "Series not found")
    # Flat list, but ordered by book first: a client that knows nothing about books
    # still plays Bala 1..7 before Ayodhya 1, not the six kandas interleaved by index.
    items = (
        db.query(models.Item)
        .outerjoin(models.Book, models.Book.id == models.Item.book_id)
        .filter(models.Item.series_id == series_id)
        .order_by(models.Book.sort_order, models.Item.index_no, models.Item.id)
        .all()
    )
    books = (
        db.query(models.Book)
        .filter(models.Book.series_id == series_id)
        .order_by(models.Book.sort_order, models.Book.title)
        .all()
    )
    per_book: dict[int, tuple[int, float]] = {}
    for i in items:
        if i.book_id is None:
            continue
        n, d = per_book.get(i.book_id, (0, 0.0))
        per_book[i.book_id] = (n + 1, d + i.duration_s)

    return schemas.SeriesDetail(
        series=_series_out(s, len(items), sum(i.duration_s for i in items), len(books)),
        books=[
            schemas.BookOut(
                id=b.id,
                series_id=b.series_id,
                title=b.title,
                sort_order=b.sort_order,
                item_count=per_book.get(b.id, (0, 0.0))[0],
                duration_s=per_book.get(b.id, (0, 0.0))[1],
                cover_url=_book_cover_url(b),
            )
            for b in books
        ],
        items=[schemas.ItemOut.model_validate(i) for i in items],
    )


@router.get("/books", response_model=list[schemas.BookOut])
def list_books(db: Session = Depends(get_db)):
    """Every book, in series order — one request for a home page that shows
    "each series, its books" instead of one carousel per category."""
    rows = (
        db.query(models.Book)
        .join(models.Series, models.Series.id == models.Book.series_id)
        .order_by(models.Series.sort_order, models.Book.sort_order, models.Book.title)
        .all()
    )
    stats = {
        bid: (n, d)
        for bid, n, d in db.query(
            models.Item.book_id, func.count(), func.sum(models.Item.duration_s)
        ).group_by(models.Item.book_id)
    }
    return [
        schemas.BookOut(
            id=b.id,
            series_id=b.series_id,
            title=b.title,
            sort_order=b.sort_order,
            item_count=stats.get(b.id, (0, 0.0))[0],
            duration_s=stats.get(b.id, (0, 0.0))[1],
            cover_url=_book_cover_url(b),
        )
        for b in rows
    ]


@router.get("/books/{book_id}", response_model=schemas.BookDetail)
def book_detail(book_id: int, db: Session = Depends(get_db)):
    """One kanda/parva and its chapters — for clients that show books directly."""
    b = db.get(models.Book, book_id)
    if b is None:
        raise HTTPException(404, "Book not found")
    items = (
        db.query(models.Item)
        .filter(models.Item.book_id == book_id)
        .order_by(models.Item.index_no, models.Item.id)
        .all()
    )
    return schemas.BookDetail(
        book=schemas.BookOut(
            id=b.id,
            series_id=b.series_id,
            title=b.title,
            sort_order=b.sort_order,
            item_count=len(items),
            duration_s=sum(i.duration_s for i in items),
            cover_url=_book_cover_url(b),
        ),
        items=[schemas.ItemOut.model_validate(i) for i in items],
    )


@router.get("/items/{item_id}", response_model=schemas.ItemOut)
def item_detail(item_id: int, db: Session = Depends(get_db)):
    item = db.get(models.Item, item_id)
    if item is None:
        raise HTTPException(404, "Item not found")
    return item


def _sniff(path: Path) -> str:
    """Media type from the file's bytes — covers are often JPEGs named .png."""
    with path.open("rb") as fh:
        head = fh.read(12)
    if head.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if head.startswith(b"\x89PNG"):
        return "image/png"
    if head[:4] == b"RIFF" and head[8:12] == b"WEBP":
        return "image/webp"
    return "application/octet-stream"


def _resized(src: Path) -> Path | None:
    """A cover_px-wide JPEG copy of the cover, cached by source path + mtime.
    Originals are often 1–3 MB; the copy is ~100 KB. None if Pillow can't read it."""
    st = src.stat()
    key = f"{hashlib.sha1(str(src).encode()).hexdigest()[:16]}-{int(st.st_mtime)}-{st.st_size}-{settings.cover_px}.jpg"
    out = Path(settings.cache_dir) / "covers" / key
    if out.is_file():
        return out
    try:
        from PIL import Image, ImageOps

        out.parent.mkdir(parents=True, exist_ok=True)
        with Image.open(src) as im:
            im = ImageOps.exif_transpose(im).convert("RGB")
            im.thumbnail((settings.cover_px, settings.cover_px), Image.LANCZOS)
            fd, tmp = tempfile.mkstemp(dir=out.parent, suffix=".tmp")
            with os.fdopen(fd, "wb") as fh:
                im.save(fh, "JPEG", quality=84, optimize=True, progressive=True)
        os.replace(tmp, out)  # atomic: safe with several workers
        return out
    except Exception:
        return None


@router.get("/series/{series_id}/cover")
def series_cover(series_id: int, db: Session = Depends(get_db)):
    """Cover art for a series (public, like the rest of the catalogue).
    The URL carries the file's mtime, so it can be cached for a long time."""
    s = db.get(models.Series, series_id)
    f = _cover_file(s) if s else None
    if f is None:
        raise HTTPException(404, "No cover for this series")
    small = _resized(f)
    path, media_type = (small, "image/jpeg") if small else (f, _sniff(f))
    return FileResponse(path, media_type=media_type,
                        headers={"Cache-Control": "public, max-age=2592000, immutable"})


@router.get("/books/{book_id}/cover")
def book_cover(book_id: int, db: Session = Depends(get_db)):
    """A kanda's own art (each book folder carries its own cover)."""
    b = db.get(models.Book, book_id)
    f = _path_file(b.cover_path) if b else None
    if f is None:
        raise HTTPException(404, "No cover for this book")
    small = _resized(f)
    path, media_type = (small, "image/jpeg") if small else (f, _sniff(f))
    return FileResponse(path, media_type=media_type,
                        headers={"Cache-Control": "public, max-age=2592000, immutable"})
