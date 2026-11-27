from fastapi import Depends, HTTPException, Path, Query, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from app import models
from app.db import get_db
from app.security import decode_token, verify_media

_bearer = HTTPBearer(auto_error=False)


def _user_from_token(token, db: Session) -> models.User:
    if not token:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Missing token")
    try:
        payload = decode_token(token)
        user_id = int(payload["sub"])
    except Exception:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Invalid token")
    user = db.get(models.User, user_id)
    if user is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "User not found")
    return user


def get_current_user(
    cred: HTTPAuthorizationCredentials | None = Depends(_bearer),
    db: Session = Depends(get_db),
) -> models.User:
    token = cred.credentials if cred and cred.scheme.lower() == "bearer" else None
    return _user_from_token(token, db)


def get_user_media(
    item_id: int = Path(),
    cred: HTTPAuthorizationCredentials | None = Depends(_bearer),
    uid: int | None = Query(default=None),
    exp: int | None = Query(default=None),
    sig: str | None = Query(default=None),
    db: Session = Depends(get_db),
) -> models.User:
    """Native clients send `Authorization: Bearer <jwt>`. Browsers' <audio> cannot,
    so they use a short-lived per-item signature from GET /media/{id}/url instead."""
    if cred and cred.scheme.lower() == "bearer":
        return _user_from_token(cred.credentials, db)
    if uid is None or exp is None or not sig:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Missing token")
    if not verify_media(item_id, uid, exp, sig):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Media link expired")
    user = db.get(models.User, uid)
    if user is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "User not found")
    return user


def get_current_admin(
    user: models.User = Depends(get_current_user),
) -> models.User:
    if not user.is_admin:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Forbidden")
    return user
