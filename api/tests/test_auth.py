import statistics
import time

from app import models
from conftest import PASSWORD, bearer


def _register(client, email="new@example.org", password="long enough pw", name="New"):
    return client.post("/auth/register", json={"name": name, "email": email, "password": password})


def test_register_returns_token_and_user(client):
    r = _register(client, email="New@Example.org")
    assert r.status_code == 200
    body = r.json()
    assert body["user"]["email"] == "new@example.org"
    assert body["user"]["is_admin"] is False
    me = client.get("/auth/me", headers=bearer(body["access_token"]))
    assert me.status_code == 200 and me.json()["email"] == "new@example.org"


def test_register_cannot_make_admin(client):
    r = client.post("/auth/register", json={"name": "x", "email": "x@example.org",
                                            "password": "long enough pw", "is_admin": True})
    assert r.status_code == 200 and r.json()["user"]["is_admin"] is False


def test_register_duplicate_and_validation(client):
    assert _register(client).status_code == 200
    assert _register(client, email="NEW@example.org").status_code == 400
    assert _register(client, email="short@example.org", password="short").status_code == 422
    assert _register(client, email="not-an-email").status_code == 422


def test_register_blank_name(client):
    assert _register(client, name="   ").status_code == 400


def test_login_ok(client, alice):
    r = client.post("/auth/login", json={"email": "ALICE@example.org", "password": PASSWORD})
    assert r.status_code == 200
    assert r.json()["user"]["id"] == alice[0].id


def test_login_failure_is_identical_for_unknown_email_and_wrong_password(client, alice):
    wrong = client.post("/auth/login", json={"email": "alice@example.org", "password": "nope"})
    unknown = client.post("/auth/login", json={"email": "ghost@example.org", "password": "nope"})
    assert wrong.status_code == unknown.status_code == 401
    assert wrong.content == unknown.content
    assert wrong.headers.get("www-authenticate") == unknown.headers.get("www-authenticate")


def test_login_failure_timing_is_close(client, alice):
    """Unknown email runs a dummy Argon2 verify, so it is not visibly faster than a
    wrong password (without it the unknown path is ~100x faster)."""

    def median_s(email: str) -> float:
        out = []
        for i in range(4):
            s = time.perf_counter()
            client.post("/auth/login", json={"email": email, "password": f"wrong{i}"})
            out.append(time.perf_counter() - s)
        return statistics.median(out)

    known, unknown = median_s("alice@example.org"), median_s("ghost@example.org")
    assert 0.5 < unknown / known < 2.0, (known, unknown)


def test_me_requires_token(client):
    assert client.get("/auth/me").status_code == 401


def test_delete_account_removes_everything(client, db, alice, bob, catalog):
    a, atok = alice
    b, btok = bob
    item = catalog["items"][0]
    for tok in (atok, btok):
        assert client.put(f"/progress/{item}", json={"position_s": 100}, headers=bearer(tok)).status_code == 200
        assert client.post("/requests", json={"title": "Gita"}, headers=bearer(tok)).status_code == 200
        assert client.get(f"/media/{item}/download", headers=bearer(tok)).status_code == 200

    r = client.delete("/auth/me", headers=bearer(atok))
    assert r.status_code == 200 and r.json()["deleted_user_id"] == a.id

    db.expire_all()
    assert db.get(models.User, a.id) is None
    for m in (models.Progress, models.Download, models.Request):
        assert db.query(m).filter(m.user_id == a.id).count() == 0
        assert db.query(m).filter(m.user_id == b.id).count() == 1  # bob untouched
    # the old token is dead
    assert client.get("/auth/me", headers=bearer(atok)).status_code == 401
    assert client.get("/auth/me", headers=bearer(btok)).status_code == 200
