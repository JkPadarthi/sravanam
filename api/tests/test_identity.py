"""Phase 2a identity: old clients unchanged, refresh rotation + reuse detection,
verification, reset, account page, breached passwords, Turnstile."""

import hashlib
import logging
import re
from datetime import timedelta

import jwt
import pytest
from fastapi.testclient import TestClient

from app import mailer, models, passwords
from app.config import settings
from app.identity import now
from app.main import app
from conftest import HIBP_RANGES, PASSWORD, REAL_RESEND, bearer, fresh_ip

SECRET = settings.jwt_secret
NEW_PW = "a brand new passphrase"


def _claims(tok):
    return jwt.decode(tok, SECRET, algorithms=["HS256"])


def _login(c, email="alice@example.org", password=PASSWORD, **extra):
    return c.post("/auth/login", json={"email": email, "password": password, **extra})


def _app2(c, email="alice@example.org", device="Redmi Note 12", password=PASSWORD):
    r = _login(c, email, password, client="app2", device_name=device)
    assert r.status_code == 200, r.text
    return r.json()


def _mails_to(addr):
    return [m for m in mailer.OUTBOX if m["to"] == addr]


def _code(addr):
    return re.search(r"\b(\d{6})\b", _mails_to(addr)[-1]["text"]).group(1)


# ---- the installed app (v1.8.9) sees no change -----------------------------------

def test_old_client_login_gets_7_day_token_and_streams(client, alice, catalog):
    r = _login(client)
    assert r.status_code == 200
    body = r.json()
    assert set(body) == {"access_token", "user"}  # no new keys for the old app
    assert set(body["user"]) == {"id", "name", "email", "is_admin", "created_at"}
    c = _claims(body["access_token"])
    assert c["exp"] - c["iat"] == 7 * 24 * 3600 and "sid" not in c
    item = catalog["items"][0]
    s = client.get(f"/media/{item}/stream", headers=bearer(body["access_token"]))
    assert s.status_code == 200 and s.content.startswith(b"ID3")
    assert client.put(f"/progress/{item}", json={"position_s": 5},
                      headers=bearer(body["access_token"])).status_code == 200


def test_old_client_register_unchanged(client):
    r = client.post("/auth/register", json={"name": "N", "email": "n@example.org", "password": "long enough pw"})
    assert r.status_code == 200 and set(r.json()) == {"access_token", "user"}
    c = _claims(r.json()["access_token"])
    assert c["exp"] - c["iat"] == settings.jwt_expire_minutes * 60


def test_unknown_client_tag_is_treated_as_old(client, alice):
    assert set(_login(client, client="app3").json()) == {"access_token", "user"}


# ---- app2: refresh tokens -----------------------------------------------------------

def test_app2_login_gets_short_token_and_refresh(client, alice):
    body = _app2(client)
    assert body["expires_in"] == 15 * 60 and body["refresh_token"]
    c = _claims(body["access_token"])
    assert c["exp"] - c["iat"] == 15 * 60 and isinstance(c["sid"], int)
    assert client.get("/auth/me", headers=bearer(body["access_token"])).status_code == 200


def test_app2_via_header(client, alice):
    r = client.post("/auth/login", json={"email": "alice@example.org", "password": PASSWORD},
                    headers={"X-Client": "app2"})
    assert "refresh_token" in r.json()


