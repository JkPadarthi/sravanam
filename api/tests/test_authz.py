"""Deny by default: every route is classified, and every protected one says 401
without a token, 403 for the wrong role, and never shows one user another's data."""

import pytest
from fastapi.routing import APIRoute

from app import models
from conftest import all_routes, bearer

PUBLIC = {
    ("GET", "/health"), ("GET", "/"),
    ("POST", "/auth/register"), ("POST", "/auth/login"), ("POST", "/auth/refresh"),
    ("POST", "/auth/verify/request"), ("POST", "/auth/verify/confirm"),
    ("POST", "/auth/reset/request"), ("POST", "/auth/reset/confirm"),
    ("GET", "/reset"), ("GET", "/reset.js"), ("GET", "/.well-known/assetlinks.json"),
    ("GET", "/catalog/series"), ("GET", "/catalog/series/{series_id}"),
    ("GET", "/catalog/books"), ("GET", "/catalog/books/{book_id}"),
    ("GET", "/catalog/items/{item_id}"),
    ("GET", "/catalog/series/{series_id}/cover"), ("GET", "/catalog/books/{book_id}/cover"),
    ("GET", "/privacy"), ("GET", "/delete-account"),
    ("GET", "/app"), ("GET", "/app/release"), ("HEAD", "/app/release"),
    ("GET", "/app/mac/release"), ("HEAD", "/app/mac/release"),
    ("GET", "/app/download"), ("HEAD", "/app/download"),
    ("GET", "/app/download/mac"), ("HEAD", "/app/download/mac"),
}
USER = {
    ("GET", "/auth/me"): None, ("DELETE", "/auth/me"): None,
    ("PATCH", "/auth/me"): {"lang": "te"},
    ("GET", "/auth/sessions"): None, ("DELETE", "/auth/sessions/{session_id}"): None,
    ("POST", "/auth/logout-all"): None,
    # Bearer = a legacy 7-day token; swaps it for an app2 session (tests/test_upgrade.py).
    ("POST", "/auth/upgrade"): {"device_name": "x"},
    ("POST", "/auth/password"): {"current": "x", "new": "long enough pw 2"},
    ("POST", "/auth/email"): {"password": "x", "new_email": "n@example.org"},
    ("GET", "/progress"): None, ("GET", "/progress/continue"): None,
    ("PUT", "/progress/{item_id}"): {"position_s": 1},
    ("DELETE", "/progress/{item_id}"): None,
    ("POST", "/requests"): {"title": "x"}, ("GET", "/requests/mine"): None,
    ("GET", "/media/{item_id}/url"): None,
}
# Bearer *or* a per-item signature from /media/{id}/url.
MEDIA = {("GET", "/media/{item_id}/stream"): None, ("GET", "/media/{item_id}/download"): None}
ADMIN = {
    ("GET", "/admin/summary"): None, ("GET", "/admin/requests"): None,
    ("PATCH", "/admin/requests/{rid}"): {"status": "accepted"},
    ("POST", "/admin/ingest"): None,
    ("GET", "/admin/users"): None, ("POST", "/admin/users/{uid}/approve"): None,
    ("GET", "/admin/settings/signup"): None, ("PUT", "/admin/settings/signup"): {"mode": "open"},
    ("POST", "/admin/2fa/setup"): None, ("POST", "/admin/2fa/enable"): {"code": "000000"},
    ("POST", "/admin/2fa/step-up"): {"code": "000000"},
}
PROTECTED = {**USER, **MEDIA, **ADMIN}


def _routes() -> set[tuple[str, str]]:
    return {(m, pre + r.path) for pre, r in all_routes() if isinstance(r, APIRoute) for m in r.methods}


def _url(path: str) -> str:
    return (path.replace("{item_id}", "1").replace("{rid}", "1").replace("{uid}", "1")
            .replace("{session_id}", "0" * 32))


def test_every_route_is_classified():
    """A new endpoint fails here until someone decides who may call it."""
    assert _routes() == PUBLIC | set(PROTECTED)


