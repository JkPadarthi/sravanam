from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from app import models, schemas
from app.db import get_db
from app.deps import get_current_admin
from app.ingest import IngestError, ingest as run_ingest

router = APIRouter(prefix="/admin", tags=["admin"])


@router.get("/summary")
def summary(user: models.User = Depends(get_current_admin), db: Session = Depends(get_db)):
    return {
        "users": db.query(models.User).count(),
        "speakers": db.query(models.Speaker).count(),
        "series": db.query(models.Series).count(),
        "items": db.query(models.Item).count(),
        "downloads": db.query(models.Download).count(),
        "open_requests": db.query(models.Request).filter(models.Request.status == "open").count(),
    }


@router.get("/requests")
def all_requests(user: models.User = Depends(get_current_admin), db: Session = Depends(get_db)):
    rows = (
        db.query(models.Request, models.User.email)
        .join(models.User, models.User.id == models.Request.user_id)
        .order_by(models.Request.created_at.desc())
        .all()
    )
    return [
        {
            "id": r.id,
            "title": r.title,
            "notes": r.notes,
            "status": r.status,
            "resolved_item_id": r.resolved_item_id,
            "requester": email,
            "created_at": r.created_at,
        }
        for r, email in rows
    ]


@router.patch("/requests/{rid}")
def patch_request(
    rid: int,
    body: schemas.RequestStatusIn,
    user: models.User = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    r = db.get(models.Request, rid)
    if r is None:
        raise HTTPException(404, "Request not found")
    if body.resolved_item_id is not None and db.get(models.Item, body.resolved_item_id) is None:
        raise HTTPException(400, "resolved_item_id does not exist")
    r.status = body.status
    if body.resolved_item_id is not None:
        r.resolved_item_id = body.resolved_item_id
    db.commit()
    return {"ok": True, "id": rid, "status": r.status, "resolved_item_id": r.resolved_item_id}


@router.post("/ingest")
def ingest_now(user: models.User = Depends(get_current_admin)):
    """Re-scan the /media tree into the catalogue (idempotent)."""
    try:
        stats = run_ingest(dry_run=False)
    except IngestError as e:
        raise HTTPException(500, str(e))
    return {"ok": True, **stats}