def test_refresh_rotates_and_reuse_kills_the_family(client, db, alice):
    first = _app2(client)
    r1 = client.post("/auth/refresh", json={"refresh_token": first["refresh_token"]})
    assert r1.status_code == 200
    second = r1.json()
    assert second["refresh_token"] != first["refresh_token"]
    # The rotated-away access token lives out its 15 minutes; the new one works.
    assert client.get("/auth/me", headers=bearer(first["access_token"])).status_code == 200
    assert client.get("/auth/me", headers=bearer(second["access_token"])).status_code == 200

    old_row = db.query(models.AuthSession).filter_by(id=_claims(first["access_token"])["sid"]).one()
    assert old_row.revoke_reason == "rotated" and old_row.replaced_by == _claims(second["access_token"])["sid"]

    # Replay of the first refresh token = it was copied. 401, and the whole family dies.
    assert client.post("/auth/refresh", json={"refresh_token": first["refresh_token"]}).status_code == 401
    assert client.post("/auth/refresh", json={"refresh_token": second["refresh_token"]}).status_code == 401
    for tok in (first["access_token"], second["access_token"]):
        assert client.get("/auth/me", headers=bearer(tok)).status_code == 401
    db.expire_all()
    assert {r.revoke_reason for r in db.query(models.AuthSession).all()} == {"reuse"}


def test_reuse_kills_only_that_device(client, alice):
    phone, tablet = _app2(client, device="phone"), _app2(client, device="tablet")
    client.post("/auth/refresh", json={"refresh_token": phone["refresh_token"]})
    client.post("/auth/refresh", json={"refresh_token": phone["refresh_token"]})  # reuse
    assert client.post("/auth/refresh", json={"refresh_token": tablet["refresh_token"]}).status_code == 200


def test_refresh_garbage_and_expired(client, db, alice):
    assert client.post("/auth/refresh", json={"refresh_token": "x" * 43}).status_code == 401
    body = _app2(client)
    db.query(models.AuthSession).update({"expires_at": now() - timedelta(seconds=1)})
    db.commit()
    assert client.post("/auth/refresh", json={"refresh_token": body["refresh_token"]}).status_code == 401


def test_refresh_token_stored_hashed(client, db, alice):
    body = _app2(client)
    row = db.query(models.AuthSession).one()
    assert body["refresh_token"] not in row.token_hash and len(row.token_hash) == 64


# ---- devices ----------------------------------------------------------------------

def test_sessions_list_delete_and_current(client, alice, bob):
    a1, a2 = _app2(client, device="phone"), _app2(client, device="tablet")
    b = _app2(client, "bob@example.org", device="bob phone")
    rows = client.get("/auth/sessions", headers=bearer(a1["access_token"])).json()
    assert {r["device_name"] for r in rows} == {"phone", "tablet"}
    assert [r["device_name"] for r in rows if r["current"]] == ["phone"]
    # Someone else's session id is a 404, and nothing happens to it.
    [bob_row] = client.get("/auth/sessions", headers=bearer(b["access_token"])).json()
    assert client.delete(f"/auth/sessions/{bob_row['id']}", headers=bearer(a1["access_token"])).status_code == 404
    assert client.get("/auth/me", headers=bearer(b["access_token"])).status_code == 200
    # Signing the tablet out from the phone.
    tablet = next(r for r in rows if r["device_name"] == "tablet")
    assert client.delete(f"/auth/sessions/{tablet['id']}", headers=bearer(a1["access_token"])).status_code == 200
    assert client.get("/auth/me", headers=bearer(a2["access_token"])).status_code == 401
    assert client.post("/auth/refresh", json={"refresh_token": a2["refresh_token"]}).status_code == 401
    assert client.get("/auth/me", headers=bearer(a1["access_token"])).status_code == 200


def test_logout_all_includes_legacy_tokens(client, alice):
    legacy = _login(client).json()["access_token"]
    new = _app2(client)
    assert client.post("/auth/logout-all", headers=bearer(new["access_token"])).status_code == 200
    for tok in (legacy, new["access_token"], alice[1]):
        assert client.get("/auth/me", headers=bearer(tok)).status_code == 401
    assert client.post("/auth/refresh", json={"refresh_token": new["refresh_token"]}).status_code == 401
    assert _login(client).status_code == 200  # signing in again is fine


def test_new_device_notice(client, alice):
    _app2(client, device="Redmi Note 12")
    assert "Redmi Note 12" in _mails_to("alice@example.org")[-1]["text"]
    n = len(mailer.OUTBOX)
    _app2(client, device="Redmi Note 12")
    assert len(mailer.OUTBOX) == n  # same device: no mail
    _login(client)  # old clients never trigger it
    assert len(mailer.OUTBOX) == n


