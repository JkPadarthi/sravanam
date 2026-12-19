"""Outgoing mail. `MAIL_BACKEND` picks the transport:

- `console` (default): logs one redacted line and keeps the last mails in
  `OUTBOX` (tests read codes and links from there). Nothing leaves the host.
- `resend`: HTTPS POST to the Resend API. Logs only a redacted recipient and the
  outcome — never the body, so codes and links never reach a log.

Callers use `send_safe` from a background task: a mail outage must never turn
into a failed sign-up, and mail latency must not leak (reset request timing).
"""

import logging
from collections import deque

import httpx

from app.config import settings

log = logging.getLogger("sravanam.mail")
OUTBOX: deque[dict] = deque(maxlen=50)
RESEND_URL = "https://api.resend.com/emails"


class MailError(Exception):
    pass


def redact(addr: str) -> str:
    local, _, domain = addr.partition("@")
    return f"{local[:1]}***@{domain}" if domain else "***"


def _console(to: str, subject: str, text: str, html: str) -> None:
    OUTBOX.append({"to": to, "subject": subject, "text": text, "html": html})
    log.info("mail (console) to=%s chars=%d", redact(to), len(text))


def _resend(to: str, subject: str, text: str, html: str) -> None:
    if not settings.resend_api_key or not settings.mail_from:
        raise MailError("RESEND_API_KEY and MAIL_FROM must be set for MAIL_BACKEND=resend")
    try:
        r = httpx.post(
            RESEND_URL,
            headers={"Authorization": f"Bearer {settings.resend_api_key}"},
            json={"from": settings.mail_from, "to": [to], "subject": subject, "text": text, "html": html},
            timeout=10.0,
        )
    except httpx.HTTPError as e:
        raise MailError(f"resend unreachable: {type(e).__name__}") from None
    if r.status_code >= 300:
        raise MailError(f"resend refused: HTTP {r.status_code}")
    log.info("mail (resend) to=%s status=%d", redact(to), r.status_code)


def send(to: str, subject: str, text: str, html: str) -> None:
    (_resend if settings.mail_backend == "resend" else _console)(to, subject, text, html)


def send_safe(to: str, mail: tuple[str, str, str]) -> None:
    """`mail` is (subject, text, html) from app.mail_templates."""
    try:
        send(to, *mail)
    except Exception as e:  # never propagate into the request that triggered it
        log.error("mail to %s failed: %s", redact(to), e)
