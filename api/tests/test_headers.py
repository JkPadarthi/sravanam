import re
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from app.main import app
from app.web_security import csp_hash
from conftest import API, fresh_ip

WEB = API.parent / "web"
COMMON = {
    "x-content-type-options": "nosniff",
    "referrer-policy": "no-referrer",
    "x-frame-options": "DENY",
}
PATHS = ["/health", "/auth/me", "/", "/app", "/privacy", "/delete-account",
         "/catalog/series", "/style.css", "/app.js", "/nope", "/app/release"]


@pytest.mark.parametrize("path", PATHS)
def test_common_headers_everywhere(client, path):
    r = client.get(path)
    for k, v in COMMON.items():
        assert r.headers.get(k) == v, (path, k)
    csp = r.headers["content-security-policy"]
    assert "frame-ancestors 'none'" in csp
    if r.headers.get("content-type", "").startswith("text/html"):
        script = re.search(r"script-src ([^;]+)", csp).group(1)
        assert "'unsafe-inline'" not in script and "'unsafe-eval'" not in script
        assert "object-src 'none'" in csp
    else:
        assert csp.startswith("default-src 'none'")


def test_headers_on_media(client, alice, catalog):
    r = client.get(f"/media/{catalog['items'][0]}/stream", headers={"Authorization": f"Bearer {alice[1]}"})
    assert r.headers["x-content-type-options"] == "nosniff"
    assert r.headers["content-security-policy"].startswith("default-src 'none'")


def test_no_hsts_over_plain_http(client):
    assert "strict-transport-security" not in client.get("/health").headers


def test_hsts_over_tls():
    with TestClient(app, base_url="https://testserver", client=(fresh_ip(), 1)) as c:
        assert c.get("/health").headers["strict-transport-security"].startswith("max-age=31536000")


def test_hsts_via_trusted_proxy_only():
    with TestClient(app, client=("10.99.0.9", 1)) as proxy:
        h = proxy.get("/health", headers={"X-Forwarded-Proto": "https"}).headers
        assert "strict-transport-security" in h
    with TestClient(app, client=(fresh_ip(), 1)) as direct:
        h = direct.get("/health", headers={"X-Forwarded-Proto": "https"}).headers
        assert "strict-transport-security" not in h


def _inline_scripts(html: str) -> list[str]:
    return re.findall(r"<script(?![^>]*\bsrc=)[^>]*>(.*?)</script>", html, re.S)


def test_app_page_csp_allows_exactly_its_inline_scripts(client):
    r = client.get("/app")
    csp = r.headers["content-security-policy"]
    scripts = _inline_scripts(r.text)
    assert len(scripts) == 2
    for s in scripts:
        assert csp_hash(s) in csp


@pytest.mark.parametrize("path", ["/", "/privacy", "/delete-account"])
def test_pages_with_default_csp_have_no_inline_script(client, path):
    html = client.get(path).text
    assert _inline_scripts(html) == []
    assert not re.search(r"\son[a-z]+\s*=", html), "inline event handler would be blocked"


def test_web_client_fits_the_csp():
    """web/ loads nothing cross-origin and never evals, so the CSP cannot break it."""
    html = (WEB / "index.html").read_text()
    for url in re.findall(r'(?:src|href)="([^"]+)"', html):
        assert url.startswith(("/", "#")), url
    js = (WEB / "app.js").read_text()
    assert not re.search(r"\beval\(|new Function\(|setTimeout\(\s*[\"'`]", js)
    assert not re.search(r"https?://", js), "cross-origin URL would need connect-src/img-src"
    assert not re.search(r"\son[a-z]+=\\?[\"']", js), "inline handlers in templates would be blocked"
    css = (WEB / "style.css").read_text()
    assert not re.search(r"@import|url\((?!/|data:)", css)


def test_docs_get_their_own_csp(client):
    csp = client.get("/docs").headers["content-security-policy"]
    assert "https://cdn.jsdelivr.net" in csp and "frame-ancestors 'none'" in csp
