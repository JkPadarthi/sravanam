"""Legal pages required by Google Play: a privacy policy and a public route that
explains account deletion (the actual deletion happens in the app via
`DELETE /auth/me`).

Served by the API itself so the URLs live on the same host the app talks to.
"""

from fastapi import APIRouter
from fastapi.responses import HTMLResponse

router = APIRouter(tags=["legal"])

CONTACT_EMAIL = "padarthi133@gmail.com"

_STYLE = """
:root{--spruce:#0f1a16;--ink:#e8e6df;--muted:#9aa79f;--saffron:#f4b33d;}
*{box-sizing:border-box}
body{margin:0;background:var(--spruce);color:var(--ink);
  font:16px/1.65 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}
main{max-width:44rem;margin:0 auto;padding:3.5rem 1.25rem 6rem}
h1{font-size:1.9rem;line-height:1.2;margin:0 0 .35rem}
h2{font-size:1.05rem;letter-spacing:.02em;margin:2.4rem 0 .5rem;color:var(--saffron)}
p,li{color:var(--ink)}
.sub{color:var(--muted);margin:0 0 2.5rem}
a{color:var(--saffron)}
code{background:#00000038;padding:.1rem .35rem;border-radius:.3rem;font-size:.9em}
footer{margin-top:3.5rem;padding-top:1.25rem;border-top:1px solid #ffffff1f;
  color:var(--muted);font-size:.9rem}
"""

_PRIVACY = f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Sravanam — Privacy Policy</title><style>{_STYLE}</style></head>
<body><main>
<h1>Privacy Policy</h1>
<p class="sub">Sravanam · Telugu pravachanam, free for everyone. Last updated 28 November 2026.</p>

<p>Sravanam is an audio listening app for Telugu pravachanam. This page says exactly
what the service stores, why, and how to have it removed.</p>

<h2>What we store</h2>
<ul>
  <li><strong>Account:</strong> your name, email address and a password hash. Passwords
  are hashed with Argon2 and are never stored or transmitted in readable form.</li>
  <li><strong>Listening positions:</strong> for each chapter you start, the position in
  seconds and whether you finished it. This is what makes “continue where you stopped”
  work across devices.</li>
  <li><strong>Download records:</strong> which chapters your account has downloaded, so
  the library stays consistent.</li>
  <li><strong>Requests:</strong> the title and note you send when you ask for a discourse
  that is not in the library yet.</li>
</ul>

<h2>What we do not do</h2>
<ul>
  <li>No advertising, and no advertising identifiers.</li>
  <li>No analytics or tracking SDKs inside the app.</li>
  <li>No selling, renting or sharing of personal data with third parties.</li>
  <li>No access to your contacts, photos, location, microphone or camera.</li>
</ul>

<h2>Who processes data</h2>
<p>The service runs on a self-hosted server; the account database and listening
positions live there. Traffic passes through Cloudflare as a CDN, which necessarily
sees the IP address of each request. Audio files are served from the same server. No
other processor receives your data.</p>

<h2>How long we keep it</h2>
<p>Until you delete your account. There is no separate archive and no backup of
individual accounts beyond the server's routine database backup, which is replaced on
each backup cycle.</p>

<h2>Your choices</h2>
<ul>
  <li><strong>Delete your account:</strong> in the app, <em>Settings → Delete account</em>.
  See <a href="/delete-account">/delete-account</a> for details.</li>
  <li><strong>Forget one chapter:</strong> long-press the chapter in the app, or use the
  player's reset option — this deletes that single listening position.</li>
  <li><strong>Ask us anything:</strong> <a href="mailto:{CONTACT_EMAIL}">{CONTACT_EMAIL}</a>.</li>
</ul>

<h2>Children</h2>
<p>Sravanam is not directed at children under 13, and accounts are not knowingly
created for them.</p>

<h2>Changes</h2>
<p>If this policy changes, the date above changes with it. Material changes will be
noted in the app's release notes.</p>

<footer>Sravanam is free, ad-free, and has no sustainer tier that changes what you can
listen to.</footer>
</main></body></html>
"""

_DELETE = f"""<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Sravanam — Delete your account</title><style>{_STYLE}</style></head>
<body><main>
<h1>Delete your account</h1>
<p class="sub">Sravanam · this page describes what is deleted and how.</p>

<h2>In the app</h2>
<ol>
  <li>Open <strong>Sravanam</strong> and sign in.</li>
  <li>Go to <strong>Settings</strong>.</li>
  <li>Tap <strong>Delete account</strong> and confirm.</li>
</ol>
<p>The deletion happens immediately: the server removes the account row and everything
that points at it. You are signed out on the device.</p>

<h2>If you cannot sign in</h2>
<p>Email <a href="mailto:{CONTACT_EMAIL}">{CONTACT_EMAIL}</a> from the address you
registered with, and the account will be deleted within seven days.</p>

<h2>What is deleted</h2>
<ul>
  <li>Your name, email address and password hash.</li>
  <li>Every listening position and every “finished” flag.</li>
  <li>Download records and your requests for new discourses.</li>
  <li>Any billing or subscription rows linked to the account (the service is free, so
  in practice these are empty).</li>
</ul>

<h2>What is not deleted</h2>
<p>Nothing that identifies you. Downloads already saved to your phone are files on your
own device — uninstalling the app or clearing its storage removes them, and the server
keeps no record of them after deletion. Aggregated, non-identifying operational logs
(request counts and errors) may be retained briefly for reliability.</p>

<footer>Questions: <a href="mailto:{CONTACT_EMAIL}">{CONTACT_EMAIL}</a> ·
<a href="/privacy">Privacy policy</a></footer>
</main></body></html>
"""


@router.get("/privacy", response_class=HTMLResponse, include_in_schema=False)
def privacy() -> str:
    return _PRIVACY


@router.get("/delete-account", response_class=HTMLResponse, include_in_schema=False)
def delete_account_page() -> str:
    return _DELETE
