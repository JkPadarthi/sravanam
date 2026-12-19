from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy.orm import Session

from app import models, schemas, totp
from app.db import get_db
from app.deps import block_tunnel, get_admin_password_only, get_current_admin
from app.errors import ApiError
from app.identity import audit, audit_now, now, set_signup_mode, signup_mode
from app.config import settings
from app.ingest import IngestError, ingest as run_ingest
from app.ratelimit import hit
from app.security import create_stepup_token

# block_tunnel runs before any auth: with ADMIN_TUNNEL_BLOCK on, /admin/* is a 404
# for everything that came in through Cloudflare. Every mutation below writes an
# audit_log row in the same transaction as the change.
router = APIRouter(prefix="/admin", tags=["admin"], dependencies=[Depends(block_tunnel)])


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
    request: Request,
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
    audit(db, request, user, "request.status", f"request:{rid}:{body.status}")
    db.commit()
    return {"ok": True, "id": rid, "status": r.status, "resolved_item_id": r.resolved_item_id}


@router.post("/ingest")
def ingest_now(request: Request, user: models.User = Depends(get_current_admin)):
    """Re-scan the /media tree into the catalogue (idempotent)."""
    audit_now(request, user, "catalog.ingest")
    try:
        stats = run_ingest(dry_run=False)
    except IngestError as e:
        raise HTTPException(500, str(e))
    return {"ok": True, **stats}


# ---- accounts and sign-up ---------------------------------------------------------

@router.get("/users")
def list_users(user: models.User = Depends(get_current_admin), db: Session = Depends(get_db)):
    rows = db.query(models.User).order_by(models.User.created_at.desc()).all()
    return [
        {"id": u.id, "name": u.name, "email": u.email, "is_admin": u.is_admin,
         "created_at": u.created_at, "email_verified": u.email_verified_at is not None,
         "approved": u.approved_at is not None}
        for u in rows
    ]


@router.post("/users/{uid}/approve")
def approve_user(uid: int, request: Request, user: models.User = Depends(get_current_admin),
                 db: Session = Depends(get_db)):
    target = db.get(models.User, uid)
    if target is None:
        raise HTTPException(404, "User not found")
    if target.approved_at is None:
        target.approved_at = now()
    audit(db, request, user, "user.approve", f"user:{uid}")
    db.commit()
    return {"ok": True, "id": uid, "approved": True}


@router.get("/settings/signup")
def get_signup(user: models.User = Depends(get_current_admin), db: Session = Depends(get_db)):
    return {"mode": signup_mode(db)}


@router.put("/settings/signup")
def put_signup(body: schemas.SignupSettingIn, request: Request,
               user: models.User = Depends(get_current_admin), db: Session = Depends(get_db)):
    before = signup_mode(db)
    set_signup_mode(db, body.mode)
    audit(db, request, user, "settings.signup", f"{before}->{body.mode}")
    db.commit()
    return {"mode": body.mode}


# ---- admin two-factor -------------------------------------------------------------

@router.post("/2fa/setup")
def totp_setup(request: Request, user: models.User = Depends(get_admin_password_only),
               db: Session = Depends(get_db)):
    """A new seed, shown exactly once. Refused once 2FA is on: replacing it would
    need only the password-level token that 2FA exists to back up."""
    if user.totp_enabled_at is not None:
        raise ApiError(409, "2fa_already_enabled", "Two-factor authentication is already on.")
    raw, sealed = totp.new_sealed_secret()
    user.totp_secret = sealed
    audit(db, request, user, "admin.2fa.setup", f"user:{user.id}")
    db.commit()
    return {"otpauth_uri": totp.uri(raw, user.email)}


@router.post("/2fa/enable")
def totp_enable(body: schemas.OtpIn, request: Request,
                user: models.User = Depends(get_admin_password_only), db: Session = Depends(get_db)):
    if user.totp_enabled_at is not None:
        raise ApiError(409, "2fa_already_enabled", "Two-factor authentication is already on.")
    if not user.totp_secret:
        raise ApiError(400, "2fa_not_set_up", "Call /admin/2fa/setup first.")
    if not totp.verify(user.totp_secret, body.code):
        audit_now(request, user, "admin.2fa.fail", "enable")
        hit("admin_otp_fail", str(user.id), settings.rl_admin_otp_fail, settings.rl_admin_otp_fail_window_s)
        raise ApiError(400, "invalid_code", "That code is not right. Check the time on your phone.")
    user.totp_enabled_at = now()
    audit(db, request, user, "admin.2fa.enable", f"user:{user.id}")
    db.commit()
    return {"ok": True, "enabled": True}


@router.post("/2fa/step-up")
def totp_step_up(body: schemas.OtpIn, request: Request,
                 user: models.User = Depends(get_admin_password_only), db: Session = Depends(get_db)):
    """Trade one TOTP code for a short-lived X-Admin-Step-Up token, so a session of
    admin work does not need a fresh code per request."""
    if user.totp_enabled_at is None or not totp.verify(user.totp_secret, body.code):
        audit_now(request, user, "admin.2fa.fail", "step-up")
        hit("admin_otp_fail", str(user.id), settings.rl_admin_otp_fail, settings.rl_admin_otp_fail_window_s)
        raise ApiError(400, "invalid_code", "That code is not right.")
    audit(db, request, user, "admin.2fa.step_up", f"user:{user.id}")
    db.commit()
    return {"step_up_token": create_stepup_token(user.id)}
