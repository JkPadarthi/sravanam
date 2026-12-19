"""Identity building blocks shared by the auth and admin routers: refresh-token
sessions, email codes, the sign-up setting and the audit log."""

import secrets
from datetime import datetime, timedelta, timezone

from fastapi import Request
from sqlalchemy import update
from sqlalchemy.orm import Session

from app import models
from app.config import settings
from app.db import SessionLocal
from app.security import create_access_token, ip_hash, new_code, new_token, token_hash

APP2 = "app2"


def now() -> datetime:
    return datetime.now(timezone.utc)


def client_ip(request: Request) -> str:
    # Already the real client: TrustedProxyMiddleware only rewrites it for a trusted peer.
    return request.client.host if request.client else "unknown"


def is_app2(request: Request, body_client: str | None) -> bool:
    return body_client == APP2 or request.headers.get("x-client", "").strip().lower() == APP2


# ---- refresh sessions -----------------------------------------------------------

def _new_session(db: Session, user_id: int, device: str, family_id: str) -> tuple[models.AuthSession, str]:
    tok = new_token()
    row = models.AuthSession(
        user_id=user_id, family_id=family_id, token_hash=token_hash("refresh", tok),
        device_name=device, created_at=now(), last_used_at=now(),
        expires_at=now() + timedelta(days=settings.refresh_token_days),
    )
    db.add(row)
    db.flush()
    return row, tok


def _pair(user_id: int, row: models.AuthSession, refresh: str) -> dict:
    return {
        "access_token": create_access_token(user_id, sid=row.id),
        "refresh_token": refresh,
        "expires_in": settings.access_token_minutes * 60,
        "token_type": "bearer",
    }


def start_session(db: Session, user: models.User, device: str | None) -> tuple[dict, bool]:
    """A new family for a fresh sign-in. Returns (token pair, device_is_new)."""
    device = (device or "").strip()[:100] or "Unknown device"
    seen = db.query(models.AuthSession.id).filter(
        models.AuthSession.user_id == user.id, models.AuthSession.device_name == device
    ).first() is not None
    row, tok = _new_session(db, user.id, device, secrets.token_hex(16))
    return _pair(user.id, row, tok), not seen


def rotate(db: Session, old: models.AuthSession) -> dict:
    row, tok = _new_session(db, old.user_id, old.device_name, old.family_id)
    old.revoked_at, old.revoke_reason, old.replaced_by = now(), "rotated", row.id
    return _pair(old.user_id, row, tok)


def kill_family(db: Session, family_id: str, reason: str) -> None:
    """Every row of the family, including already-rotated ones: their reason
    changes from "rotated" to the kill, so their access tokens stop at once."""
    t = models.AuthSession
    db.execute(
        update(t).where(t.family_id == family_id)
        .values(revoked_at=now(), revoke_reason=reason)
        .execution_options(synchronize_session=False)
    )


def kill_user_sessions(db: Session, user: models.User, reason: str, keep_family: str | None = None) -> None:
    t = models.AuthSession
    q = update(t).where(t.user_id == user.id)
    if keep_family:
        q = q.where(t.family_id != keep_family)
    db.execute(q.values(revoked_at=now(), revoke_reason=reason).execution_options(synchronize_session=False))
    # Legacy 7-day tokens carry no session; they die with the version they carry.
    user.token_version = (user.token_version or 0) + 1


# ---- email codes ----------------------------------------------------------------

def code_purpose(user_id: int, email: str) -> str:
    return f"verify:{user_id}:{email}"


def issue_email_code(db: Session, user: models.User, email: str) -> str:
    """A fresh code for `email`; any earlier unused code for this user dies."""
    t = models.EmailCode
    db.execute(update(t).where(t.user_id == user.id, t.used_at.is_(None)).values(used_at=now()))
    code = new_code()
    db.add(models.EmailCode(
        user_id=user.id, email=email, code_hash=token_hash(code_purpose(user.id, email), code),
        created_at=now(), expires_at=now() + timedelta(minutes=settings.verify_code_ttl_minutes),
    ))
    return code


# ---- sign-up mode ---------------------------------------------------------------

SIGNUP_KEY = "signup_mode"


def signup_mode(db: Session) -> str:
    row = db.get(models.AppSetting, SIGNUP_KEY)
    return row.value if row and row.value in ("open", "approval", "closed") else "open"


def set_signup_mode(db: Session, mode: str) -> None:
    row = db.get(models.AppSetting, SIGNUP_KEY)
    if row is None:
        db.add(models.AppSetting(key=SIGNUP_KEY, value=mode, updated_at=now()))
    else:
        row.value, row.updated_at = mode, now()


# ---- audit ------------------------------------------------------------------------

def audit(db: Session, request: Request, actor: models.User | None, action: str, target: str = "") -> None:
    """Add an audit row to the caller's transaction (it commits with the change)."""
    db.add(models.AuditLog(actor_id=actor.id if actor else None, action=action, target=target[:200],
                           ip_hash=ip_hash(client_ip(request)), at=now()))


def audit_now(request: Request, actor: models.User | None, action: str, target: str = "") -> None:
    """Its own transaction: for events on a path that is about to raise."""
    with SessionLocal() as s:
        audit(s, request, actor, action, target)
        s.commit()
