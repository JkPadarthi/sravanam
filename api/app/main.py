import re
from pathlib import Path

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import HTMLResponse
from fastapi.staticfiles import StaticFiles

from app import models  # noqa: F401
from app.config import settings
from app.errors import ApiError, api_error_handler
from app.routers import (
    admin,
    apk,
    auth,
    catalog,
    legal,
    links,
    media,
    progress,
    request as requests_router,
)
from app.web_security import SecurityHeadersMiddleware, TrustedProxyMiddleware

# The API map is not published unless asked for (ENABLE_DOCS=true): it is a free
# reconnaissance aid and none of our clients read it.
_docs = settings.enable_docs
app = FastAPI(
    title=settings.app_name,
    version="0.3.0",
    docs_url="/docs" if _docs else None,
    redoc_url="/redoc" if _docs else None,
    openapi_url="/openapi.json" if _docs else None,
)
app.add_exception_handler(ApiError, api_error_handler)

if settings.cors_origins:
    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins,
        allow_methods=["*"],
        allow_headers=["Authorization", "Content-Type"],
    )

# Added last = runs first: the real client IP / scheme is settled before the
# security headers (HSTS needs the scheme) and before any route sees the request.
app.add_middleware(SecurityHeadersMiddleware)
app.add_middleware(TrustedProxyMiddleware)


@app.get("/health")
def health():
    return {"status": "ok", "app": settings.app_name}


_WEB_ROOT = Path(settings.web_root)


@app.get("/", response_class=HTMLResponse, include_in_schema=False)
def index() -> HTMLResponse:
    """The web client, with its asset stamp derived from the assets themselves.

    `index.html` links `/app.js?v=N` and `/style.css?v=N`, and those files are
    served with `Cache-Control: max-age=14400`. The token used to be edited by
    hand, so forgetting it left every open client — browsers and the Mac app
    alike — running the previous build for four hours after a change that was
    already live.

    Stamping with the newest mtime means a deploy cannot ship stale UI.
    """
    html = (_WEB_ROOT / "index.html").read_text(encoding="utf-8")
    assets = (
        "app.js",
        "style.css",
        "favicon-32.png",
        "apple-touch-icon.png",
        "icon-192.png",
        "icon-512.png",
    )
    stamp = int(max((_WEB_ROOT / n).stat().st_mtime for n in assets if (_WEB_ROOT / n).is_file()))
    return HTMLResponse(re.sub(r"\?v=\d+", f"?v={stamp}", html))


app.include_router(auth.router)
app.include_router(catalog.router)
app.include_router(media.router)
app.include_router(progress.router)
app.include_router(requests_router.router)
app.include_router(admin.router)
# Play Store requires a reachable privacy policy and an account-deletion route.
app.include_router(legal.router)
# The APK itself, so installing never depends on a Telegram link.
app.include_router(apk.router)
# Reset-link landing page and the App Links statement.
app.include_router(links.router)

# Browser web player (single-page app) served from the same port.
# Mounted LAST so /auth, /catalog, /media, /docs etc. keep winning.
app.mount("/", StaticFiles(directory=settings.web_root, html=True), name="web")
