"""Cloudflare Turnstile, verified server-side. Skipped entirely while
TURNSTILE_SECRET is unset, so the installed app (which has no widget) keeps
working until the new app ships. Once set it fails *closed*."""

import logging

import httpx

from app.config import settings

log = logging.getLogger("sravanam.turnstile")
VERIFY_URL = "https://challenges.cloudflare.com/turnstile/v0/siteverify"


def _siteverify(token: str, ip: str) -> dict:
    """One POST; tests replace this function."""
    r = httpx.post(VERIFY_URL, data={"secret": settings.turnstile_secret, "response": token,
                                     "remoteip": ip}, timeout=5.0)
    r.raise_for_status()
    return r.json()


def passes(token: str | None, ip: str) -> bool:
    if not settings.turnstile_secret:
        return True
    if not token or len(token) > 2048:
        return False
    try:
        return bool(_siteverify(token, ip).get("success"))
    except Exception as e:
        log.warning("turnstile verify failed (closed): %s", type(e).__name__)
        return False
