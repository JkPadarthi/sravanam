import logging
from datetime import timedelta

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Request, status
from fastapi.responses import JSONResponse
from fastapi.security import HTTPAuthorizationCredentials
from sqlalchemy import func, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app import mail_templates as mt
from app import mailer, models, schemas, turnstile
from app.config import settings
from app.db import get_db
from app.deps import _bearer, _user_from_token, get_current_user
from app.errors import ApiError
from app.identity import (
    audit,
    client_ip,
    code_purpose,
    is_app2,
    issue_email_code,
    kill_family,
    kill_user_sessions,
    now,
    rotate,
    signup_mode,
    start_session,
)
from app.passwords import PasswordRejected, check_new_password
from app.ratelimit import hit
from app.security import (
    burn_password_check,
    create_access_token,
    decode_token,
    hash_matches,
    hash_password,
    new_token,
    token_hash,
    verify_password,
)

log = logging.getLogger("sravanam.auth")
router = APIRouter(prefix="/auth", tags=["auth"])

# One message for "no such email" and "wrong password", so a login attempt never
# tells anyone whether an address has an account.
_BAD_LOGIN = "Invalid email or password"


# Fresh exceptions per raise (a shared instance would pin each request's frames).
def _BAD_CODE():
    return ApiError(400, "invalid_code", "That code is wrong or has expired. Ask for a new one.")


def _BAD_RESET():
    return ApiError(400, "invalid_token", "This link has expired or was already used. Ask for a new one.")


def _BAD_REFRESH():
    return HTTPException(status.HTTP_401_UNAUTHORIZED, "Session ended")


def _WRONG_PASSWORD():
    return ApiError(400, "wrong_password", "Your current password is not right.")


_VERIFY_SENT = {"detail": "If that address needs verifying, a code is on its way."}
_RESET_SENT = {"detail": "If that address has an account, a link to reset the password is on its way."}


def _ip(request: Request) -> str:
    return client_ip(request)


def _accept_password(pw: str) -> None:
    try:
        check_new_password(pw)
    except PasswordRejected as e:
        raise ApiError(400, e.code, e.message)


def _turnstile(request: Request, body_token: str | None) -> None:
    token = body_token or request.headers.get("cf-turnstile-response")
    if not turnstile.passes(token, _ip(request)):
        raise ApiError(400, "turnstile_failed", "Please try again in a moment.")


def _send_code(bg: BackgroundTasks, user: models.User, email: str, code: str) -> None:
    bg.add_task(mailer.send_safe, email,
                mt.verify_code(user.name, code, settings.verify_code_ttl_minutes, user.lang))


def _user_by_email(db: Session, email: str) -> models.User | None:
    return db.query(models.User).filter(models.User.email == email.lower()).first()


# ---- sign-up / sign-in ----------------------------------------------------------

@router.post("/register", response_model=schemas.AuthResponse, response_model_exclude_none=True)
def register(body: schemas.RegisterIn, request: Request, bg: BackgroundTasks,
             db: Session = Depends(get_db)):
    hit("register:ip", _ip(request), settings.rl_register_ip, settings.rl_register_ip_window_s)
    _turnstile(request, body.turnstile)
    mode = signup_mode(db)
    if mode == "closed":
        raise ApiError(403, "signup_closed", "New accounts are not being accepted right now. Please ask Bunny.")
    existing = _user_by_email(db, body.email)
    if existing:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Email already registered")
    name = body.name.strip()
    if not name:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Name is required")
    _accept_password(body.password)
    user = models.User(
        name=name,
        email=body.email.lower(),
        password_hash=hash_password(body.password),
        approved_at=now(),
        lang=body.lang,
    )
    db.add(user)
    try:
        db.flush()
    except IntegrityError:  # two sign-ups for one address raced past the check
        db.rollback()
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Email already registered")
    if mode == "approval":
        # After the INSERT on purpose: the column's Python default would turn an
        # explicit None at construction back into "approved".
        user.approved_at = None
        db.flush()
    code = issue_email_code(db, user, user.email)
    app2 = is_app2(request, body.client)
    pair = None
    if app2 and mode != "approval":
        pair, _ = start_session(db, user, body.device_name)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Email already registered")
    db.refresh(user)
    _send_code(bg, user, user.email, code)
    if mode == "approval":
        msg = {"detail": "Account created. It is waiting for approval — please ask Bunny.",
               "code": "pending_approval"}
        # The installed app treats any 2xx as a sign-in and shows `detail` of errors;
        # new clients get the honest 202.
        return JSONResponse(msg, status_code=202 if app2 else 403, background=bg)
    if pair:
        return schemas.AuthResponse(access_token=pair["access_token"], refresh_token=pair["refresh_token"],
                                    expires_in=pair["expires_in"], user=schemas.UserOut.model_validate(user))
    return schemas.AuthResponse(access_token=create_access_token(user.id, version=user.token_version),
                                user=schemas.UserOut.model_validate(user))


