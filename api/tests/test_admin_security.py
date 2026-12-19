"""Admin hardening: TOTP 2FA, step-up tokens, the append-only audit log and the
tunnel block."""

from urllib.parse import parse_qs, urlparse

import pyotp
import pytest
from fastapi.testclient import TestClient

from app import models
from app.config import settings
from app.main import app
from conftest import bearer, fresh_ip


def _enable_2fa(client, tok) -> pyotp.TOTP:
    r = client.post("/admin/2fa/setup", headers=bearer(tok))
    assert r.status_code == 200
    uri = r.json()["otpauth_uri"]
    assert uri.startswith("otpauth://totp/")
    totp = pyotp.TOTP(parse_qs(urlparse(uri).query)["secret"][0])
    assert client.post("/admin/2fa/enable", json={"code": totp.now()}, headers=bearer(tok)).status_code == 200
    return totp


def _actions(db):
    db.expire_all()
    return [a.action for a in db.query(models.AuditLog).order_by(models.AuditLog.id)]


def test_admin_otp_required_once_enabled(client, db, admin):
    _, tok = admin
    assert client.get("/admin/summary", headers=bearer(tok)).status_code == 200  # before: unchanged
    totp = _enable_2fa(client, tok)
    r = client.get("/admin/summary", headers=bearer(tok))
    assert r.status_code == 403 and r.json()["code"] == "admin_otp_required"
    bad = client.get("/admin/summary", headers={**bearer(tok), "X-Admin-OTP": "000000"})
    assert bad.status_code == 403
    ok = client.get("/admin/summary", headers={**bearer(tok), "X-Admin-OTP": totp.now()})
    assert ok.status_code == 200
    me = client.get("/auth/me", headers=bearer(tok)).json()
    assert me["admin_2fa"] is True


def test_totp_seed_is_sealed_at_rest(client, db, admin):
    u, tok = admin
    r = client.post("/admin/2fa/setup", headers=bearer(tok))
    raw = parse_qs(urlparse(r.json()["otpauth_uri"]).query)["secret"][0]
    stored = db.get(models.User, u.id).totp_secret
    assert stored.startswith("v1:") and raw not in stored


def test_setup_refused_once_enabled_and_enable_needs_a_real_code(client, admin):
    _, tok = admin
    client.post("/admin/2fa/setup", headers=bearer(tok))
    assert client.post("/admin/2fa/enable", json={"code": "000000"}, headers=bearer(tok)).status_code == 400
    _enable_2fa(client, tok)
    assert client.post("/admin/2fa/setup", headers=bearer(tok)).status_code == 409
    assert client.post("/admin/2fa/enable", json={"code": "123456"}, headers=bearer(tok)).status_code == 409


def test_step_up_token(client, admin, alice):
    _, tok = admin
    totp = _enable_2fa(client, tok)
    assert client.post("/admin/2fa/step-up", json={"code": "000000"}, headers=bearer(tok)).status_code == 400
    step = client.post("/admin/2fa/step-up", json={"code": totp.now()}, headers=bearer(tok)).json()["step_up_token"]
    h = {**bearer(tok), "X-Admin-Step-Up": step}
    assert client.get("/admin/requests", headers=h).status_code == 200
    # It is never an access token, and never someone else's step-up.
    assert client.get("/auth/me", headers=bearer(step)).status_code == 401
    assert client.get("/admin/summary", headers={**bearer(alice[1]), "X-Admin-Step-Up": step}).status_code == 403


def test_admin_require_2fa_flag(client, monkeypatch, admin):
    _, tok = admin
    monkeypatch.setattr(settings, "admin_require_2fa", True)
    r = client.get("/admin/summary", headers=bearer(tok))
    assert r.status_code == 403 and r.json()["code"] == "admin_2fa_required"
    totp = _enable_2fa(client, tok)  # setup/enable stay reachable
    assert client.get("/admin/summary", headers={**bearer(tok), "X-Admin-OTP": totp.now()}).status_code == 200


