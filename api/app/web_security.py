"""Two small ASGI middlewares: who the client really is, and the security headers.

uvicorn runs with `--no-proxy-headers`, so `scope["client"]` is the socket peer.
`TrustedProxyMiddleware` replaces it with `CF-Connecting-IP` (and the scheme with
`X-Forwarded-Proto`) **only** when that peer is a configured trusted proxy;
otherwise a client could pick its own IP and walk past every rate limit.
"""

import hashlib
import base64
import ipaddress

from app.config import settings

_NETS = [ipaddress.ip_network(n, strict=False) for n in settings.trusted_proxies]


def _trusted(host: str | None) -> bool:
    try:
        ip = ipaddress.ip_address(host or "")
    except ValueError:
        return False
    return any(ip in n for n in _NETS)


def _header(scope, name: bytes) -> str | None:
    for k, v in scope.get("headers", []):
        if k == name:
            return v.decode("latin-1").strip()
    return None


class TrustedProxyMiddleware:
    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] in ("http", "websocket"):
            peer = scope.get("client")
            if peer and _trusted(peer[0]):
                raw = _header(scope, b"cf-connecting-ip")
                real = raw
                try:
                    ipaddress.ip_address(real or "")
                except ValueError:
                    real = None
                proto = (_header(scope, b"x-forwarded-proto") or "").lower()
                if raw is not None or proto in ("http", "https"):
                    scope = dict(scope)
                    # Came in through the Cloudflare tunnel (the header is set by
                    # Cloudflare and only believed from a trusted peer). Used by
                    # ADMIN_TUNNEL_BLOCK.
                    if raw is not None:
                        scope["sravanam.via_tunnel"] = True
                    if real:
                        scope["client"] = (real, 0)
                    if proto in ("http", "https"):
                        scope["scheme"] = proto if scope["type"] == "http" else (
                            "wss" if proto == "https" else "ws"
                        )
        await self.app(scope, receive, send)


def csp_hash(script: str) -> str:
    """`'sha256-…'` source for one inline <script> body."""
    digest = hashlib.sha256(script.encode("utf-8")).digest()
    return "'sha256-" + base64.b64encode(digest).decode() + "'"


def web_csp(*script_hashes: str) -> str:
    """The CSP for our own HTML. The web player loads only same-origin assets, and
    its only inline code is `style="…"` attributes (cover colours, progress bars),
    hence `style-src 'unsafe-inline'` and nothing inline for scripts."""
    scripts = " ".join(("'self'", *script_hashes))
    return (
        "default-src 'self'; "
        f"script-src {scripts}; "
        "style-src 'self' 'unsafe-inline'; "
        "img-src 'self' data: blob:; "
        "media-src 'self' blob:; "
        "font-src 'self'; "
        "connect-src 'self'; "
        "object-src 'none'; "
        "base-uri 'none'; "
        "form-action 'self'; "
        "frame-ancestors 'none'"
    )


# JSON, audio, images: nothing in them should ever run or be framed.
API_CSP = "default-src 'none'; frame-ancestors 'none'"
# Swagger / ReDoc pull their bundles from jsdelivr and bootstrap with inline script.
DOCS_CSP = (
    "default-src 'self'; "
    "script-src 'self' 'unsafe-inline' https://cdn.jsdelivr.net; "
    "style-src 'self' 'unsafe-inline' https://cdn.jsdelivr.net https://fonts.googleapis.com; "
    "font-src 'self' https://fonts.gstatic.com; "
    "img-src 'self' data: https://fastapi.tiangolo.com https://cdn.redoc.ly; "
    "worker-src 'self' blob:; "
    "object-src 'none'; base-uri 'none'; frame-ancestors 'none'"
)
_DOCS_PREFIXES = ("/docs", "/redoc")

_STATIC = [
    (b"x-content-type-options", b"nosniff"),
    (b"referrer-policy", b"no-referrer"),
    (b"x-frame-options", b"DENY"),
    (b"cross-origin-opener-policy", b"same-origin"),
    (b"permissions-policy", b"camera=(), microphone=(), geolocation=(), payment=()"),
]


class SecurityHeadersMiddleware:
    """Adds the headers to every HTTP response; a route that already set its own
    Content-Security-Policy (e.g. /app, with its inline-script hash) keeps it."""

    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            return await self.app(scope, receive, send)
        https = scope.get("scheme") == "https"
        path = scope.get("path", "")

        async def send_with_headers(message):
            if message["type"] == "http.response.start":
                headers = list(message.get("headers", []))
                present = {k.lower() for k, _ in headers}
                for k, v in _STATIC:
                    if k not in present:
                        headers.append((k, v))
                if b"content-security-policy" not in present:
                    ctype = next((v for k, v in headers if k.lower() == b"content-type"), b"")
                    if path.startswith(_DOCS_PREFIXES):
                        csp = DOCS_CSP
                    elif ctype.startswith(b"text/html"):
                        csp = web_csp()
                    else:
                        csp = API_CSP
                    headers.append((b"content-security-policy", csp.encode()))
                if https and b"strict-transport-security" not in present:
                    headers.append(
                        (b"strict-transport-security", f"max-age={settings.hsts_max_age}".encode())
                    )
                message = {**message, "headers": headers}
            await send(message)

        await self.app(scope, receive, send_with_headers)
