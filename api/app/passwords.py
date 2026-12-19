"""Password acceptance (NIST 800-63B): 8–128 characters, no composition rules,
refused if it appears in a known breach.

The breach check uses the HIBP range API with k-anonymity: only the first five
hex characters of the SHA-1 leave the server. It fails *open* — an HIBP outage
logs a line and lets the password through, so it can never block sign-up.
"""

import hashlib
import logging

import httpx

from app.config import settings

log = logging.getLogger("sravanam.passwords")
MIN_LEN, MAX_LEN = 8, 128
RANGE_URL = "https://api.pwnedpasswords.com/range/"


class PasswordRejected(Exception):
    def __init__(self, code: str, message: str):
        super().__init__(message)
        self.code, self.message = code, message


def _fetch_range(prefix: str) -> str:
    """One GET; tests replace this function (no network in tests)."""
    r = httpx.get(RANGE_URL + prefix, headers={"Add-Padding": "true", "User-Agent": "sravanam-api"},
                  timeout=settings.hibp_timeout_s)
    r.raise_for_status()
    return r.text


def is_breached(password: str) -> bool | None:
    """True / False, or None when the check could not run (fail-open)."""
    digest = hashlib.sha1(password.encode("utf-8")).hexdigest().upper()
    prefix, suffix = digest[:5], digest[5:]
    try:
        body = _fetch_range(prefix)
    except Exception as e:
        log.warning("HIBP check skipped (fail-open): %s", type(e).__name__)
        return None
    for line in body.splitlines():
        h, _, count = line.strip().partition(":")
        if h == suffix and count.strip() not in ("", "0"):  # padding rows have count 0
            return True
    return False


def check_new_password(password: str) -> None:
    if len(password) < MIN_LEN:
        raise PasswordRejected("password_too_short", f"Use at least {MIN_LEN} characters.")
    if len(password) > MAX_LEN:
        raise PasswordRejected("password_too_long", f"Use at most {MAX_LEN} characters.")
    if settings.hibp_enabled and is_breached(password):
        raise PasswordRejected(
            "password_breached",
            "This password has appeared in a data breach elsewhere. Please choose a different one.",
        )
