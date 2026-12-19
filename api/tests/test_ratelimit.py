import os
import subprocess
import sys

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import text

from app import ratelimit
from app.config import settings
from app.db import engine
from app.main import app
from conftest import API, PASSWORD, fresh_ip

T0 = 1_800_000_000.0 + 5  # 5 s into a window: no test straddles a boundary


@pytest.fixture(autouse=True)
def frozen_clock(monkeypatch):
    monkeypatch.setattr(ratelimit.time, "time", lambda: T0)


def _login(c, email, password="wrong", headers=None):
    return c.post("/auth/login", json={"email": email, "password": password}, headers=headers or {})


def test_login_per_ip_and_email(client, alice):
    for _ in range(settings.rl_login_ip_email):
        assert _login(client, "alice@example.org").status_code == 401
    r = _login(client, "alice@example.org", PASSWORD)  # even the right password
    assert r.status_code == 429
    assert 1 <= int(r.headers["retry-after"]) <= settings.rl_login_ip_email_window_s
    # Same IP, another address: its own bucket.
    assert _login(client, "bob@example.org").status_code == 401
    # Same address from another IP: not locked out by the attacker.
    with TestClient(app, client=(fresh_ip(), 1)) as other:
        assert _login(other, "alice@example.org", PASSWORD).status_code == 200


def test_login_429_does_not_reveal_whether_account_exists(client, alice):
    for email in ("alice@example.org", "ghost@example.org"):
        for _ in range(settings.rl_login_ip_email):
            _login(client, email)
    a, g = _login(client, "alice@example.org"), _login(client, "ghost@example.org")
    assert a.status_code == g.status_code == 429 and a.content == g.content


def test_login_per_ip(client):
    for n in range(settings.rl_login_ip):
        assert _login(client, f"user{n}@example.org").status_code == 401
    assert _login(client, "fresh@example.org").status_code == 429


def test_register_per_ip(client):
    for n in range(settings.rl_register_ip):
        r = client.post("/auth/register", json={"name": "n", "email": f"r{n}@example.org",
                                                "password": "long enough pw"})
        assert r.status_code == 200
    r = client.post("/auth/register", json={"name": "n", "email": "r9@example.org",
                                            "password": "long enough pw"})
    assert r.status_code == 429
    assert 1 <= int(r.headers["retry-after"]) <= settings.rl_register_ip_window_s


def test_window_rolls_over(client, monkeypatch):
    for _ in range(settings.rl_login_ip_email):
        _login(client, "x@example.org")
    assert _login(client, "x@example.org").status_code == 429
    monkeypatch.setattr(ratelimit.time, "time", lambda: T0 + settings.rl_login_ip_email_window_s)
    assert _login(client, "x@example.org").status_code == 401


def test_cf_connecting_ip_trusted_only_from_proxy():
    """Through the trusted proxy each real client has its own bucket; a direct
    client cannot pick a new IP per attempt by sending the header itself."""
    with TestClient(app, client=("10.99.0.7", 1)) as proxy:  # in TRUSTED_PROXIES
        for n in range(settings.rl_login_ip_email + 1):
            r = _login(proxy, "a@example.org", headers={"CF-Connecting-IP": f"192.0.2.{n + 1}"})
            assert r.status_code == 401
    with TestClient(app, client=(fresh_ip(), 1)) as direct:
        codes = [
            _login(direct, "a@example.org", headers={"CF-Connecting-IP": f"192.0.2.{n + 50}"}).status_code
            for n in range(settings.rl_login_ip_email + 1)
        ]
        assert codes[-1] == 429


def test_trusted_proxy_with_bogus_header_falls_back_to_peer():
    with TestClient(app, client=("10.99.0.8", 1)) as proxy:
        codes = [
            _login(proxy, "b@example.org", headers={"CF-Connecting-IP": "not-an-ip"}).status_code
            for _ in range(settings.rl_login_ip_email + 1)
        ]
    assert codes[-1] == 429


def test_counters_live_in_postgres_without_plaintext(client):
    _login(client, "secret.person@example.org")
    with engine.connect() as c:
        keys = [k for (k,) in c.execute(text("SELECT key FROM rate_limits"))]
    assert len(keys) == 2
    assert not any("@" in k or client.app and "203.0." in k for k in keys)


def test_limit_is_shared_across_processes():
    """Two uvicorn workers are two processes: a count made in one is seen by the other."""
    code = (
        "from app.ratelimit import hit\n"
        "for _ in range(3): hit('xproc', 'same-client', 3, 10**9)\n"
    )
    subprocess.run([sys.executable, "-c", code], cwd=API, env=os.environ.copy(), check=True)
    with pytest.raises(Exception) as e:
        ratelimit.hit("xproc", "same-client", 3, 10**9)
    assert getattr(e.value, "status_code", None) == 429


def test_can_be_disabled(client, monkeypatch):
    monkeypatch.setattr(settings, "rate_limit_enabled", False)
    for _ in range(settings.rl_login_ip_email + 2):
        assert _login(client, "z@example.org").status_code == 401
