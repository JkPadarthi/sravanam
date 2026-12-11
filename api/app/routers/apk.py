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
from datetime import datetime
from html import escape
from pathlib import Path

from fastapi import APIRouter, HTTPException
from fastapi.responses import FileResponse, HTMLResponse, JSONResponse

from app.config import settings

router = APIRouter(tags=["app"])

APK_NAME = "sravanam.apk"
# The macOS app ships as a zip of the .app bundle; `ditto` on the Mac preserves
# the bundle's structure and code signature, which `zip` from the CLI does not
# always manage.
MAC_ZIP = "sravanam-mac.zip"


def _dir() -> Path:
    return Path(settings.apk_dir)


def _pretty_date(raw: str | None) -> str:
    """`2026-12-11T16:48:32+05:30` → `11 Dec 2026`; anything odd falls back to
    the date half, so a mangled manifest never breaks the page."""
    if not raw:
        return ""
    try:
        d = datetime.fromisoformat(raw)
        return f"{d.day} {d:%b %Y}"  # portable: %-d is glibc-only
    except (ValueError, TypeError):
        return raw[:10]


def _artifact(path: Path, manifest: Path) -> dict | None:
    """Metadata for one published build, or `None` when it is not there.

    Both the APK and the macOS zip go through this: whatever the platform, a
    missing binary must cost a download button, never the page, never a 500.
    """
    if not path.is_file():
        return None

    info: dict = {
        "version": "",
        "size_bytes": path.stat().st_size,
        "built_at": "",
        "notes": "",
        "sha256": "",
    }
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


def apk_info() -> dict | None:
    return _artifact(_dir() / APK_NAME, _dir() / "apk.json")


def mac_info() -> dict | None:
    return _artifact(_dir() / MAC_ZIP, _dir() / "mac.json")


@router.api_route("/app/release", methods=["GET", "HEAD"])
def app_release():
    """Public: what the download page needs, without listing the directory."""
    return JSONResponse(apk_info() or {"available": False})


_PAGE_STYLE = """
/* Only the scaffolding this page needs; everything else — fonts, colours,
   .card, .btn, .page-title, .brand, .eyebrow — comes from /style.css so this
   page cannot drift away from the rest of the site. */
.wrap { max-width: 720px; margin: 0 auto; padding: 40px 20px 64px; }
.wrap .brand { margin-bottom: 34px; text-decoration: none; }
.wrap .page-title { margin: 0 0 4px; }
.lede { color: var(--ink-2); font-size: 16.5px; line-height: 1.5; margin: 12px 0 28px; max-width: 52ch; }
.card + .card { margin-top: 18px; }
.head { display: flex; align-items: center; gap: 14px; }
.mark { display: inline-grid; place-items: center; width: 52px; height: 52px; border-radius: 14px;
        background: var(--accent); color: var(--accent-ink); font-family: var(--te);
        font-size: 22px; font-weight: 400; flex-shrink: 0; }
.name { font-family: var(--display); font-weight: 700; font-stretch: 85%; font-size: 20px; line-height: 1.2; }
.meta { color: var(--ink-3); font-size: 13px; font-variant-numeric: tabular-nums; margin-top: 2px; }
.notes { color: var(--ink-2); font-size: 14.5px; margin: 16px 0 0; }
.card .btn { margin-top: 20px; text-decoration: none; }
.card .eyebrow { margin: 26px 0 10px; padding-top: 22px; border-top: 1px solid var(--line); }
.hash { color: var(--ink-3); font-size: 12px; margin: 12px 0 0; overflow-wrap: anywhere; }
.hash code { display: inline-block; background: var(--surface-2); border: 1px solid var(--line);
             padding: 3px 7px; border-radius: 8px; font-size: 11.5px; word-break: break-all; line-height: 1.5; }
.steps { margin: 0; padding-left: 20px; color: var(--ink-2); font-size: 14.5px; line-height: 1.6; }
.steps li { margin-bottom: 6px; }
.empty { color: var(--ink-3); text-align: center; padding: 26px 0; }
"""

_STEPS = (
    "Tap <b>Download APK</b>. Chrome may warn about this type of file — choose "
    "&ldquo;Download anyway&rdquo;.",
    "Open the file. When Android asks, allow <b>Install unknown apps</b> for your browser.",
    "Open Sravanam and sign in with the account you use on the web.",
)

