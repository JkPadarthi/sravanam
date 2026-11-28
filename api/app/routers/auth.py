from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app import models, schemas
from app.db import get_db
from app.deps import get_current_user
from app.security import create_access_token, hash_password, verify_password

router = APIRouter(prefix="/auth", tags=["auth"])


@router.post("/register", response_model=schemas.AuthResponse)
def register(body: schemas.RegisterIn, db: Session = Depends(get_db)):
    existing = db.query(models.User).filter(models.User.email == body.email.lower()).first()
    if existing:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Email already registered")
    name = body.name.strip()
    if not name:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Name is required")
    user = models.User(
        name=name,
        email=body.email.lower(),
        password_hash=hash_password(body.password),
    )
    db.add(user)
    db.commit()
    db.refresh(user)
    return schemas.AuthResponse(
        access_token=create_access_token(user.id),
        user=schemas.UserOut.model_validate(user),
    )


@router.post("/login", response_model=schemas.AuthResponse)
def login(body: schemas.LoginIn, db: Session = Depends(get_db)):
    user = db.query(models.User).filter(models.User.email == body.email.lower()).first()
    if user is None or not verify_password(user.password_hash, body.password):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Invalid email or password")
    return schemas.AuthResponse(
        access_token=create_access_token(user.id),
        user=schemas.UserOut.model_validate(user),
    )


@router.get("/me", response_model=schemas.UserOut)
def me(user: models.User = Depends(get_current_user)):
    return user


@router.delete("/me")
def delete_me(
    user: models.User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Delete the account and everything that points at it.

    Google Play requires an in-app route to account deletion, and it must really
    delete: listening positions, download grants and requests all go with the
    user, plus any billing rows that reference them.
    """
    uid = user.id
    db.query(models.Progress).filter(models.Progress.user_id == uid).delete()
    db.query(models.Download).filter(models.Download.user_id == uid).delete()
    db.query(models.Request).filter(models.Request.user_id == uid).delete()

    sub_ids = [
        row[0]
        for row in db.query(models.Subscription.id)
        .filter(models.Subscription.user_id == uid)
        .all()
    ]
    if sub_ids:
        db.query(models.Payment).filter(
            models.Payment.subscription_id.in_(sub_ids)
        ).delete(synchronize_session=False)
        db.query(models.Subscription).filter(
            models.Subscription.id.in_(sub_ids)
        ).delete(synchronize_session=False)

    db.delete(user)
    db.commit()
    return {"ok": True, "deleted_user_id": uid}