@router.post("/login", response_model=schemas.AuthResponse, response_model_exclude_none=True)
def login(body: schemas.LoginIn, request: Request, bg: BackgroundTasks, db: Session = Depends(get_db)):
    ip, email = _ip(request), body.email.lower()
    hit("login:ip", ip, settings.rl_login_ip, settings.rl_login_ip_window_s)
    hit("login:ip_email", f"{ip}|{email}", settings.rl_login_ip_email,
        settings.rl_login_ip_email_window_s)
    user = db.query(models.User).filter(models.User.email == email).first()
    if user is None:
        burn_password_check(body.password)  # same Argon2 cost as a wrong password
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, _BAD_LOGIN)
    if not verify_password(user.password_hash, body.password):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, _BAD_LOGIN)
    # Only after the password: telling the account holder is not enumeration.
    if user.approved_at is None:
        raise ApiError(403, "pending_approval", "Your account is waiting for approval. Please ask Bunny.")
    if body.lang and body.lang != user.lang:
        user.lang = body.lang  # every sign-in re-reports it, so a missed PATCH heals here
        db.commit()
    out = schemas.UserOut.model_validate(user)
    if not is_app2(request, body.client):
        return schemas.AuthResponse(access_token=create_access_token(user.id, version=user.token_version), user=out)
    pair, new_device = start_session(db, user, body.device_name)
    db.commit()
    if new_device:
        device = (body.device_name or "").strip() or "Unknown device"
        bg.add_task(mailer.send_safe, user.email, mt.new_device(user.name, device, user.lang))
    return schemas.AuthResponse(access_token=pair["access_token"], refresh_token=pair["refresh_token"],
                                expires_in=pair["expires_in"], user=out)


@router.post("/refresh", response_model=schemas.TokenPair)
def refresh(body: schemas.RefreshIn, request: Request, db: Session = Depends(get_db)):
    """Rotate: the presented token dies, a new one is returned. Presenting a token
    that was already rotated is reuse (it was copied): the whole family dies."""
    hit("refresh:ip", _ip(request), settings.rl_refresh_ip, settings.rl_refresh_ip_window_s)
    h = token_hash("refresh", body.refresh_token)
    row = (db.query(models.AuthSession).filter(models.AuthSession.token_hash == h)
           .with_for_update().first())
    if row is None or not hash_matches(row.token_hash, "refresh", body.refresh_token):
        raise _BAD_REFRESH()
    if row.revoked_at is not None:
        if row.revoke_reason == "rotated":
            log.warning("refresh token reuse: session family revoked (user %s)", row.user_id)
            kill_family(db, row.family_id, "reuse")
            db.commit()
        raise _BAD_REFRESH()
    if row.expires_at <= now():
        raise _BAD_REFRESH()
    user = db.get(models.User, row.user_id)
    if user is None or user.approved_at is None:
        raise _BAD_REFRESH()
    pair = rotate(db, row)
    db.commit()
    return pair


