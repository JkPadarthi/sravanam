"""Pages reached from mailed links, and the App Links statement.

`/reset` is the web fallback for the reset link (the app takes it via App Links
once ANDROID_CERT_SHA256 is set). The token travels in the URL *fragment*
(`/reset#token=…`), which browsers never send to a server, so it cannot land in
Cloudflare or access logs. `?token=` also works for hand-typed links but is not
what we mail.

No inline script: the page loads `/reset.js`, so the default web CSP
(`script-src 'self'`) holds.
"""

import json

from fastapi import APIRouter, HTTPException, Request
from fastapi.responses import HTMLResponse, Response

from app.config import settings
from app.identity import client_ip
from app.ratelimit import hit

router = APIRouter(tags=["links"])

_NO_STORE = {"Cache-Control": "no-store"}

_RESET_HTML = """<!doctype html>
<html lang="te"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="referrer" content="no-referrer">
<title>శ్రవణం — కొత్త పాస్‌వర్డ్ · New password</title>
<style>
body{margin:0;background:#0f1a16;color:#e8e6df;font:18px/1.6 system-ui,sans-serif}
main{max-width:26rem;margin:0 auto;padding:3rem 1.25rem}
h1{font-size:1.6rem;margin:0 0 .25rem}.en{color:#9aa79f;font-size:.95rem;margin:0 0 1.5rem}
label{display:block;margin:1rem 0 .35rem}
input[type=password],input[type=text]{width:100%;box-sizing:border-box;font-size:1.1rem;
  padding:.8rem;border-radius:.6rem;border:1px solid #ffffff40;background:#00000040;color:inherit}
.show{display:flex;gap:.5rem;align-items:center;margin:.6rem 0 0;font-size:1rem}
button{margin-top:1.5rem;width:100%;min-height:3.25rem;font-size:1.15rem;font-weight:600;
  border:0;border-radius:.6rem;background:#f4b33d;color:#0f1a16}
#msg{margin-top:1.25rem;min-height:2rem}
</style></head>
<body><main>
<h1>కొత్త పాస్‌వర్డ్</h1>
<p class="en">Choose a new password</p>
<form id="f" autocomplete="on">
<label for="pw">కొత్త పాస్‌వర్డ్ (కనీసం 8 అక్షరాలు) · New password (8+ characters)</label>
<input id="pw" name="new-password" type="password" autocomplete="new-password" minlength="8" maxlength="128" required>
<label class="show"><input id="show" type="checkbox"> చూపించు · Show</label>
<button type="submit">పాస్‌వర్డ్ మార్చు · Save</button>
</form>
<p id="msg" role="status"></p>
</main><script src="/reset.js"></script></body></html>
"""

_RESET_JS = r"""(function () {
  "use strict";
  var params = new URLSearchParams(location.hash.slice(1));
  var token = params.get("token") || new URLSearchParams(location.search).get("token") || "";
  // Out of the address bar and history as soon as it is read.
  if (location.hash || location.search) history.replaceState(null, "", location.pathname);
  var f = document.getElementById("f"), pw = document.getElementById("pw"),
      show = document.getElementById("show"), msg = document.getElementById("msg");
  var TEXT = {
    ok: "పాస్‌వర్డ్ మారింది. ఇప్పుడు యాప్‌లో కొత్త పాస్‌వర్డ్‌తో సైన్ ఇన్ చేయండి. · Done — sign in with your new password.",
    invalid_token: "ఈ లింక్ గడువు ముగిసింది లేదా ఇప్పటికే వాడారు. కొత్త లింక్ అడగండి. · This link has expired or was used.",
    password_breached: "ఈ పాస్‌వర్డ్ వేరే చోట లీక్ అయింది. వేరేది ఎంచుకోండి. · This password appeared in a breach; choose another.",
    password_too_short: "కనీసం 8 అక్షరాలు వాడండి. · Use at least 8 characters.",
    password_too_long: "128 అక్షరాల కంటే తక్కువ వాడండి. · Use at most 128 characters.",
    error: "ఏదో తప్పు జరిగింది. మళ్ళీ ప్రయత్నించండి. · Something went wrong. Please try again."
  };
  if (!token) { msg.textContent = TEXT.invalid_token; f.hidden = true; return; }
  show.addEventListener("change", function () { pw.type = show.checked ? "text" : "password"; });
  f.addEventListener("submit", function (e) {
    e.preventDefault();
    msg.textContent = "…";
    fetch("/auth/reset/confirm", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ token: token, new_password: pw.value })
    }).then(function (r) {
      return r.json().catch(function () { return {}; }).then(function (j) {
        if (r.ok) { msg.textContent = TEXT.ok; f.hidden = true; return; }
        msg.textContent = TEXT[j.code] || TEXT.error;
      });
    }).catch(function () { msg.textContent = TEXT.error; });
  });
})();
"""


def _page_limit(request: Request) -> None:
    hit("page:ip", client_ip(request), settings.rl_page_ip, settings.rl_page_ip_window_s)


@router.get("/reset", response_class=HTMLResponse, include_in_schema=False)
def reset_page(request: Request) -> HTMLResponse:
    _page_limit(request)
    return HTMLResponse(_RESET_HTML, headers=_NO_STORE)


@router.get("/reset.js", include_in_schema=False)
def reset_js(request: Request) -> Response:
    _page_limit(request)
    return Response(_RESET_JS, media_type="text/javascript; charset=utf-8", headers=_NO_STORE)


@router.get("/.well-known/assetlinks.json", include_in_schema=False)
def assetlinks() -> Response:
    """Digital Asset Links for Android App Links. 404 until a signing-cert
    fingerprint is configured. Not rate-limited: Google's verifier fetches it."""
    prints = [p.strip().upper() for p in settings.android_cert_sha256.split(",") if p.strip()]
    if not prints:
        raise HTTPException(404, "Not Found")
    body = [{
        "relation": ["delegate_permission/common.handle_all_urls"],
        "target": {"namespace": "android_app", "package_name": settings.android_package,
                   "sha256_cert_fingerprints": prints},
    }]
    return Response(json.dumps(body), media_type="application/json",
                    headers={"Cache-Control": "public, max-age=3600"})
