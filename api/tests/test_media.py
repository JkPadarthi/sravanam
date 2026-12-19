import time
from urllib.parse import parse_qs, urlsplit

import pytest

from app import models, security
from app.config import settings
from conftest import bearer


def _signed(client, tok, item):
    r = client.get(f"/media/{item}/url", headers=bearer(tok))
    assert r.status_code == 200
    body = r.json()
    q = {k: v[0] for k, v in parse_qs(urlsplit(body["stream"]).query).items()}
    return body, q


def test_stream_with_bearer(client, alice, catalog):
    _, tok = alice
    r = client.get(f"/media/{catalog['items'][0]}/stream", headers=bearer(tok))
    assert r.status_code == 200 and r.headers["content-type"] == "audio/mpeg"
    assert r.content.startswith(b"ID3")


def test_range_request(client, alice, catalog):
    _, tok = alice
    r = client.get(f"/media/{catalog['items'][0]}/stream", headers={**bearer(tok), "Range": "bytes=0-9"})
    assert r.status_code == 206 and len(r.content) == 10


def test_signed_url_valid(client, alice, catalog):
    _, tok = alice
    item = catalog["items"][0]
    body, q = _signed(client, tok, item)
    assert "token" not in body["stream"] and tok not in body["stream"]  # no JWT in the URL
    assert set(q) == {"uid", "exp", "sig"}
    assert client.get(body["stream"]).status_code == 200
    assert client.get(body["download"]).status_code == 200


def test_signed_url_ttl_follows_config(client, alice, catalog, monkeypatch):
    _, tok = alice
    monkeypatch.setattr(settings, "media_url_ttl_minutes", 7)
    before = int(time.time())
    body, q = _signed(client, tok, catalog["items"][0])
    assert body["expires_in"] == 7 * 60
    assert before + 7 * 60 <= int(q["exp"]) <= int(time.time()) + 7 * 60


def test_signed_url_expires(client, alice, catalog, monkeypatch):
    _, tok = alice
    body, q = _signed(client, tok, catalog["items"][0])
    assert client.get(body["stream"]).status_code == 200
    real = time.time
    monkeypatch.setattr(security.time, "time", lambda: real() + settings.media_url_ttl_minutes * 60 + 1)
    r = client.get(body["stream"])
    assert r.status_code == 401


def test_signed_url_tampered(client, alice, bob, catalog):
    _, tok = alice
    item = catalog["items"][0]
    _, q = _signed(client, tok, item)
    bad_sig = q["sig"][:-1] + ("0" if q["sig"][-1] != "0" else "1")
    cases = [
        dict(q, sig=bad_sig),
        dict(q, exp=str(int(q["exp"]) + 3600)),  # extend the lifetime
        dict(q, sig=""),
        {"uid": q["uid"], "exp": q["exp"]},
    ]
    for params in cases:
        assert client.get(f"/media/{item}/stream", params=params).status_code == 401, params


def test_signed_url_for_another_item(client, alice, catalog):
    _, tok = alice
    i1, i2 = catalog["items"]
    _, q = _signed(client, tok, i1)
    assert client.get(f"/media/{i2}/stream", params=q).status_code == 401
    assert client.get(f"/media/{i2}/download", params=q).status_code == 401


def test_signed_url_for_another_user(client, db, alice, bob, catalog):
    """Alice's signature cannot be replayed as Bob, so a download can't be booked to him."""
    a, atok = alice
    b, _ = bob
    item = catalog["items"][0]
    _, q = _signed(client, atok, item)
    assert client.get(f"/media/{item}/download", params=dict(q, uid=str(b.id))).status_code == 401
    assert db.query(models.Download).filter_by(user_id=b.id).count() == 0


def test_signed_url_dead_after_account_deletion(client, alice, catalog):
    _, tok = alice
    body, _ = _signed(client, tok, catalog["items"][0])
    client.delete("/auth/me", headers=bearer(tok))
    assert client.get(body["stream"]).status_code == 401


def test_download_records_grant_for_caller(client, db, alice, catalog):
    a, tok = alice
    item = catalog["items"][0]
    r = client.get(f"/media/{item}/download", headers=bearer(tok))
    assert r.status_code == 200 and "attachment" in r.headers["content-disposition"]
    assert db.query(models.Download).filter_by(user_id=a.id, item_id=item).count() == 1


def test_media_requires_auth_and_item(client, alice, catalog):
    _, tok = alice
    item = catalog["items"][0]
    for path in (f"/media/{item}/stream", f"/media/{item}/download", f"/media/{item}/url"):
        assert client.get(path).status_code == 401
    assert client.get("/media/999/url", headers=bearer(tok)).status_code == 404
    assert client.get("/media/999/stream", headers=bearer(tok)).status_code == 404


@pytest.mark.parametrize("evil", ["../../etc/passwd", "/etc/passwd"])
def test_media_path_cannot_escape_root(client, db, alice, catalog, evil):
    _, tok = alice
    it = db.get(models.Item, catalog["items"][0])
    it.file_path = evil
    db.commit()
    assert client.get(f"/media/{it.id}/stream", headers=bearer(tok)).status_code == 400