_UPGRADE = "auth.upgrade"


@router.post("/upgrade", response_model=schemas.TokenPair)
def upgrade(body: schemas.UpgradeIn, request: Request,
            cred: HTTPAuthorizationCredentials | None = Depends(_bearer),
            db: Session = Depends(get_db)):
    """Swap a legacy 7-day token (no `sid`) for an app2 session, so a phone moving
    from v1.8.9 to v1.9.0 stays signed in with zero taps.

    Each legacy token upgrades into ONE live family: asking again with the same
    token (the first answer was lost on a bad network) revokes the family it made
    last time and hands out a fresh one. A copied legacy token therefore cannot
    quietly mint a second 90-day session next to the real phone's — whichever side
    upgrades last knocks the other out. The legacy token itself is not revoked
    (that would need bumping token_version, which signs out every other phone of
    the user still on v1.8.9); it dies by its own ≤7-day expiry."""
    ip = _ip(request)
    hit("upgrade:ip", ip, settings.rl_upgrade_ip, settings.rl_upgrade_window_s)
    token = cred.credentials if cred and cred.scheme.lower() == "bearer" else None
    if not token:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Missing token")
    try:
        claims = decode_token(token)
    except Exception:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Invalid token")
    if "typ" in claims:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Invalid token")
    if claims.get("sid") is not None:
        raise ApiError(409, "already_upgraded", "This phone is already on the new sign-in.")
    # Expiry, signature, token_version (logout-all / reset / password change) and
    # approval: exactly the checks every legacy request gets.
    user = _user_from_token(token, db, request)
    hit("upgrade:user", str(user.id), settings.rl_upgrade_user, settings.rl_upgrade_window_s)

    marker = token_hash("legacy-upgrade", token)[:40]
    t, a = models.AuthSession, models.AuditLog
    for (target,) in db.query(a.target).filter(a.action == _UPGRADE, a.actor_id == user.id,
                                               a.target.like(f"{marker}:%")).all():
        kill_family(db, target.split(":", 1)[1], "upgrade_retry")
    if body.lang:
        user.lang = body.lang
    pair, _ = start_session(db, user, body.device_name)
    family = db.query(t.family_id).filter(t.token_hash == token_hash("refresh", pair["refresh_token"])).scalar()
    # The audit row doubles as the "this legacy token already upgraded" record.
    audit(db, request, user, _UPGRADE, f"{marker}:{family}")
    db.commit()
    # No new-device mail: it is the same phone the user already signed in on.
    return pair


# ---- email verification ---------------------------------------------------------

@router.post("/verify/request", status_code=202)
def verify_request(body: schemas.EmailIn, request: Request, bg: BackgroundTasks,
                   db: Session = Depends(get_db)):
    """Same answer whether or not the address exists or is already verified."""
    email = body.email.lower()
    hit("verify_req:ip", _ip(request), settings.rl_verify_request_ip, settings.rl_verify_request_window_s)
    hit("verify_req:email", email, settings.rl_verify_request_email, settings.rl_verify_request_window_s)
    user = _user_by_email(db, email)
    if user is not None and user.email_verified_at is None:
        code = issue_email_code(db, user, user.email)
        db.commit()
        _send_code(bg, user, user.email, code)
    return _VERIFY_SENT


