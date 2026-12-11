"""Serving the Android APK from the site itself.

A Telegram file was the only way to get the app, and that is not a download
page — a listener who hears about Sravanam on the web has nowhere to go. The
binary also must not be committed to git: 19 MB per version is a tax on
history forever. So the APK lives in a host directory, mounted read-only at
`/data/apk`, and `apk.json` sits beside it describing the build.

`apk.json` is written by `scripts/publish-apk.py`:

    {"version": "1.8.0", "size_bytes": 19852182, "sha256": "...",
     "built_at": "2026-12-11T16:40:00+05:30", "notes": "..."}

Nothing here needs auth: the point is that a stranger can install the app.
"""

from __future__ import annotations

import json
from pathlib import Path

from fastapi import APIRouter, HTTPException
from fastapi.responses import FileResponse, JSONResponse, RedirectResponse

from app.config import settings

router = APIRouter(tags=["app"])

APK_NAME = "sravanam.apk"


def _dir() -> Path:
    return Path(settings.apk_dir)


def apk_info() -> dict | None:
    """Metadata for the download card, or `None` when nothing is published.

    Every caller treats a missing build as "no card". A missing or corrupt
    binary must cost the download button, never the page and never a 500.
    """
    apk = _dir() / APK_NAME
    if not apk.is_file():
        return None

    info: dict = {
        "version": "",
        "size_bytes": apk.stat().st_size,
        "built_at": "",
        "notes": "",
        "sha256": "",
    }
    manifest = _dir() / "apk.json"
    if manifest.is_file():
        try:
            info.update(
                {k: v for k, v in json.loads(manifest.read_text()).items() if k in info}
            )
        except (OSError, ValueError):
            pass  # a broken manifest costs the notes, never the binary

    info["available"] = True
    info["size_mb"] = round(info["size_bytes"] / (1024 * 1024), 1)
    return info


@router.api_route("/app/release", methods=["GET", "HEAD"])
def app_release():
    """Public: what the download page needs, without listing the directory."""
    return JSONResponse(apk_info() or {"available": False})


@router.get("/app")
def app_page():
    """A shareable, path-shaped URL for the page (the page itself is the SPA)."""
    return RedirectResponse("/#/app")


@router.api_route("/app/download", methods=["GET", "HEAD"])
def download_apk():
    """The APK itself.

    `application/vnd.android.package-archive` plus a filename in
    Content-Disposition is what makes Android's browser offer "Install" rather
    than saving an unnamed blob — the step where sideloading usually fails.
    """
    apk = _dir() / APK_NAME
    if not apk.is_file():
        raise HTTPException(404, "no build published yet")

    version = (apk_info() or {}).get("version") or ""
    return FileResponse(
        apk,
        media_type="application/vnd.android.package-archive",
        filename=f"sravanam-v{version}.apk" if version else "sravanam.apk",
    )
