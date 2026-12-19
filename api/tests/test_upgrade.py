"""POST /auth/upgrade: the zero-tap move from v1.8.9's legacy 7-day token to an
app2 session (short access token + rotating refresh token)."""

from datetime import datetime, timedelta, timezone

import jwt

from app import models
from app.config import settings
from app.security import create_access_token, create_stepup_token
from conftest import bearer

SECRET = settings.jwt_secret


def _claims(tok):
    return jwt.decode(tok, SECRET, algorithms=["HS256"])


def _upgrade(c, tok, device="Redmi Note 12"):
    return c.post("/auth/upgrade", json={"device_name": device}, headers=bearer(tok))


def test_upgrade_legacy_token_returns_a_working_pair(client, db, alice, catalog):
    user, legacy = alice
    r = _upgrade(client, legacy)
    assert r.status_code == 200, r.text
    body = r.json()
    assert set(body) == {"access_token", "refresh_token", "expires_in", "token_type"}
    assert body["expires_in"] == settings.access_token_minutes * 60
    c = _claims(body["access_token"])
    assert "sid" in c and c["sub"] == str(user.id)
    # It is a real session: listed under the phone's name, refreshable, streams.
    [row] = client.get("/auth/sessions", headers=bearer(body["access_token"])).json()
    assert row["device_name"] == "Redmi Note 12" and row["current"] is True
    item = catalog["items"][0]
    assert client.get(f"/media/{item}/stream", headers=bearer(body["access_token"])).status_code == 200
    r2 = client.post("/auth/refresh", json={"refresh_token": body["refresh_token"]})
    assert r2.status_code == 200
    # The upgrade is on the audit log, without the token itself.
    [log] = db.query(models.AuditLog).filter_by(action="auth.upgrade").all()
    assert log.actor_id == user.id and legacy not in log.target


def test_upgrade_does_not_sign_out_other_v189_phones(client, alice):
    _, legacy = alice
    other_phone = create_access_token(alice[0].id)
    assert _upgrade(client, legacy).status_code == 200
    assert client.get("/auth/me", headers=bearer(other_phone)).status_code == 200


def test_upgrade_sends_no_new_device_mail(client, alice):
    from app import mailer
    assert _upgrade(client, alice[1]).status_code == 200
    assert list(mailer.OUTBOX) == []


def test_upgrade_rejects_app2_token_with_409(client, alice):
    first = _upgrade(client, alice[1]).json()
    r = _upgrade(client, first["access_token"])
    assert r.status_code == 409 and r.json()["code"] == "already_upgraded"


def test_upgrade_rejects_expired_legacy_token(client, alice):
    past = datetime.now(timezone.utc) - timedelta(days=8)
    expired = jwt.encode({"sub": str(alice[0].id), "iat": past, "exp": past + timedelta(days=7)},
                         SECRET, algorithm="HS256")
    assert _upgrade(client, expired).status_code == 401


def test_upgrade_rejects_revoked_legacy_token(client, alice):
    _, legacy = alice
    # logout-all (or a reset / password change) bumps token_version: the old token is dead.
    pair = _upgrade(client, legacy).json()
    assert client.post("/auth/logout-all", headers=bearer(pair["access_token"])).status_code == 200
    assert _upgrade(client, legacy).status_code == 401


def test_upgrade_rejects_garbage_missing_and_stepup_tokens(client, admin):
    assert client.post("/auth/upgrade", json={}).status_code == 401
    assert _upgrade(client, "garbage").status_code == 401
    forged = jwt.encode({"sub": str(admin[0].id), "exp": datetime.now(timezone.utc) + timedelta(days=1)},
                        "wrong-secret-" + "y" * 40, algorithm="HS256")
    assert _upgrade(client, forged).status_code == 401
    assert _upgrade(client, create_stepup_token(admin[0].id)).status_code == 401


def test_upgrade_rejects_deleted_user(client, alice):
    _, legacy = alice
    assert client.delete("/auth/me", headers=bearer(legacy)).status_code == 200
    assert _upgrade(client, legacy).status_code == 401


def test_retry_with_same_legacy_token_replaces_the_first_family(client, alice):
    """The first answer was lost on a bad network; next launch asks again. The
    phone gets a fresh pair and the orphaned one (or a thief's) stops working."""
    _, legacy = alice
    first = _upgrade(client, legacy).json()
    second = _upgrade(client, legacy).json()
    assert second["refresh_token"] != first["refresh_token"]
    assert client.get("/auth/me", headers=bearer(first["access_token"])).status_code == 401
    assert client.post("/auth/refresh", json={"refresh_token": first["refresh_token"]}).status_code == 401
    assert client.get("/auth/me", headers=bearer(second["access_token"])).status_code == 200
    assert len(client.get("/auth/sessions", headers=bearer(second["access_token"])).json()) == 1


def test_retry_does_not_touch_sessions_from_a_different_legacy_token(client, alice):
    _, legacy = alice
    # A second v1.8.9 phone's token: different iat, so a different token.
    later = datetime.now(timezone.utc) + timedelta(seconds=5)
    tablet_legacy = jwt.encode({"sub": str(alice[0].id), "iat": later, "exp": later + timedelta(days=7)},
                               SECRET, algorithm="HS256")
    phone = _upgrade(client, legacy, "phone").json()
    _upgrade(client, tablet_legacy, "tablet")
    _upgrade(client, tablet_legacy, "tablet")
    assert client.get("/auth/me", headers=bearer(phone["access_token"])).status_code == 200


def test_upgrade_is_rate_limited_per_user(client, alice):
    _, legacy = alice
    for _ in range(settings.rl_upgrade_user):
        assert _upgrade(client, legacy).status_code == 200
    r = _upgrade(client, legacy)
    assert r.status_code == 429 and "retry-after" in r.headers


def test_upgrade_is_rate_limited_per_ip(client):
    for _ in range(settings.rl_upgrade_ip):
        assert _upgrade(client, "garbage").status_code == 401
    assert _upgrade(client, "garbage").status_code == 429