# ---- password reset ---------------------------------------------------------------

def test_reset_responses_identical_for_unknown_email(client, alice):
    known = client.post("/auth/reset/request", json={"email": "alice@example.org"})
    unknown = client.post("/auth/reset/request", json={"email": "ghost@example.org"})
    assert known.status_code == unknown.status_code == 202
    assert known.content == unknown.content
    assert sorted(known.headers.keys()) == sorted(unknown.headers.keys())
    assert len(_mails_to("alice@example.org")) == 1 and not _mails_to("ghost@example.org")


def _reset_token():
    text = _mails_to("alice@example.org")[-1]["text"]
    url = re.search(r"https://sravanam\.test/reset#token=(\S+)", text)
    assert url, text
    return url.group(1)


def test_reset_revokes_every_session(client, db, alice):
    legacy = _login(client).json()["access_token"]
    phone, tablet = _app2(client, device="phone"), _app2(client, device="tablet")
    client.post("/auth/reset/request", json={"email": "alice@example.org"})
    tok = _reset_token()
    assert tok not in str([r.token_hash for r in db.query(models.ResetToken)])  # hashed at rest
    r = client.post("/auth/reset/confirm", json={"token": tok, "new_password": NEW_PW})
    assert r.status_code == 200
    for t in (legacy, alice[1], phone["access_token"], tablet["access_token"]):
        assert client.get("/auth/me", headers=bearer(t)).status_code == 401
    for rt in (phone["refresh_token"], tablet["refresh_token"]):
        assert client.post("/auth/refresh", json={"refresh_token": rt}).status_code == 401
    assert _login(client).status_code == 401
    assert _login(client, password=NEW_PW).status_code == 200
    # Single use.
    again = client.post("/auth/reset/confirm", json={"token": tok, "new_password": "another new passphrase"})
    assert again.status_code == 400 and again.json()["code"] == "invalid_token"


def test_reset_token_expires_and_new_request_supersedes(client, db, alice):
    client.post("/auth/reset/request", json={"email": "alice@example.org"})
    first = _reset_token()
    client.post("/auth/reset/request", json={"email": "alice@example.org"})
    second = _reset_token()
    assert client.post("/auth/reset/confirm", json={"token": first, "new_password": NEW_PW}).status_code == 400
    db.query(models.ResetToken).update({"expires_at": now() - timedelta(seconds=1)})
    db.commit()
    assert client.post("/auth/reset/confirm", json={"token": second, "new_password": NEW_PW}).status_code == 400


def test_reset_rejects_weak_password_without_using_the_token(client, alice):
    client.post("/auth/reset/request", json={"email": "alice@example.org"})
    tok = _reset_token()
    r = client.post("/auth/reset/confirm", json={"token": tok, "new_password": "short"})
    assert r.status_code == 400 and r.json()["code"] == "password_too_short"
    assert client.post("/auth/reset/confirm", json={"token": tok, "new_password": NEW_PW}).status_code == 200


# ---- email verification -----------------------------------------------------------

def _register(c, email="new@example.org", **extra):
    return c.post("/auth/register", json={"name": "New", "email": email,
                                               "password": "long enough pw", **extra})


def test_register_sends_code_and_confirm_verifies(client, db):
    tok = _register(client).json()["access_token"]
    assert client.get("/auth/me", headers=bearer(tok)).json()["email_verified"] is False
    code = _code("new@example.org")
    assert code not in str([r.code_hash for r in db.query(models.EmailCode)])
    r = client.post("/auth/verify/confirm", json={"email": "new@example.org", "code": code})
    assert r.status_code == 200
    assert client.get("/auth/me", headers=bearer(tok)).json()["email_verified"] is True


