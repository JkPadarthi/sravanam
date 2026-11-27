from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from app import models, schemas
from app.db import get_db
from app.deps import get_current_user

router = APIRouter(prefix="/progress", tags=["progress"])


@router.get("", response_model=list[schemas.ProgressOut])
def get_all(
    user: models.User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Resume positions, most recently listened first, with the item embedded so a
    client can render "Continue listening" in one request."""
    rows = (
        db.query(models.Progress, models.Item, models.Series.title)
        .join(models.Item, models.Item.id == models.Progress.item_id)
        .join(models.Series, models.Series.id == models.Item.series_id)
        .filter(models.Progress.user_id == user.id)
        .order_by(models.Progress.updated_at.desc())
        .all()
    )
    return [
        schemas.ProgressOut(
            item_id=p.item_id,
            position_s=p.position_s,
            updated_at=p.updated_at,
            item=schemas.ItemOut.model_validate(item),
            series_title=series_title,
        )
        for p, item, series_title in rows
    ]


@router.put("/{item_id}")
def set_progress(
    item_id: int,
    body: schemas.ProgressIn,
    user: models.User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    if db.get(models.Item, item_id) is None:
        raise HTTPException(404, "Item not found")
    row = db.get(models.Progress, (user.id, item_id))
    if row:
        row.position_s = body.position_s
        row.updated_at = models.utcnow()  # bump even if the position is unchanged
    else:
        db.add(models.Progress(user_id=user.id, item_id=item_id, position_s=body.position_s))
    db.commit()
    return {"ok": True}


@router.delete("/{item_id}")
def clear_progress(
    item_id: int,
    user: models.User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Forget a resume position (e.g. the episode was finished)."""
    row = db.get(models.Progress, (user.id, item_id))
    if row:
        db.delete(row)
        db.commit()
    return {"ok": True}
