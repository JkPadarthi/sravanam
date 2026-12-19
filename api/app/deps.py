import jwt
from fastapi import Depends, HTTPException, Path, Query, Request, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from app import models, totp
from app.config import settings
from app.db import get_db
from app.errors import ApiError
from app.identity import audit_now
from app.ratelimit import hit
from app.security import decode_token, verify_media

_bearer = HTTPBearer(auto_error=False)
def _PENDING():
    return ApiError(status.HTTP_403_FORBIDDEN, "pending_approval",
                    "Your account is waiting for approval. Please ask Bunny.")


def _user_from_token(token, db: Session, request: Request | None = None) -> models.User:
    if not token:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Missing token")
    try:
        payload = decode_token(token)
        if "typ" in payload:  # step-up (or any future special) tokens are never access tokens
            raise ValueError("not an access token")
        user_id = int(payload["sub"])
        sid = payload.get("sid")
        sid = None if sid is None else int(sid)
    except Exception:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Invalid token")
    user = db.get(models.User, user_id)
    if user is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "User not found")
    if sid is not None:
        # One PK lookup. A rotated row still backs its (≤15 min) access tokens; a
        # killed one (logout, reuse, reset) does not.
        s = db.get(models.AuthSession, sid)
        if s is None or s.user_id != user.id or (s.revoked_at is not None and s.revoke_reason != "rotated"):
            raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Session ended")
    elif payload.get("tv", 0) != user.token_version:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Session ended")
    if user.approved_at is None:
        raise _PENDING()
    if request is not None:
        request.state.sid = sid
    return user


def get_current_user(
    request: Request,
    cred: HTTPAuthorizationCredentials | None = Depends(_bearer),
    db: Session = Depends(get_db),
) -> models.User:
    token = cred.credentials if cred and cred.scheme.lower() == "bearer" else None
    return _user_from_token(token, db, request)


def _require_verified(user: models.User) -> models.User:
    if settings.require_email_verification and user.email_verified_at is None:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "verify_email")
    return user


def get_verified_user(user: models.User = Depends(get_current_user)) -> models.User:
    """Content endpoints (progress, media). Gated only when
    REQUIRE_EMAIL_VERIFICATION is on; sign-in itself is never blocked."""
    return _require_verified(user)


def get_user_media(
    request: Request,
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
        return _require_verified(_user_from_token(cred.credentials, db, request))
    if uid is None or exp is None or not sig:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Missing token")
    if not verify_media(item_id, uid, exp, sig):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Media link expired")
    user = db.get(models.User, uid)
    if user is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "User not found")
    if user.approved_at is None:
        raise _PENDING()
    return _require_verified(user)


# ---- admin ----------------------------------------------------------------------

def block_tunnel(request: Request) -> None:
    """ADMIN_TUNNEL_BLOCK: /admin/* does not exist for anyone who came in through
    Cloudflare. Router-level, so it answers before any auth runs."""
    if settings.admin_tunnel_block and request.scope.get("sravanam.via_tunnel"):
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Not Found")


def get_admin_password_only(user: models.User = Depends(get_current_user)) -> models.User:
    """An admin by role, before any second factor: only the 2FA endpoints use this."""
    if not user.is_admin:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Forbidden")
    return user


def _stepup_ok(token: str | None, user: models.User) -> bool:
    if not token:
        return False
    try:
        p = jwt.decode(token, settings.jwt_secret, algorithms=[settings.jwt_algorithm],
                       options={"require": ["exp", "sub", "typ"]})
    except Exception:
        return False
    return p.get("typ") == "admin_stepup" and p.get("sub") == str(user.id)


def get_current_admin(
    request: Request,
    user: models.User = Depends(get_admin_password_only),
) -> models.User:
    if user.totp_enabled_at is not None:
        if _stepup_ok(request.headers.get("x-admin-step-up"), user):
            return user
        if totp.verify(user.totp_secret, request.headers.get("x-admin-otp")):
            return user
        audit_now(request, user, "admin.2fa.fail", request.url.path)
        hit("admin_otp_fail", str(user.id), settings.rl_admin_otp_fail, settings.rl_admin_otp_fail_window_s)
        raise ApiError(status.HTTP_403_FORBIDDEN, "admin_otp_required",
                       "Admin actions need a current code from your authenticator (X-Admin-OTP).")
    if settings.admin_require_2fa:
        raise ApiError(status.HTTP_403_FORBIDDEN, "admin_2fa_required",
                       "Set up two-factor authentication first (POST /admin/2fa/setup).")
    return user