def test_verification_attempts_are_capped(client):
    _register(client)
    code = _code("new@example.org")
    wrong = f"{(int(code) + 1) % 10**6:06d}"
    for _ in range(settings.verify_code_max_attempts):
        r = client.post("/auth/verify/confirm", json={"email": "new@example.org", "code": wrong})
        assert r.status_code == 400 and r.json()["code"] == "invalid_code"
    # The right code is now dead too.
    assert client.post("/auth/verify/confirm", json={"email": "new@example.org", "code": code}).status_code == 400
    # A fresh code works.
    assert client.post("/auth/verify/request", json={"email": "new@example.org"}).status_code == 202
    fresh = _code("new@example.org")
    assert client.post("/auth/verify/confirm", json={"email": "new@example.org", "code": fresh}).status_code == 200


def test_verification_code_expires(client, db):
    _register(client)
    db.query(models.EmailCode).update({"expires_at": now() - timedelta(seconds=1)})
    db.commit()
    r = client.post("/auth/verify/confirm", json={"email": "new@example.org", "code": _code("new@example.org")})
    assert r.status_code == 400


def test_verify_request_does_not_reveal_accounts(client, alice):
    unknown = client.post("/auth/verify/request", json={"email": "ghost@example.org"})
    verified = client.post("/auth/verify/request", json={"email": "alice@example.org"})
    assert unknown.status_code == verified.status_code == 202 and unknown.content == verified.content
    bad = client.post("/auth/verify/confirm", json={"email": "ghost@example.org", "code": "123456"})
    assert bad.status_code == 400 and bad.json()["code"] == "invalid_code"


def test_require_verification_gates_content_not_sign_in(client, monkeypatch, catalog):
    monkeypatch.setattr(settings, "require_email_verification", True)
    tok = _register(client).json()["access_token"]
    item = catalog["items"][0]
    for method, path in (("GET", "/progress"), ("GET", f"/media/{item}/stream"), ("GET", f"/media/{item}/url"),
                         ("GET", "/progress/continue")):
        r = client.request(method, path, headers=bearer(tok))
        assert r.status_code == 403 and r.json() == {"detail": "verify_email"}, path
    assert client.get("/auth/me", headers=bearer(tok)).status_code == 200
    assert _login(client, "new@example.org", "long enough pw").status_code == 200
    client.post("/auth/verify/confirm", json={"email": "new@example.org", "code": _code("new@example.org")})
    assert client.get("/progress", headers=bearer(tok)).status_code == 200


def test_require_verification_leaves_existing_users_alone(client, monkeypatch, db, alice, catalog):
    """Migration-backfilled accounts are verified; the flag never locks them out."""
    monkeypatch.setattr(settings, "require_email_verification", True)
    db.query(models.User).update({"email_verified_at": now()})
    db.commit()
    assert client.get("/progress", headers=bearer(alice[1])).status_code == 200


# ---- account page -----------------------------------------------------------------

def test_password_change_revokes_other_sessions_only(client, alice):
    here, there = _app2(client, device="here"), _app2(client, device="there")
    legacy = _login(client).json()["access_token"]
    bad = client.post("/auth/password", json={"current": "nope", "new": NEW_PW}, headers=bearer(here["access_token"]))
    assert bad.status_code == 400 and bad.json()["code"] == "wrong_password"
    r = client.post("/auth/password", json={"current": PASSWORD, "new": NEW_PW}, headers=bearer(here["access_token"]))
    assert r.status_code == 200 and "access_token" not in r.json()
    assert client.get("/auth/me", headers=bearer(here["access_token"])).status_code == 200
    assert client.post("/auth/refresh", json={"refresh_token": here["refresh_token"]}).status_code == 200
    assert client.get("/auth/me", headers=bearer(there["access_token"])).status_code == 401
    assert client.get("/auth/me", headers=bearer(legacy)).status_code == 401


def test_password_change_from_old_client_hands_back_a_token(client, alice):
    legacy = _login(client).json()["access_token"]
    r = client.post("/auth/password", json={"current": PASSWORD, "new": NEW_PW}, headers=bearer(legacy))
    assert r.status_code == 200
    assert client.get("/auth/me", headers=bearer(legacy)).status_code == 401
    assert client.get("/auth/me", headers=bearer(r.json()["access_token"])).status_code == 200