@router.post("/verify/confirm")
def verify_confirm(body: schemas.VerifyConfirmIn, request: Request, db: Session = Depends(get_db)):
    hit("verify_conf:ip", _ip(request), settings.rl_verify_confirm_ip, settings.rl_verify_confirm_window_s)
    user = _user_by_email(db, body.email)
    if user is None:
        token_hash("verify:0:x", body.code)  # same work as a real check
        raise _BAD_CODE()
    t = models.EmailCode
    row = (db.query(t).filter(t.user_id == user.id, t.email == user.email, t.used_at.is_(None),
                              t.expires_at > now())
           .order_by(t.id.desc()).with_for_update().first())
    if row is None or row.attempts >= settings.verify_code_max_attempts:
        raise _BAD_CODE()
    if not hash_matches(row.code_hash, code_purpose(user.id, user.email), body.code.strip()):
        row.attempts += 1
        db.commit()
        raise _BAD_CODE()
    row.used_at = now()
    user.email_verified_at = now()
    db.commit()
    return {"ok": True, "email_verified": True}


# ---- password reset -------------------------------------------------------------

@router.post("/reset/request", status_code=202)
def reset_request(body: schemas.ResetRequestIn, request: Request, bg: BackgroundTasks,
                  db: Session = Depends(get_db)):
    """Always 202 with one body; the mail goes out after the response, so a known
    address is not slower than an unknown one."""
    email = body.email.lower()
    hit("reset_req:ip", _ip(request), settings.rl_reset_request_ip, settings.rl_reset_request_window_s)
    _turnstile(request, body.turnstile)
    hit("reset_req:email", email, settings.rl_reset_request_email, settings.rl_reset_request_window_s)
    user = _user_by_email(db, email)
    tok = new_token()
    h = token_hash("reset", tok)
    if user is not None:
        if not settings.public_base_url:
            log.error("PUBLIC_BASE_URL is not set: reset link not sent")
            return _RESET_SENT
        t = models.ResetToken
        db.execute(update(t).where(t.user_id == user.id, t.used_at.is_(None)).values(used_at=now()))
        db.add(t(user_id=user.id, token_hash=h, created_at=now(),
                 expires_at=now() + timedelta(minutes=settings.reset_token_minutes)))
        db.commit()
        # Fragment, not query: the token never reaches a server or proxy log.
        url = f"{settings.public_base_url.rstrip('/')}/reset#token={tok}"
        bg.add_task(mailer.send_safe, user.email, mt.reset_link(user.name, url, settings.reset_token_minutes,
                                                                user.lang))
    return _RESET_SENT


@router.post("/reset/confirm")
def reset_confirm(body: schemas.ResetConfirmIn, request: Request, db: Session = Depends(get_db)):
    hit("reset_conf:ip", _ip(request), settings.rl_reset_confirm_ip, settings.rl_reset_confirm_window_s)
    t = models.ResetToken
    row = db.query(t).filter(t.token_hash == token_hash("reset", body.token)).with_for_update().first()
    if (row is None or row.used_at is not None or row.expires_at <= now()
            or not hash_matches(row.token_hash, "reset", body.token)):
        raise _BAD_RESET()
    _accept_password(body.new_password)
    user = db.get(models.User, row.user_id)
    user.password_hash = hash_password(body.new_password)
    # The link proved control of the mailbox.
    user.email_verified_at = user.email_verified_at or now()
    db.execute(update(t).where(t.user_id == user.id, t.used_at.is_(None)).values(used_at=now()))
    kill_user_sessions(db, user, "reset")
    db.commit()
    return {"ok": True}


# ---- the account page -----------------------------------------------------------

@router.get("/me", response_model=schemas.AccountOut)
def me(user: models.User = Depends(get_current_user)):
    return schemas.AccountOut(
        **schemas.UserOut.model_validate(user).model_dump(),
        email_verified=user.email_verified_at is not None,
        approved=user.approved_at is not None,
        admin_2fa=user.totp_enabled_at is not None,
        lang=user.lang,
    )


@router.patch("/me", response_model=schemas.AccountOut)
def set_lang(body: schemas.LangIn, user: models.User = Depends(get_current_user),
             db: Session = Depends(get_db)):
    """The app reports its language when the user changes it; mails follow."""
    hit("account_lang:user", str(user.id), settings.rl_lang_user, settings.rl_account_user_window_s)
    user.lang = body.lang
    db.commit()
    return me(user)


