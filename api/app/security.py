import hashlib
import hmac
import secrets
import time
from datetime import datetime, timedelta, timezone

import jwt
from argon2 import PasswordHasher

from app.config import settings

_ph = PasswordHasher()
# Verified against when the email is unknown, so "no such account" costs the same
# Argon2 work as "wrong password" and the two cannot be told apart by timing.
_DUMMY_HASH = _ph.hash("sravanam-dummy-password-never-matches")


def hash_password(plain: str) -> str:
    return _ph.hash(plain)


def verify_password(hashed: str, plain: str) -> bool:
    try:
        return _ph.verify(hashed, plain)
    except Exception:
        return False


def burn_password_check(plain: str) -> None:
    """Spend one Argon2 verify on nothing (unknown-email login path)."""
    verify_password(_DUMMY_HASH, plain)


def create_access_token(user_id: int, sid: int | None = None, version: int = 0) -> str:
    """Without `sid`: the legacy 7-day token every installed app understands,
    stamped with the user's token_version (omitted while it is 0, so tokens look
    exactly like today's). With `sid`: a short token bound to one refresh session."""
    now = datetime.now(timezone.utc)
    minutes = settings.jwt_expire_minutes if sid is None else settings.access_token_minutes
    claims = {"sub": str(user_id), "iat": now, "exp": now + timedelta(minutes=minutes)}
    if sid is not None:
        claims["sid"] = sid
    elif version:
        claims["tv"] = version
    return jwt.encode(claims, settings.jwt_secret, algorithm=settings.jwt_algorithm)


def create_stepup_token(user_id: int) -> str:
    """Short-lived proof that an admin just passed TOTP. `typ` keeps it from ever
    being accepted as an access token (and vice versa)."""
    now = datetime.now(timezone.utc)
    claims = {"sub": str(user_id), "typ": "admin_stepup", "iat": now,
              "exp": now + timedelta(minutes=settings.admin_stepup_minutes)}
    return jwt.encode(claims, settings.jwt_secret, algorithm=settings.jwt_algorithm)


def decode_token(token: str) -> dict:
    """Only the one configured HMAC algorithm (never `none`), and `exp` is mandatory.

    `iat` is written on every new token but not yet *required*: tokens issued before
    it existed are still inside their 7-day lifetime, and requiring it would sign
    every phone out at deploy. Require it once JWT_EXPIRE_MINUTES has passed.
    """
    return jwt.decode(
        token,
        settings.jwt_secret,
        algorithms=[settings.jwt_algorithm],
        options={"require": ["exp", "sub"]},
    )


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


# ---- stored secrets: tokens, codes, TOTP --------------------------------------

def _server_key() -> bytes:
    if settings.token_hash_key:
        return settings.token_hash_key.encode()
    # Domain-separated from the JWT signing use of the same secret.
    return hmac.new(settings.jwt_secret.encode(), b"sravanam-token-hash-v1", hashlib.sha256).digest()


def token_hash(purpose: str, value: str) -> str:
    """HMAC-SHA256 of a token or code. A DB dump alone cannot be replayed or
    brute-forced (the 6-digit codes especially) without the server key."""
    return hmac.new(_server_key(), f"{purpose}:{value}".encode(), hashlib.sha256).hexdigest()


def hash_matches(stored: str, purpose: str, value: str) -> bool:
    return hmac.compare_digest(stored, token_hash(purpose, value))


def new_token() -> str:
    return secrets.token_urlsafe(32)


def new_code() -> str:
    return f"{secrets.randbelow(10**6):06d}"


def ip_hash(ip: str) -> str:
    return token_hash("ip", ip)[:32]


def _keystream(nonce: bytes, n: int) -> bytes:
    out = b""
    block = 0
    while len(out) < n:
        out += hmac.new(_server_key(), b"seal:" + nonce + block.to_bytes(4, "big"), hashlib.sha256).digest()
        block += 1
    return out[:n]


def seal(plain: str) -> str:
    """Encrypt a short secret (the admin TOTP seed) at rest: HMAC-SHA256 in counter
    mode with a random nonce, plus an HMAC tag. No new crypto dependency."""
    nonce = secrets.token_bytes(16)
    data = plain.encode()
    ct = bytes(a ^ b for a, b in zip(data, _keystream(nonce, len(data))))
    tag = hmac.new(_server_key(), b"tag:" + nonce + ct, hashlib.sha256).hexdigest()[:32]
    return f"v1:{nonce.hex()}:{ct.hex()}:{tag}"


def unseal(sealed: str) -> str:
    _, nonce_h, ct_h, tag = sealed.split(":")
    nonce, ct = bytes.fromhex(nonce_h), bytes.fromhex(ct_h)
    want = hmac.new(_server_key(), b"tag:" + nonce + ct, hashlib.sha256).hexdigest()[:32]
    if not hmac.compare_digest(want, tag):
        raise ValueError("sealed value was tampered with or the key changed")
    return bytes(a ^ b for a, b in zip(ct, _keystream(nonce, len(ct)))).decode()
