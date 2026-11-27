import hashlib
import hmac
import time
from datetime import datetime, timedelta, timezone

import jwt
from argon2 import PasswordHasher

from app.config import settings

_ph = PasswordHasher()


def hash_password(plain: str) -> str:
    return _ph.hash(plain)


def verify_password(hashed: str, plain: str) -> bool:
    try:
        return _ph.verify(hashed, plain)
    except Exception:
        return False


def create_access_token(user_id: int) -> str:
    exp = datetime.now(timezone.utc) + timedelta(minutes=settings.jwt_expire_minutes)
    return jwt.encode(
        {"sub": str(user_id), "exp": exp},
        settings.jwt_secret,
        algorithm=settings.jwt_algorithm,
    )


def decode_token(token: str) -> dict:
    return jwt.decode(token, settings.jwt_secret, algorithms=[settings.jwt_algorithm])


# ---- signed media URLs -------------------------------------------------------
# The browser <audio> element cannot send an Authorization header, so instead of
# putting the long-lived JWT in the URL we hand out a short-lived signature that is
# only valid for one item and one user.

def _media_mac(item_id: int, user_id: int, exp: int) -> str:
    msg = f"media:{item_id}:{user_id}:{exp}".encode()
    return hmac.new(settings.jwt_secret.encode(), msg, hashlib.sha256).hexdigest()


def sign_media(item_id: int, user_id: int) -> dict:
    exp = int(time.time()) + settings.media_url_ttl_minutes * 60
    return {"uid": user_id, "exp": exp, "sig": _media_mac(item_id, user_id, exp)}


def verify_media(item_id: int, user_id: int, exp: int, sig: str) -> bool:
    if exp < time.time():
        return False
    return hmac.compare_digest(_media_mac(item_id, user_id, exp), sig)
