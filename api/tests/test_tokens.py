import base64
import json
from datetime import datetime, timedelta, timezone

import jwt
import pytest
from fastapi.routing import APIRoute
from pydantic import ValidationError

from app.config import Settings, settings
from app.main import app
from app.security import create_access_token
from conftest import all_routes, bearer
from test_authz import PROTECTED, _url

SECRET = settings.jwt_secret


def _b64(d: dict) -> str:
    return base64.urlsafe_b64encode(json.dumps(d).encode()).rstrip(b"=").decode()


def _exp(minutes=10):
    return datetime.now(timezone.utc) + timedelta(minutes=minutes)


def _me(client, token):
    return client.get("/auth/me", headers=bearer(token)).status_code


def test_real_token_has_iat_and_exp(client, alice):
    u, tok = alice
    claims = jwt.decode(tok, SECRET, algorithms=["HS256"])
    assert claims["sub"] == str(u.id)
    assert claims["exp"] - claims["iat"] == settings.jwt_expire_minutes * 60
    assert jwt.get_unverified_header(tok)["alg"] == "HS256"
    assert _me(client, tok) == 200


def test_alg_none_rejected(client, alice):
    u, _ = alice
    payload = {"sub": str(u.id), "exp": int(_exp().timestamp())}
    for alg in ("none", "None", "NONE"):
        forged = f"{_b64({'alg': alg, 'typ': 'JWT'})}.{_b64(payload)}."
        assert _me(client, forged) == 401, alg


@pytest.mark.parametrize("alg", ["HS384", "HS512"])
def test_other_algs_rejected(client, alice, alg):
    u, _ = alice
    tok = jwt.encode({"sub": str(u.id), "exp": _exp()}, SECRET, algorithm=alg)
    assert _me(client, tok) == 401


def test_wrong_key_and_tampered_payload_rejected(client, alice, bob):
    u, tok = alice
    b, _ = bob
    assert _me(client, jwt.encode({"sub": str(u.id), "exp": _exp()}, "y" * 50, algorithm="HS256")) == 401
    head, _, sig = tok.split(".")
    evil = f"{head}.{_b64({'sub': str(b.id), 'exp': int(_exp().timestamp())})}.{sig}"
    assert _me(client, evil) == 401


def test_exp_required_and_enforced(client, alice):
    u, _ = alice
    assert _me(client, jwt.encode({"sub": str(u.id)}, SECRET, algorithm="HS256")) == 401
    assert _me(client, jwt.encode({"sub": str(u.id), "exp": _exp(-1)}, SECRET, algorithm="HS256")) == 401


def test_sub_required_and_sane(client, alice):
    assert _me(client, jwt.encode({"exp": _exp()}, SECRET, algorithm="HS256")) == 401
    assert _me(client, jwt.encode({"sub": "abc", "exp": _exp()}, SECRET, algorithm="HS256")) == 401
    assert _me(client, jwt.encode({"sub": "99999", "exp": _exp()}, SECRET, algorithm="HS256")) == 401


def test_legacy_token_without_iat_still_works(client, alice):
    """Tokens minted before `iat` existed must not sign every phone out on deploy."""
    u, _ = alice
    assert _me(client, jwt.encode({"sub": str(u.id), "exp": _exp()}, SECRET, algorithm="HS256")) == 200


@pytest.mark.parametrize("alg", ["none", "RS256", "ES256", ""])
def test_config_refuses_non_hmac_alg(alg):
    with pytest.raises(ValidationError):
        Settings(jwt_secret="z" * 40, jwt_algorithm=alg)


# ---- token-in-URL guard -------------------------------------------------------

def test_no_route_declares_a_token_query_param():
    spec = app.openapi()
    for path, ops in spec["paths"].items():
        for op in ops.values():
            for p in op.get("parameters", []):
                if p["in"] == "query":
                    assert not any(w in p["name"].lower() for w in ("token", "jwt", "auth", "bearer")), (path, p)


@pytest.mark.parametrize("method,path", sorted(PROTECTED))
def test_jwt_in_query_string_is_never_accepted(client, alice, catalog, method, path):
    _, tok = alice
    for name in ("token", "access_token", "jwt", "auth", "authorization", "bearer"):
        r = client.request(method, _url(path), params={name: tok}, json=PROTECTED[(method, path)])
        assert r.status_code == 401, (name, r.status_code)


def test_all_routes_are_api_routes_or_docs():
    others = {getattr(r, "path", None) for _, r in all_routes() if not isinstance(r, APIRoute)}
    assert others <= {"/openapi.json", "/docs", "/docs/oauth2-redirect", "/redoc", ""}, others