@pytest.mark.parametrize("method,path", sorted(PROTECTED))
def test_no_token_is_401(client, catalog, method, path):
    r = client.request(method, _url(path), json=PROTECTED[(method, path)])
    assert r.status_code == 401, r.text


@pytest.mark.parametrize("method,path", sorted(PROTECTED))
@pytest.mark.parametrize("auth", ["Bearer garbage", "Basic YWxpY2U6eA==", "Bearer ", "garbage"])
def test_bad_auth_header_is_401(client, catalog, method, path, auth):
    r = client.request(method, _url(path), json=PROTECTED[(method, path)],
                       headers={"Authorization": auth})
    assert r.status_code == 401


@pytest.mark.parametrize("method,path", sorted(ADMIN))
def test_admin_endpoints_403_for_user(client, alice, method, path):
    r = client.request(method, _url(path), json=ADMIN[(method, path)], headers=bearer(alice[1]))
    assert r.status_code == 403


def test_admin_endpoints_work_for_admin(client, admin, alice, catalog):
    _, tok = admin
    client.post("/requests", json={"title": "Gita"}, headers=bearer(alice[1]))
    assert client.get("/admin/summary", headers=bearer(tok)).json()["open_requests"] == 1
    [req] = client.get("/admin/requests", headers=bearer(tok)).json()
    assert req["requester"] == "alice@example.org"
    r = client.patch(f"/admin/requests/{req['id']}", json={"status": "added"}, headers=bearer(tok))
    assert r.status_code == 200 and r.json()["status"] == "added"


# ---- cross-user ---------------------------------------------------------------

def test_progress_is_per_user(client, db, alice, bob, catalog):
    a, atok = alice
    b, btok = bob
    i1 = catalog["items"][0]
    client.put(f"/progress/{i1}", json={"position_s": 900}, headers=bearer(atok))

    assert client.get("/progress", headers=bearer(btok)).json() == []
    assert client.get("/progress/continue", headers=bearer(btok)).json() == []
    # Bob writing and clearing the same item touches only his own row.
    client.put(f"/progress/{i1}", json={"position_s": 5}, headers=bearer(btok))
    client.delete(f"/progress/{i1}", headers=bearer(btok))
    db.expire_all()
    assert db.get(models.Progress, (a.id, i1)).position_s == 900
    assert db.get(models.Progress, (b.id, i1)) is None
    assert client.get("/progress", headers=bearer(atok)).json()[0]["position_s"] == 900


def test_requests_are_per_user(client, alice, bob):
    _, atok = alice
    _, btok = bob
    client.post("/requests", json={"title": "Alice's secret wish"}, headers=bearer(atok))
    assert client.get("/requests/mine", headers=bearer(btok)).json() == []
    assert len(client.get("/requests/mine", headers=bearer(atok)).json()) == 1
    # Bob cannot read everyone's via the admin list, nor change Alice's.
    assert client.get("/admin/requests", headers=bearer(btok)).status_code == 403
    assert client.patch("/admin/requests/1", json={"status": "declined"},
                        headers=bearer(btok)).status_code == 403


def test_downloads_are_booked_to_the_caller_only(client, db, alice, bob, catalog):
    a, atok = alice
    b, _ = bob
    item = catalog["items"][0]
    client.get(f"/media/{item}/download", headers=bearer(atok))
    url = client.get(f"/media/{item}/url", headers=bearer(atok)).json()["download"]
    client.get(url)
    assert db.query(models.Download).filter_by(user_id=a.id).count() == 2
    assert db.query(models.Download).filter_by(user_id=b.id).count() == 0


def test_account_endpoints_only_ever_act_on_the_caller(client, db, alice, bob):
    a, atok = alice
    b, btok = bob
    assert client.get("/auth/me", headers=bearer(btok)).json()["id"] == b.id
    client.delete("/auth/me", headers=bearer(btok))
    db.expire_all()
    assert db.get(models.User, a.id) is not None
    assert db.get(models.User, b.id) is None