def test_otp_failures_are_rate_limited(client, admin):
    _, tok = admin
    totp = _enable_2fa(client, tok)
    codes = [client.get("/admin/summary", headers={**bearer(tok), "X-Admin-OTP": "000000"}).status_code
             for _ in range(settings.rl_admin_otp_fail + 1)]
    assert codes[-1] == 429 and set(codes[:-1]) == {403}
    # A right code still works: only failures are counted.
    assert client.get("/admin/summary", headers={**bearer(tok), "X-Admin-OTP": totp.now()}).status_code == 200


def test_audit_row_written_for_every_mutation(client, db, admin, alice):
    u, tok = admin
    client.post("/requests", json={"title": "Gita"}, headers=bearer(alice[1]))
    client.patch("/admin/requests/1", json={"status": "accepted"}, headers=bearer(tok))
    client.put("/admin/settings/signup", json={"mode": "approval"}, headers=bearer(tok))
    client.post(f"/admin/users/{alice[0].id}/approve", headers=bearer(tok))
    client.post("/admin/ingest", headers=bearer(tok))
    totp = _enable_2fa(client, tok)
    client.post("/admin/2fa/step-up", json={"code": totp.now()}, headers=bearer(tok))
    client.get("/admin/summary", headers=bearer(tok))  # no OTP: a failure is recorded
    assert _actions(db) == ["request.status", "settings.signup", "user.approve", "catalog.ingest",
                            "admin.2fa.setup", "admin.2fa.enable", "admin.2fa.step_up", "admin.2fa.fail"]
    row = db.query(models.AuditLog).first()
    assert row.actor_id == u.id and row.target == "request:1:accepted"
    assert len(row.ip_hash) == 32 and "203.0." not in row.ip_hash
    # Reads are not audited.
    n = len(_actions(db))
    client.get("/admin/users", headers={**bearer(tok), "X-Admin-OTP": totp.now()})
    assert len(_actions(db)) == n


def test_failed_admin_mutation_is_not_audited_as_done(client, db, admin):
    _, tok = admin
    assert client.post("/admin/users/999/approve", headers=bearer(tok)).status_code == 404
    assert _actions(db) == []


@pytest.mark.parametrize("path", ["/admin/summary", "/admin/2fa/setup", "/admin/settings/signup"])
def test_tunnel_block(admin, monkeypatch, path):
    _, tok = admin
    method = "POST" if "2fa" in path else "GET"
    monkeypatch.setattr(settings, "admin_tunnel_block", True)
    with TestClient(app, client=("10.99.0.5", 1)) as proxy:  # a trusted proxy (cloudflared)
        r = proxy.request(method, path, headers={**bearer(tok), "CF-Connecting-IP": "198.51.100.7"})
        assert r.status_code == 404
        # No header from the trusted peer = a local request (tailnet / ssh tunnel).
        assert proxy.request(method, path, headers=bearer(tok)).status_code == 200
    # A direct client cannot get itself blocked or unblocked by faking the header.
    with TestClient(app, client=(fresh_ip(), 1)) as direct:
        r = direct.request(method, path, headers={**bearer(tok), "CF-Connecting-IP": "198.51.100.7"})
        assert r.status_code == 200
    # Non-admin routes through the tunnel are unaffected.
    with TestClient(app, client=("10.99.0.5", 1)) as proxy:
        assert proxy.get("/auth/me", headers={**bearer(tok), "CF-Connecting-IP": "198.51.100.7"}).status_code == 200


def test_tunnel_block_off_by_default(admin):
    _, tok = admin
    with TestClient(app, client=("10.99.0.5", 1)) as proxy:
        r = proxy.get("/admin/summary", headers={**bearer(tok), "CF-Connecting-IP": "198.51.100.7"})
        assert r.status_code == 200