def test_email_change(client, alice, bob):
    _, tok = alice
    assert client.post("/auth/email", json={"password": "nope", "new_email": "a2@example.org"},
                       headers=bearer(tok)).status_code == 400
    assert client.post("/auth/email", json={"password": PASSWORD, "new_email": "bob@example.org"},
                       headers=bearer(tok)).status_code == 400
    r = client.post("/auth/email", json={"password": PASSWORD, "new_email": "A2@example.org"}, headers=bearer(tok))
    assert r.status_code == 200 and r.json() == {"ok": True, "email": "a2@example.org", "email_verified": False}
    me = client.get("/auth/me", headers=bearer(tok)).json()
    assert me["email"] == "a2@example.org" and me["email_verified"] is False
    notice = _mails_to("alice@example.org")[-1]["text"]
    assert "a***@example.org" in notice and not re.search(r"\b\d{6}\b", notice)
    code = _code("a2@example.org")
    assert client.post("/auth/verify/confirm", json={"email": "a2@example.org", "code": code}).status_code == 200


def test_delete_account_with_sessions_and_codes(client, db, alice):
    body = _app2(client)
    client.post("/auth/reset/request", json={"email": "alice@example.org"})
    assert client.delete("/auth/me", headers=bearer(body["access_token"])).status_code == 200
    db.expire_all()
    for m in (models.AuthSession, models.ResetToken, models.EmailCode):
        assert db.query(m).count() == 0


# ---- passwords: length + breach check ---------------------------------------------

def _breach(pw: str, count: int = 42):
    sha = hashlib.sha1(pw.encode()).hexdigest().upper()
    HIBP_RANGES[sha[:5]] = f"0000000000000000000000000000000000A:0\r\n{sha[5:]}:{count}\r\n"


def test_breached_password_refused_on_register(client):
    _breach("password123")
    r = client.post("/auth/register", json={"name": "N", "email": "n@example.org", "password": "password123"})
    assert r.status_code == 400 and r.json()["code"] == "password_breached"
    assert "breach" in r.json()["detail"]  # the old app shows `detail` as a sentence


def test_breach_check_on_change_and_reset(client, alice):
    _breach(NEW_PW)
    r = client.post("/auth/password", json={"current": PASSWORD, "new": NEW_PW}, headers=bearer(alice[1]))
    assert r.status_code == 400 and r.json()["code"] == "password_breached"
    client.post("/auth/reset/request", json={"email": "alice@example.org"})
    r = client.post("/auth/reset/confirm", json={"token": _reset_token(), "new_password": NEW_PW})
    assert r.status_code == 400 and r.json()["code"] == "password_breached"


def test_hibp_sends_only_a_5_char_prefix_and_ignores_padding(monkeypatch):
    seen = []
    sha = hashlib.sha1(b"some passphrase").hexdigest().upper()
    monkeypatch.setattr(passwords, "_fetch_range", lambda p: seen.append(p) or f"{sha[5:]}:0\n")
    assert passwords.is_breached("some passphrase") is False  # count 0 = padding row
    assert seen == [sha[:5]]


def test_hibp_outage_fails_open(client, monkeypatch, caplog):
    def down(prefix):
        raise TimeoutError("hibp down")

    monkeypatch.setattr(passwords, "_fetch_range", down)
    with caplog.at_level(logging.WARNING, logger="sravanam.passwords"):
        r = client.post("/auth/register", json={"name": "N", "email": "n@example.org", "password": "long enough pw"})
    assert r.status_code == 200
    assert "fail-open" in caplog.text


def test_hibp_can_be_disabled(client, monkeypatch):
    monkeypatch.setattr(settings, "hibp_enabled", False)
    _breach("password123")
    assert client.post("/auth/register", json={"name": "N", "email": "n@example.org",
                                               "password": "password123"}).status_code == 200


