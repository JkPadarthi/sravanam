from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import urlencode

from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import FileResponse
from sqlalchemy.orm import Session

from app import models
from app.config import settings
from app.db import get_db
from app.deps import get_user_media, get_verified_user
from app.security import sign_media

router = APIRouter(prefix="/media", tags=["media"])

_CACHE = {"Cache-Control": "private, max-age=86400"}


def _item(db: Session, item_id: int) -> models.Item:
    item = db.get(models.Item, item_id)
    if item is None:
        raise HTTPException(404, "Item not found")
    return item


def _resolve(item: models.Item) -> Path:
    root = Path(settings.media_root).resolve()
    full = (root / item.file_path).resolve()
    if not full.is_relative_to(root):
        raise HTTPException(400, "Bad media path")
    if not full.is_file():
        raise HTTPException(404, "Media file missing on disk")
    return full


@router.get("/{item_id}/url")
def signed_urls(
    item_id: int,
    user: models.User = Depends(get_verified_user),
    db: Session = Depends(get_db),
):
    """Short-lived, per-item links for clients that cannot send headers (<audio>)."""
    _item(db, item_id)
    qs = urlencode(sign_media(item_id, user.id))
    return {
        "stream": f"/media/{item_id}/stream?{qs}",
        "download": f"/media/{item_id}/download?{qs}",
        "expires_in": settings.media_url_ttl_minutes * 60,
    }


@router.get("/{item_id}/stream")
def stream(
    item_id: int,
    user: models.User = Depends(get_user_media),
    db: Session = Depends(get_db),
):
    path = _resolve(_item(db, item_id))
    return FileResponse(
        path, media_type="audio/mpeg", filename=path.name,
        content_disposition_type="inline", headers=_CACHE,
    )


@router.get("/{item_id}/download")
def download(
    item_id: int,
    user: models.User = Depends(get_user_media),
    db: Session = Depends(get_db),
):
    item = _item(db, item_id)
    path = _resolve(item)
    db.add(models.Download(user_id=user.id, item_id=item.id, granted_at=datetime.now(timezone.utc)))
    db.commit()
    return FileResponse(path, media_type="audio/mpeg", filename=path.name, headers=_CACHE)
