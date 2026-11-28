from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from app import models, schemas
from app.db import get_db
from app.deps import get_current_user

router = APIRouter(prefix="/progress", tags=["progress"])

# A chapter within this many seconds of its end counts as finished. Two hours of
# pravachanam rarely ends exactly on the last frame, and the last seconds are
# usually silence.
END_TOLERANCE_S = 20.0
MIN_FINISHABLE_S = 60.0
# A write this far behind the stored position is treated as a stale writer unless
# the client says it is a deliberate rewind.
REWIND_GUARD_S = 60.0


def _reached_end(duration_s: float, position_s: float) -> bool:
    return duration_s >= MIN_FINISHABLE_S and position_s >= duration_s - END_TOLERANCE_S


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
            finished=p.finished,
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
    item = db.get(models.Item, item_id)
    if item is None:
        raise HTTPException(404, "Item not found")
    finished = body.finished or _reached_end(item.duration_s, body.position_s)
    row = db.get(models.Progress, (user.id, item_id))
    if (
        row is not None
        and not body.rewind
        and not finished
        and row.position_s - body.position_s > REWIND_GUARD_S
    ):
        # Someone with an older playhead tried to write over newer listening.
        # Keep the further position and say so, so a buggy writer is visible
        # instead of silently eating an evening's listening.
        return {
            "ok": True,
            "finished": row.finished,
            "kept": round(row.position_s, 1),
            "ignored": round(body.position_s, 1),
        }
    if row:
        row.position_s = body.position_s
        row.finished = finished
        row.updated_at = models.utcnow()  # bump even if the position is unchanged
    else:
        db.add(
            models.Progress(
                user_id=user.id,
                item_id=item_id,
                position_s=body.position_s,
                finished=finished,
            )
        )
    db.commit()
    return {"ok": True, "finished": finished}


@router.delete("/{item_id}")
def clear_progress(
    item_id: int,
    user: models.User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Forget a position entirely. Finishing no longer deletes — it sets the flag —
    so this is only for "start this chapter over"."""
    row = db.get(models.Progress, (user.id, item_id))
    if row:
        db.delete(row)
        db.commit()
    return {"ok": True}