def test_password_length_bounds(client):
    assert _register(client, password="x" * 7).status_code == 422
    assert _register(client, email="b@example.org", password="x" * 129).status_code == 422
    assert _register(client, email="c@example.org", password="x" * 128).status_code == 200


# ---- sign-up modes ----------------------------------------------------------------

def _set_mode(client, admin_tok, mode):
    r = client.put("/admin/settings/signup", json={"mode": mode}, headers=bearer(admin_tok))
    assert r.status_code == 200 and r.json() == {"mode": mode}


def test_signup_closed(client, admin):
    _set_mode(client, admin[1], "closed")
    r = _register(client)
    assert r.status_code == 403 and r.json()["code"] == "signup_closed"
    assert client.get("/admin/settings/signup", headers=bearer(admin[1])).json() == {"mode": "closed"}


def test_signup_approval(client, db, admin):
    _set_mode(client, admin[1], "approval")
    old = _register(client)
    assert old.status_code == 403 and old.json()["code"] == "pending_approval"
    new = _register(client, email="new2@example.org", client="app2")
    assert new.status_code == 202 and "access_token" not in new.json()
    login = _login(client, "new@example.org", "long enough pw")
    assert login.status_code == 403 and login.json()["code"] == "pending_approval"
    # Wrong password still says only "wrong" — no hint the account exists.
    assert _login(client, "new@example.org", "nope").status_code == 401
    uid = db.query(models.User).filter_by(email="new@example.org").one().id
    assert client.post(f"/admin/users/{uid}/approve", headers=bearer(admin[1])).status_code == 200
    assert _login(client, "new@example.org", "long enough pw").status_code == 200
    users = {u["email"]: u for u in client.get("/admin/users", headers=bearer(admin[1])).json()}
    assert users["new@example.org"]["approved"] and not users["new2@example.org"]["approved"]
    actions = [a.action for a in db.query(models.AuditLog).order_by(models.AuditLog.id)]
    assert actions == ["settings.signup", "user.approve"]


# ---- Turnstile --------------------------------------------------------------------

def test_turnstile_enforced_when_configured(client, monkeypatch, alice):
    monkeypatch.setattr(settings, "turnstile_secret", "ts-secret")
    calls = []
    monkeypatch.setattr("app.turnstile._siteverify",
                        lambda tok, ip: calls.append((tok, ip)) or {"success": tok == "good"})
    assert _register(client).json()["code"] == "turnstile_failed"
    assert _register(client, **{"cf-turnstile-response": "bad"}).status_code == 400
    assert _register(client, **{"cf-turnstile-response": "good"}).status_code == 200
    r = client.post("/auth/reset/request", json={"email": "alice@example.org"})
    assert r.status_code == 400
    r = client.post("/auth/reset/request", json={"email": "alice@example.org"},
                    headers={"CF-Turnstile-Response": "good"})
    assert r.status_code == 202
    assert [t for t, _ in calls] == ["bad", "good", "good"]


def test_turnstile_outage_fails_closed(client, monkeypatch):
    monkeypatch.setattr(settings, "turnstile_secret", "ts-secret")

    def down(tok, ip):
        raise TimeoutError

    monkeypatch.setattr("app.turnstile._siteverify", down)
    assert _register(client, **{"cf-turnstile-response": "x"}).status_code == 400


# ---- mail -------------------------------------------------------------------------

def test_mail_logs_never_contain_codes_or_links(client, caplog, alice):
    with caplog.at_level(logging.DEBUG):
        _register(client)
        client.post("/auth/reset/request", json={"email": "alice@example.org"})
    code = _code("new@example.org")
    assert code not in caplog.text and "token=" not in caplog.text
    assert "new@example.org" not in caplog.text  # recipients are redacted too


