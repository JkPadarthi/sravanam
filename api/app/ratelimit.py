"""Fixed-window rate limits, counted in Postgres.

Prod runs two uvicorn workers on one host, so a counter in process memory would
let every limit through twice. One upsert per attempt on a tiny table holds across
workers with no new infrastructure.

Fixed windows allow up to 2× the limit across a window boundary; for login and
sign-up abuse that is an acceptable price for one round-trip and no locking.

Future reset / verify endpoints use the same `hit()`.
"""

import hashlib
import hmac
import math
import random
import time
from datetime import datetime, timezone

from fastapi import HTTPException, status
from sqlalchemy import delete
from sqlalchemy.dialects.postgresql import insert

from app import models
from app.config import settings
from app.db import engine

_T = models.RateLimit.__table__


def _key(bucket: str, window: int, identity: str) -> str:
    # Keyed hash: the table never holds an email or IP in readable form.
    digest = hmac.new(
        settings.jwt_secret.encode(), f"rl:{identity}".encode(), hashlib.sha256
    ).hexdigest()[:40]
    return f"{bucket}:{window}:{digest}"


def hit(bucket: str, identity: str, limit: int, window_s: int) -> None:
    """Count one attempt; raise 429 with Retry-After once `limit` is exceeded."""
    if not settings.rate_limit_enabled:
        return
    now = time.time()
    window = int(now // window_s)
    reset_at = (window + 1) * window_s
    expires = datetime.fromtimestamp(reset_at, timezone.utc)
    stmt = (
        insert(_T)
        .values(key=_key(bucket, window, identity), count=1, expires_at=expires)
        .on_conflict_do_update(index_elements=[_T.c.key], set_={"count": _T.c.count + 1})
        .returning(_T.c.count)
    )
    # Its own short transaction: the attempt counts even when the request fails.
    with engine.begin() as conn:
        count = conn.execute(stmt).scalar_one()
        if random.random() < 0.02:  # amortised sweep of dead windows
            conn.execute(delete(_T).where(_T.c.expires_at < datetime.now(timezone.utc)))
    if count > limit:
        raise HTTPException(
            status.HTTP_429_TOO_MANY_REQUESTS,
            "Too many attempts. Please wait a little and try again.",
            headers={"Retry-After": str(max(1, math.ceil(reset_at - now)))},
        )
