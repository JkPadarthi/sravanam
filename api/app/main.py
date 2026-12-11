from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles

from app import models  # noqa: F401
from app.config import settings
from app.routers import (
    admin,
    apk,
    auth,
    catalog,
    legal,
    media,
    progress,
    request as requests_router,
)

app = FastAPI(title=settings.app_name, version="0.2.0")

if settings.cors_origins:
    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins,
        allow_methods=["*"],
        allow_headers=["Authorization", "Content-Type"],
    )


@app.get("/health")
def health():
    return {"status": "ok", "app": settings.app_name}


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

# Browser web player (single-page app) served from the same port.
# Mounted LAST so /auth, /catalog, /media, /docs etc. keep winning.
app.mount("/", StaticFiles(directory=settings.web_root, html=True), name="web")