def test_resend_backend_posts_and_redacts(monkeypatch, caplog):
    import httpx

    sent = {}

    def fake_post(url, headers, json, timeout):
        sent.update(url=url, headers=headers, json=json)
        return httpx.Response(200, json={"id": "x"})

    monkeypatch.setattr(settings, "resend_api_key", "re_test")
    monkeypatch.setattr(settings, "mail_from", "Sravanam <no-reply@mail.example.org>")
    monkeypatch.setattr(mailer.httpx, "post", fake_post)
    with caplog.at_level(logging.INFO, logger="sravanam.mail"):
        REAL_RESEND("someone@example.org", "s", "code 123456", "<p>123456</p>")
    assert sent["url"] == mailer.RESEND_URL and sent["json"]["to"] == ["someone@example.org"]
    assert sent["headers"]["Authorization"] == "Bearer re_test"
    assert "123456" not in caplog.text and "someone@" not in caplog.text


def test_resend_failure_never_breaks_the_request(client, monkeypatch, alice):
    def boom(*a, **k):
        raise mailer.MailError("resend refused: HTTP 500")

    monkeypatch.setattr(settings, "mail_backend", "resend")
    monkeypatch.setattr(mailer, "_resend", boom)
    assert client.post("/auth/reset/request", json={"email": "alice@example.org"}).status_code == 202
    assert _register(client).status_code == 200


def test_reset_request_without_base_url_sends_nothing_but_answers_the_same(client, monkeypatch, alice):
    monkeypatch.setattr(settings, "public_base_url", "")
    ref = client.post("/auth/reset/request", json={"email": "ghost@example.org"})
    r = client.post("/auth/reset/request", json={"email": "alice@example.org"})
    assert r.status_code == 202 and r.content == ref.content and not mailer.OUTBOX


# ---- App Links ----------------------------------------------------------------------

def test_assetlinks(client, monkeypatch):
    assert client.get("/.well-known/assetlinks.json").status_code == 404
    monkeypatch.setattr(settings, "android_cert_sha256", "aa:bb , CC:DD")
    [stmt] = client.get("/.well-known/assetlinks.json").json()
    assert stmt["target"]["package_name"] == "com.jkpadarthi.sravanam"
    assert stmt["target"]["sha256_cert_fingerprints"] == ["AA:BB", "CC:DD"]


# ---- the old app, end to end with every new flag at today's default ------------------

def test_defaults_match_todays_behaviour():
    assert settings.require_email_verification is False
    assert settings.admin_tunnel_block is False and settings.admin_require_2fa is False
    assert settings.turnstile_secret == "" and settings.enable_docs is False
    assert settings.jwt_expire_minutes == 7 * 24 * 60


def test_old_client_from_a_fresh_ip_full_flow(catalog):
    with TestClient(app, client=(fresh_ip(), 1)) as c:
        reg = c.post("/auth/register", json={"name": "Amma", "email": "amma@example.org", "password": "long enough pw"})
        tok = reg.json()["access_token"]
        item = catalog["items"][0]
        assert c.get(f"/media/{item}/download", headers=bearer(tok)).status_code == 200
        assert c.get("/progress/continue", headers=bearer(tok)).status_code == 200
        assert c.delete("/auth/me", headers=bearer(tok)).status_code == 200


@pytest.mark.parametrize("field", ["refresh_token", "expires_in"])
def test_no_null_new_fields_for_old_clients(client, alice, field):
    assert field not in _login(client).text


def test_reset_request_timing_is_close(client, monkeypatch, alice):
    """Known and unknown addresses both cost two rate-limit round-trips; the
    known one adds one small write. Mail goes out after the response."""
    import statistics
    import time

    monkeypatch.setattr(settings, "rate_limit_enabled", False)

    def median_s(email):
        out = []
        for _ in range(7):
            s = time.perf_counter()
            client.post("/auth/reset/request", json={"email": email})
            out.append(time.perf_counter() - s)
        return statistics.median(out)

    median_s("ghost@example.org")  # warm-up
    known, unknown = median_s("alice@example.org"), median_s("ghost@example.org")
    assert 0.33 < unknown / known < 3.0, (known, unknown)