_MAC_STEPS = (
    "Download the zip and double-click it — you get <b>Sravanam.app</b>.",
    "Drag it to <b>Applications</b>. The first time, <b>right-click &rarr; Open</b>: "
    "the app is signed ad-hoc, not notarised by a paid Apple developer account, so "
    "macOS warns the first launch.",
    "Open Sravanam and sign in with the account you use on the web.",
)


@router.api_route("/app/mac/release", methods=["GET", "HEAD"])
def mac_release():
    """Public: what the macOS card needs. Absent build reads as unavailable."""
    return JSONResponse(mac_info() or {"available": False})


@router.api_route("/app/download/mac", methods=["GET", "HEAD"])
def download_mac():
    """The macOS app as a zip of the .app bundle.

    Not notarised — it is ad-hoc signed, so macOS will ask the listener to
    right-click → Open the first time. The page says so rather than pretending.
    """
    zipped = _dir() / MAC_ZIP
    if not zipped.is_file():
        raise HTTPException(404, "no macOS build published yet")

    version = (mac_info() or {}).get("version") or ""
    return FileResponse(
        zipped,
        media_type="application/zip",
        filename=f"sravanam-mac-v{version}.zip" if version else "sravanam-mac.zip",
    )


@router.get("/app", response_class=HTMLResponse)
def app_page():
    """The download page, rendered by the server.

    Not an SPA route on purpose: the point of this page is the person who has
    never signed in, so it cannot live behind the sign-in wall.
    """
    def card_for(info: dict | None, kind: str) -> str:
        """One download card; `kind` is "android" or "mac". Same shape for both."""
        if not (info and info.get("version")):
            what = "APK" if kind == "android" else "macOS app"
            return (
                f'<div class="empty">No build published yet — the {what} appears '
                "here after the next release.</div>"
            )
        built = _pretty_date(info.get("built_at"))
        label = "Download APK" if kind == "android" else "Download for Mac"
        href = "/app/download" if kind == "android" else "/app/download/mac"
        require = "" if kind == "android" else "macOS 13+ · Apple silicon &amp; Intel"
        platform = "Android" if kind == "android" else "macOS"
        # One line each: version, built date, and the platform floor for macOS.
        # Joined into one line, "Apple silicon & Intel" wrapped mid-phrase at 390 px.
        metas = "".join(
            f'<div class="meta">{line}</div>'
            for line in (
                f"Version {escape(info['version'])} · {info['size_mb']} MB",
                escape(built) if built else "",
                require,
            )
            if line
        )
        steps = _STEPS if kind == "android" else _MAC_STEPS
        return f"""
      <div class="head">
        <span class="mark" aria-hidden="true">శ్ర</span>
        <span>
          <div class="name">Sravanam for {platform}</div>
          {metas}
        </span>
      </div>
      {('<p class="notes">' + escape(info['notes']) + '</p>') if info.get('notes') else ''}
      <a class="btn btn-primary" href="{href}" download>&#11015; {label}</a>
      {('<p class="hash">SHA-256 <code>' + escape(info['sha256']) + '</code></p>')
       if info.get('sha256') else ''}
      <h2 class="eyebrow">How to install</h2>
      <ol class="steps">{''.join(f'<li>{s}</li>' for s in steps)}</ol>"""

    html = f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Sravanam — get the app</title>
<link rel="stylesheet" href="/style.css?v=7">
<style>{_PAGE_STYLE}</style>
<script>
  /* Same stored preference the web player uses, applied before first paint so
     this page does not flash dark at someone who chose the light theme. */
  try {{
    var t = JSON.parse(localStorage.getItem("sravanam_theme") || "null");
    if (t === "light" || t === "dark") document.documentElement.dataset.theme = t;
  }} catch (e) {{}}
</script>
</head>
<body><main class="wrap">
<a class="brand brand-lg" href="/"><span class="brand-mark">శ్ర</span><span>Sravanam</span></a>
<h1 class="page-title">Get the app</h1>
<p class="lede">The same library on your phone and your Mac — and the way to listen
where the signal isn't. Downloaded episodes play offline on Android.</p>
<section class="card">{card_for(apk_info(), "android")}</section>
<section class="card">{card_for(mac_info(), "mac")}</section>
<p class="fineprint">Free, no ads, no tracking. &nbsp;·&nbsp; <a href="/">Open the web player</a></p>
</main></body></html>"""
    return HTMLResponse(html)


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