def _current_family(request: Request, db: Session) -> str | None:
    sid = getattr(request.state, "sid", None)
    row = db.get(models.AuthSession, sid) if sid is not None else None
    return row.family_id if row else None


@router.get("/sessions", response_model=list[schemas.SessionOut])
def list_sessions(request: Request, user: models.User = Depends(get_current_user),
                  db: Session = Depends(get_db)):
    """One entry per signed-in device (session family), newest use first."""
    t = models.AuthSession
    heads = (db.query(t).filter(t.user_id == user.id, t.revoked_at.is_(None), t.expires_at > now())
             .order_by(t.last_used_at.desc()).all())
    started = dict(db.query(t.family_id, func.min(t.created_at)).filter(t.user_id == user.id)
                   .group_by(t.family_id).all())
    current = _current_family(request, db)
    return [schemas.SessionOut(id=h.family_id, device_name=h.device_name,
                               created_at=started.get(h.family_id, h.created_at),
                               last_used_at=h.last_used_at, current=h.family_id == current)
            for h in heads]


@router.delete("/sessions/{session_id}")
def delete_session(session_id: str, user: models.User = Depends(get_current_user),
                   db: Session = Depends(get_db)):
    t = models.AuthSession
    owned = db.query(t.id).filter(t.family_id == session_id, t.user_id == user.id).first()
    if owned is None:  # someone else's id looks exactly like a made-up one
        raise HTTPException(404, "Session not found")
    kill_family(db, session_id, "logout")
    db.commit()
    return {"ok": True}


@router.post("/logout-all")
def logout_all(user: models.User = Depends(get_current_user), db: Session = Depends(get_db)):
    """Every device, this one included, and every legacy 7-day token."""
    kill_user_sessions(db, user, "logout_all")
    db.commit()
    return {"ok": True}


@router.post("/password")
def change_password(body: schemas.PasswordChangeIn, request: Request,
                    user: models.User = Depends(get_current_user), db: Session = Depends(get_db)):
    hit("account:user", str(user.id), settings.rl_account_user, settings.rl_account_user_window_s)
    if not verify_password(user.password_hash, body.current):
        raise _WRONG_PASSWORD()
    _accept_password(body.new)
    user.password_hash = hash_password(body.new)
    keep = _current_family(request, db)
    kill_user_sessions(db, user, "password", keep_family=keep)
    db.commit()
    out = {"ok": True}
    if getattr(request.state, "sid", None) is None:
        # A legacy caller's own token was just cut off with the rest; hand it a new one.
        out["access_token"] = create_access_token(user.id, version=user.token_version)
    return out


@router.post("/email")
def change_email(body: schemas.EmailChangeIn, request: Request, bg: BackgroundTasks,
                 user: models.User = Depends(get_current_user), db: Session = Depends(get_db)):
    hit("account:user", str(user.id), settings.rl_account_user, settings.rl_account_user_window_s)
    if not verify_password(user.password_hash, body.password):
        raise _WRONG_PASSWORD()
    new, old = body.new_email.lower(), user.email
    if new == old:
        raise ApiError(400, "same_email", "That is already your email address.")
    if _user_by_email(db, new) is not None:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Email already registered")
    user.email, user.email_verified_at = new, None
    try:
        db.flush()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Email already registered")
    code = issue_email_code(db, user, new)
    db.commit()
    _send_code(bg, user, new, code)
    bg.add_task(mailer.send_safe, old, mt.email_changed(user.name, mailer.redact(new), user.lang))
    return {"ok": True, "email": new, "email_verified": False}


@router.delete("/me")
def delete_me(
    user: models.User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Delete the account and everything that points at it.

    Google Play requires an in-app route to account deletion, and it must really
    delete: listening positions, download grants and requests all go with the
    user, plus any billing rows that reference them. Sessions, codes and reset
    tokens go by ON DELETE CASCADE.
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
