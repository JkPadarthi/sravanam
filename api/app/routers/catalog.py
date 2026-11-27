from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import func
from sqlalchemy.orm import Session, joinedload

from app import models, schemas
from app.db import get_db

router = APIRouter(prefix="/catalog", tags=["catalog"])


def _series_out(s: models.Series, item_count: int, duration_s: float) -> schemas.SeriesOut:
    return schemas.SeriesOut(
        id=s.id,
        title=s.title,
        speaker=(s.speaker.name if s.speaker else ""),
        category=s.category,
        description=s.description,
        sort_order=s.sort_order,
        item_count=item_count,
        duration_s=duration_s or 0.0,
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
    return [_series_out(s, *stats.get(s.id, (0, 0.0))) for s in rows]


@router.get("/series/{series_id}", response_model=schemas.SeriesDetail)
def series_detail(series_id: int, db: Session = Depends(get_db)):
    s = db.get(models.Series, series_id, options=[joinedload(models.Series.speaker)])
    if s is None:
        raise HTTPException(404, "Series not found")
    items = (
        db.query(models.Item)
        .filter(models.Item.series_id == series_id)
        .order_by(models.Item.index_no, models.Item.id)
        .all()
    )
    return schemas.SeriesDetail(
        series=_series_out(s, len(items), sum(i.duration_s for i in items)),
        items=[schemas.ItemOut.model_validate(i) for i in items],
    )


@router.get("/items/{item_id}", response_model=schemas.ItemOut)
def item_detail(item_id: int, db: Session = Depends(get_db)):
    item = db.get(models.Item, item_id)
    if item is None:
        raise HTTPException(404, "Item not found")
    return item
