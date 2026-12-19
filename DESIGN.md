# Sravanam — Design Doc

**Status:** Draft v0.1 — original pre-build design. Backend and web client now exist (see `README.md`);
later decisions are recorded in `docs/ARCHITECTURE.md`. **§18 (2026-12-19) is the current plan to
take Sravanam public as a proper app** and supersedes §13–§14 and §17 where they disagree.
**Host:** a Raspberry Pi 4 homelab server (ARM64)
**Working name:** *Sravanam* (శ్రవణం — "the act of attentive listening")

---

## 0. TL;DR

A **free** Flutter app (iOS + Android) for listening to Telugu pravachanam — Chaganti's
Ramayanam, Mahabharatam, and a growing catalogue. The content is freely sourced
(YouTube originals, linked openly). The **₹10/month subscription is a *sustainer pass***:
it funds server maintenance and service availability — it does **not** gate content.
The differentiator is a **"request any book/discourse" loop**: users ask, we add it.

Because we are **not selling the content**, there is **no DRM**. Downloads are clean,
authenticated, app-private MP3s. This removes the single biggest engineering and
app-store-review risk from the project.

---

## 1. Product model

| Element | Decision |
|---|---|
| Content access | **Free.** Anyone can listen without paying. |
| Paywall | **None.** Everything is reachable. |
| ₹10/month | **Sustainer pass** — "server maintenance & availability" framing. Voluntary. |
| Free-source transparency | Users who want the originals get the **YouTube links** we used. Open about it. |
| Signature feature | **Request a book/discourse** → lands in a queue → admin adds → appears in-app. |
| Billing route | **Razorpay autopay** (UPI AutoPay / card e-mandate), not store IAP initially. |
| Hosting | Homelab first; migrate to CDN when traffic grows. |

**Why this is the right model (recorded reasoning):**
- Selling third-party copyrighted sermons = real legal/commercial exposure. A *service*
  sustainer sidesteps that; the content stays freely attributable to its source.
- No content paywall → no DRM → no store-review friction → weeks of work deleted.
- "Request anything" turns a passive library into a living, growing shrine — the reason
  someone comes back and the reason someone tips ₹10.

---

## 2. Users & core loops

**Primary persona:** Telugu-speaking listener, 25–65, mobile-first, often listening
during commute / chores / sleep. Wants uninterrupted, ad-free, offline-capable playback.

**Core loops**
1. **Listen:** open app → browse catalogue → play → resume where left off.
2. **Go offline:** download a discourse → listen without network.
3. **Sustain:** hit the (gentle, non-blocking) sustainer prompt → ₹10/mo autopay.
4. **Request:** "please add X" → we add → notification → they listen.

---

## 3. Architecture

```
        ┌───────────────────────┐
        │   Flutter app         │  iOS + Android (single codebase)
        │  browse/play/offline  │
        └───────────┬───────────┘
                    │ HTTPS (JSON API)  +  signed media URLs
        ┌───────────▼───────────┐
        │  FastAPI  (:8110)     │  auth, catalogue, progress,
        │  + Postgres (:5433)   │  billing webhooks, requests
        └───────────┬───────────┘
                    │
        ┌───────────┴───────────┐
        │  Media store (nginx)  │  read-only MP3 tree  ~/pravachanam + new ingests
        └───────────┬───────────┘
                    │
        ┌───────────▼───────────┐
        │  Razorpay (autopay)   │  ₹10/mo  →  webhooks → subscription state
        └───────────────────────┘
```

**Delivery path today:** app → reverse proxy → homelab `:8110` API and media.
**Delivery path later:** media moves behind a CDN (Cloudflare R2/Bunny) with signed
URLs; API stays on homelab or migrates to a small VPS.

---

## 4. Components

### 4.1 Flutter app
- **State:** Riverpod (or Bloc) — pick one, stay consistent.
- **Audio:** `just_audio` + `audio_service` (background playback, lock-screen controls,
  notification shade) + `audio_session`. This trio is the standard, battle-tested stack.
- **Offline:** `dio` downloader → writes MP3 to **app-private storage**
  (`getApplicationSupportDirectory()`), never a shared/Downloads folder.
- **Local DB:** `drift` (SQLite) for catalogue cache, progress, download index.
- **Screens (v1):** Home/Catalogue → Series → Player → Downloads → Account → Request.
- **No video.** Audio-only keeps it simple and small.

### 4.2 Backend — FastAPI + Postgres
- Python 3.11 (host) inside a slim container.
- SQLAlchemy 2.x + Alembic migrations; Pydantic v2 schemas.
- JWT access + refresh tokens; Argon2 password hashing.
- APScheduler (or systemd timers) for: subscription-state reconciliation, download
  entitlement expiry sweeps, request-queue digests.
- Admin surface for v1 = **CLI + SQL** (no admin UI yet).

### 4.3 Media store
- nginx (alpine) container, read-only bind mount of the MP3 tree.
- Internal-only; the API issues **short-lived signed URLs** (HMAC + expiry) so the
  media port is never publicly scrapable.
- Optional later: HLS segmentation for adaptive/seekable streaming.

### 4.4 Payments — Razorpay autopay
- Razorpay **Subscriptions API**: create a Plan (₹10/month, monthly interval) →
  create a Subscription → hand the app a `subscription_id` → Razorpay Checkout
  completes the mandate (UPI AutoPay or card e-mandate).
- **Webhooks** are the source of truth: `subscription.activated`, `subscription.charged`,
  `subscription.halted`, `subscription.cancelled`, `payment.failed`.
- Verify `X-Razorpay-Signature` = HMAC-SHA256(webhook_body, webhook_secret) **before**
  trusting any payload. Store raw payloads for audit.
- ₹10/mo is small; expect Razorpay's per-transaction fee to eat a chunk — **model the
  net take explicitly** before optimising anything else.

---

## 5. Data model (v1)

```
users(id, name, email, phone, password_hash, created_at, is_admin)
devices(id, user_id, platform, app_version, push_token, last_seen_at)
subscriptions(id, user_id, razorpay_subscription_id, razorpay_plan_id, status,
              current_start, current_end, created_at, updated_at)
payments(id, subscription_id, razorpay_payment_id, amount_paise, status, created_at)
webhook_events(id, event_type, razorpay_event_id, payload_json, received_at)
speakers(id, name, bio, image_url)
series(id, title, speaker_id, category, description, cover_url, sort_order)
items(id, series_id, title, index_no, duration_s, file_path, size_bytes, published_at)
progress(user_id, item_id, position_s, updated_at)          PK(user_id,item_id)
downloads(user_id, item_id, granted_at, expires_at)          audit + entitlement
requests(id, user_id, title, notes, status, created_at, resolved_item_id)
```

`requests.status`: `open → accepted → added | declined`.
`subscriptions.status` mirrors Razorpay: `created|active|charged|halted|cancelled|expired`.

---

## 6. API surface (v1)

```
POST /auth/register            POST /auth/login          POST /auth/refresh
GET  /me

GET  /catalog/series           GET  /catalog/series/{id}
GET  /catalog/items/{id}

GET  /media/{item_id}/stream        -> 302 to short-lived signed media URL
GET  /media/{item_id}/download      -> signed URL (no paywall; audited)

POST /progress                 GET  /progress

POST /billing/subscribe        -> {razorpay_subscription_id, checkout payload}
POST /billing/webhook          -> Razorpay -> us (signature-verified)
GET  /billing/status
POST /billing/cancel

POST /requests                 GET  /requests/mine
# admin
POST /admin/requests/{id}/resolve
POST /admin/ingest/notify
```

---

## 7. Subscription & money flow

1. App shows a **soft, dismissible** sustainer card (never a blocking wall).
2. User taps *Support* → `POST /billing/subscribe` → Razorpay Subscription created.
3. Razorpay Checkout handles the UPI AutoPay / card mandate.
4. Webhooks drive local state; `GET /billing/status` is what the app trusts on launch.
5. Sustainer gets: a thank-you state in Account + (optionally) early access to newly
   added requested items. **No content is ever withheld from non-payers.**

> **Policy note:** because this is a *service/sustainer* pass rather than a
> digital-content gate, external payment (Razorpay) is a far safer store-policy
> lane than selling content would be. Store IAP remains an option if policies tighten.

---

## 8. Content pipeline (how the catalogue fills)

Reuses an existing, proven download-and-verify workflow — this is a solved road:

1. **Acquire:** yt-dlp from the official channel/playlist → bestaudio → MP3.
2. **Verify:** per-file duration vs source playlist (±3 s gate); count ≠ integrity.
3. **Fix:** mono-in-stereo defect scan → dominant-channel conversion → `_mono/`.
4. **Organise:** `Series/` (e.g. `Sampoorna_Ramayanam/`) → `Kanda/` or `Parva/` folders
   where the user's ear-confirmed boundaries are known.
5. **Ingest:** a small `sravanam-ingest` CLI reads the tree, extracts tags/duration
   (ffprobe), and upserts `speakers/series/items` rows. **Idempotent** — safe to re-run.
6. **Publish:** item becomes visible; subscribers who *requested* it get a ping.

---

## 9. Playback & offline downloads

- **Streaming:** signed URL → `just_audio` streams directly. Range requests supported
  (nginx does this natively) so seeking is instant.
- **Offline:** download the same signed URL into app-private storage.
- **Protection posture (deliberately light):**
  - Files live in the **app sandbox** — invisible to file managers and other apps.
  - URLs are **signed + expiring**; no permanent public links exist.
  - Downloads are **audited** and can be revoked server-side on request.
  - **No DRM fortress.** We explicitly accept that a determined user on a rooted device
    can capture audio — *and that's fine*, because the content is freely available
    anyway. Protecting it was never the point.
- **Revocation semantics:** if a sustainer lapses, existing downloads are **not** deleted
  (that would be hostile and pointless). Downloads simply stop refreshing.

---

## 10. Request-a-book loop

```
App: "Request a discourse" (title + speaker + optional link/notes)
  -> POST /requests  -> status=open
Admin: reviews queue  -> accepted -> added (links resolved_item_id) | declined
  -> on 'added': push/notification (or in-app badge) to the requester
```
This is the emotional centre of the product: it makes the library feel *theirs*.

---

## 11. Streaming & delivery

| Stage | Setup |
|---|---|
| **Today (homelab)** | nginx media container and API (`:8110`) on the homelab server; public entry via a reverse proxy (subdomain → homelab). |
| **Growth** | Media → object storage + CDN (signed URLs). API → small VPS or stays home. |
| **Decision trigger** | Move when egress bandwidth or latency degrades the listening experience, or when >N concurrent listeners. Record N when we learn it. |

---

## 12. Deployment on the homelab

- **Compose project:** `compose.yml` (project convention: Compose only,
  never `docker run`).
- **Services:** `api` (FastAPI), `db` (Postgres 16), `media` (nginx), `worker`
  (scheduler) — 4 containers, all ARM-native images.
- **Ports:** API `8110`, Postgres `5433` (localhost only), media `8111`.
- **Secrets:** `.env` next to compose, never committed. Razorpay keys, JWT secret,
  webhook secret, DB password → generated locally, never committed.
- **Backups:** nightly `pg_dump` → rotated; media tree is re-derivable from sources.
- **Observability:** optional Prometheus scrape endpoint.

---

## 13. v1 scope fence (ship this, nothing more)

**IN:**
- Catalogue browse (series → items), audio playback, background/lock-screen controls.
- Resume progress across devices.
- Offline download of an item (app-private).
- Soft sustainer prompt + Razorpay autopay subscription + webhook-driven status.
- Request-a-discourse form + admin CLI to resolve.
- Email/password auth.

**OUT (deliberately deferred):**
- Social features, comments, sharing cards.
- Recommendations / playlists / favourites.
- Web/PWA client, desktop client.
- Admin web UI (CLI + SQL is enough at this scale).
- Multi-speaker analytics, ratings, transcripts, subtitles.
- Store IAP (only if policy forces it).
- HLS adaptive streaming (plain MP3 + range requests is fine at first).

---

## 14. Roadmap after v1

1. Phone-OTP login (Indian users expect it) once SMS costs are justified.
2. Push notifications: "your request was added", new-series alerts.
3. Playlists, favourites, sleep timer, playback speed.
4. HLS + CDN migration.
5. Store IAP alongside Razorpay if policy/practice demands it.
6. Transcripts/search inside audio.

---

## 15. Open questions (need decisions before/during build)

1. **Public hostname** for API + media — which subdomain, and does it route through
   the existing reverse proxy, or a tunnel directly to the homelab server?
2. **Auth method for v1** — email/password (cheap now) vs phone-OTP (expected in India
   but costs per SMS). Chosen: email/password first.
3. **Catalogue source of truth** — is the DB authoritative, or does it mirror a
   filesystem convention and get re-ingested?
4. **Razorpay account status** — KYC/business details needed to enable autopay?
5. **Push provider** — FCM only (Android) vs FCM + APNs (needs Apple Developer account,
   ₹/$ annual).
6. **App store accounts** — Google Play ($25 one-off) + Apple Developer ($99/yr) exist?
   This gates real distribution regardless of billing choice.
7. **Sustainer perks** — does ₹10/mo buy anything at all beyond goodwill? (Suggest:
   a "Supporter" badge + early access to newly added requests.)

---

## 16. Risks & mitigations

| Risk | Severity | Mitigation |
|---|---|---|
| Third-party content rights | **High** | Sustainer (service) framing, not content sales; openly link sources; be ready to remove on request from a rights-holder. |
| Play/Apple policy on external payments | Medium | It's a service/sustainer tier, not digital-content gating; revisit if rejected. |
| Homelab bandwidth/latency | Medium | Signed URLs + CDN migration path pre-designed. |
| ₹10/mo economics | Medium | Model net-of-fees early; it may be a goodwill tier, not a revenue engine — accept that. |
| Private-network-only reachability | Medium | Public entry via a reverse proxy; no reliance on users installing a VPN. |
| Single-point host (one Pi, SD card) | Medium | Nightly DB dumps off-host; media re-derivable; consider SSD. |
| Password/OAuth secrets leakage | High | Secrets in `.env`, never logged; Argon2; signature-verified webhooks. |

---

## 17. Immediate next steps

1. **Review this doc** — approve or change the model, the port map, the v1 fence.
2. Scaffold the project: `compose.yml`, `api/`, `media/`, `.env.example`,
   `README.md`, `docs/`.
3. Stand up Postgres + FastAPI skeleton with `/health` and migrations.
4. Ingest the existing 12 GB pravachanam tree into the catalogue tables.
5. Flutter shell: connect → browse → play. Then offline. Then billing. Then requests.

---

## 18. The plan (2026-12-19) — private, word-of-mouth, built to a flagship standard

**What Sravanam is (owner, 2026-12-19):** a **private** app. Never advertised, never listed in any
store, never public. It spreads only by word of mouth and family. It is still built
to the standard of a product a large company would ship — **this is a matter of prestige** — on two
axes that do not trade against each other:

- **Security at an MNC bar:** measured against OWASP ASVS Level 2 (web/API) and OWASP MASVS
  (mobile), with a written threat model, not vibes.
- **Ease of use so simple a child could use it:** a grandparent goes from install to hearing the
  discourse in three short screens, and never has to sign in again on that phone.

Superseded and rejected: Google Play (decided against 2026-12-19), "family-only shortcuts". Private does **not** mean lower standards; it means a smaller attack surface we can
make very hard.

### 18.1 Verified state on 2026-12-19 (checked, not remembered)

| Area | State | Evidence |
|---|---|---|
| App | v1.8.9 (build 36), sideloaded from `/app` | `mobile/pubspec.yaml`; `api/app/routers/apk.py` |
| Prod process | 2 uvicorn workers, no `--reload`, restart `unless-stopped` | `docker inspect sravanam-api-1` on abhi |
| DB backup | **None.** abhi's nightly `~/backups/<date>/` and the per-app timers cover other apps, not Sravanam's Postgres | `ls ~/backups/2026-12-19`, `systemctl list-timers` |
| Email | Sravanam sends **no** mail. `98487840.xyz` has no MX/SPF/DMARC | `api/` grep; `dig` |
| Rate limiting | None on login/register | `api/app` grep |
| Media auth | Header works; `?token=` query param still accepted | `api/app/deps.py` |
| Release signing | `key.properties`-based release config exists in Gradle; whether a real upload key has been generated is **unconfirmed** (build host unreachable during the check) | `mobile/android/app/build.gradle.kts` |
| Play prerequisites | In-app account deletion, `/delete-account`, `/privacy` all done | `api/app/routers/legal.py` |

### 18.2 Standing decisions and constraints

1. **Self sign-up, for now (owner, 2026-12-19).** A visible "Create account" button; anyone who
   has the app can register. Because sign-up is open, it is hardened like a public one: email
   verification before any listening, Cloudflare Turnstile (free, invisible challenge) on the form,
   per-IP and per-email rate limits, disposable-email domains refused, and an admin switch to turn
   self sign-up off (or to "new accounts wait for approval") instantly if abuse ever appears.
2. **Distribution: self-hosted, private.** The APK is shared by word of mouth; `/app` is not
   advertised or linked anywhere public. In-app updater as
   permanent infrastructure (Phase 3).
3. **Content rights.** Private, unadvertised, word-of-mouth distribution is the posture with the
   least exposure. Still: credit every speaker and link their official channel; keep a removal
   contact; never charge for content.
4. **Android developer verification (external, dated).** Google is extending developer
   verification to apps installed outside Play: four countries from 2026-09-30, globally in 2027,
   **India date not announced** (developer.android.com/developer-verification). Register as a
   verified developer and bind our signing key before it reaches India; re-check quarterly.
5. **Domain.** Now a `98487840.xyz` subdomain; a dedicated domain later. Base URL, reset-link URL and
   updater manifest URL are configuration, never hard-coded; the old host keeps serving the
   manifest + redirects after any move.

### 18.3 Identity: email + password, done properly (DECIDED 2026-12-19)

Owner chose passwords with email reset over a passwordless invite model. The bar for it:

- **Sign-up:** name, email, password → 6-digit code by email → verified → listening. One screen
  per step, Telugu first, show/hide password toggle, no "password rules" puzzle: minimum 8
  characters, checked against known-breached passwords (HIBP k-anonymity range API, nothing but a
  5-char hash prefix leaves the server) — that check replaces composition rules (NIST 800-63B).
- **Storage:** Argon2id (already in use), per-user salt, parameters reviewed yearly.
- **Login:** rate-limited per IP and per account; progressive delay after failures; generic error
  ("email or password is wrong") so accounts cannot be enumerated; new-device login emails a
  notice ("New sign-in on Redmi Note 12 — not you? Tap here").
- **Staying signed in:** login once per phone. 15-minute access token + refresh token stored in
  Android Keystore-backed storage, rotated on every use, **reuse detection** (a replayed refresh
  token revokes that device's session family). Optional hardening: bind the refresh token to a
  Keystore device key so a copied token is useless on another phone.
- **Reset:** "Forgot password" → email link (single-use, hashed at rest, 60 min) → opens the app
  via App Link, web page fallback → new password → **all other sessions revoked**. Identical
  response whether or not the email exists.
- **Account page:** change password (needs current), change email (needs password, re-verifies
  the new address), list of signed-in phones with "sign out", "sign out everywhere", delete account
  (already built).
- **Admin (Bunny):** separate role, TOTP or passkey 2FA mandatory, admin API reachable only over
  the tailnet, every admin action in an append-only audit log; admin can disable an account or
  issue a support reset link.
- **Email:** Resend on a sender subdomain with DKIM + SPF + DMARC; bounce webhook; Telugu/English
  templates. Sign-up codes and reset links are the only mail the app ever sends.

### 18.4 Security baseline (the MNC bar, concretely)

| Layer | Control |
|---|---|
| Threat model | Written STRIDE model in `docs/THREAT_MODEL.md`; reviewed whenever a surface changes |
| Edge | Cloudflare only (no open ports); WAF rules; rate limits on sign-up/login/reset/media; bot fight mode |
| Transport | TLS 1.2+ end to end; HSTS; Android network-security-config: cleartext disabled, user CAs not trusted. *No certificate pinning* to Cloudflare's rotating leaf (it bricks apps); pin nothing or pin a backup set only with a remote kill-switch |
| AuthN | Email-verified accounts, Argon2id, breached-password check, Turnstile on sign-up (§18.3); 15-min access tokens; refresh rotation with reuse detection (a replayed refresh revokes that device's sessions) |
| AuthZ | Every endpoint deny-by-default; object-level checks (user can only read *their* progress); tests that assert 403 for cross-user access |
| Media | Short-lived signed URLs only; no tokens in URLs; no directory listing; per-user rate caps |
| Data at rest | Postgres on encrypted volume; backups encrypted (age) before leaving the host; PII minimised (name + optional email only) |
| On device | Tokens in Android Keystore / EncryptedSharedPreferences; downloads in app-private storage; `allowBackup=false`; screenshots allowed (audio app), no secrets in logs |
| Supply chain | Pinned dependencies; `pip-audit` + `flutter pub outdated`/OSV scan in CI; Renovate/Dependabot; reproducible signed release builds |
| Release integrity | One release key, encrypted, two backups (one off-site); updater verifies sha256 **and** signer before install |
| Secrets | Server `.env` 600, never in git or logs; rotation runbook |
| Monitoring | Uptime + error alerts to Telegram; auth-failure and sign-up-abuse alerts; audit log for admin actions |
| Verification | Automated security tests in CI; a full security review (hermes-security scan) before the app is shared beyond the current 4, and after each phase |
| Recovery | Rehearsed DB restore; documented "phone lost", "key compromised", "server lost" runbooks |

### 18.5 Ease-of-use bar ("a child could use it")

Design rules every screen must pass:
- **One obvious action per screen.** Home is a single large **"Continue listening"** card with the
  cover and one play button; the library is one tap away, never in the way.
- **No typing** after first sign-in. No search needed to resume, no settings needed.
- **Telugu first**, English optional; large type by default (scales to 200 %); 48 dp+ touch
  targets; high contrast; icons always paired with words.
- **Nothing scary:** every error is one sentence in plain Telugu with one button ("Try again",
  "Ask Bunny"). Offline is a normal state, not an error — downloaded chapters just play.
- **Auto-everything:** resumes exactly where you stopped (across phones), auto-downloads the next
  chapter on Wi-Fi, updates itself (Phase 3), remembers speed and sleep timer.
- **Lock-screen and headset controls** work; a phone call pauses and resumes.
- **Usability test, not opinion:** before each release, two family members over 60 complete
  three tasks (start listening, resume after a day, find a new series) unaided; any hesitation is a
  bug.

### 18.6 Phases (each ends with done-criteria; nothing starts before its phase)

**Phase 1 — Foundations.** Encrypted nightly DB backups + off-host copy + one rehearsed restore;
rate limits; remove `?token=` media path (signed URLs); alerts; threat model written.
*Done:* restore proven; 429s under test; no token in any logged URL; THREAT_MODEL.md reviewed.

**Phase 2 — Identity (§18.3).** Mail setup; email-verified sign-up with Turnstile + breached-password
check; rotating refresh tokens with reuse detection; reset by link; account page (devices, sign out
everywhere, change email/password); admin 2FA + tailnet-only admin + audit log; sign-up kill-switch.
Existing 4 accounts are marked verified (never locked out).
*Done:* a replayed refresh token kills the session family; a reset signs out every other phone;
cross-user tests all 403; enumeration tests show identical responses; real mails pass DMARC.

**Phase 3 — Releases + updater.** Permanent release key (backed up twice), CI-signed builds,
manifest with sha256/min_supported/staged %, in-app updater verifying hash + signer, rollback
rehearsed. Download page in Telugu explaining the "unknown app" prompt.
*Done:* tagged commit reaches a test phone unattended; tampered APK refused; rollback rehearsed.

**Phase 4 — Experience.** Rebuild Home around "Continue listening"; Telugu-first copy; 200 % font
pass; friendly error/offline states; auto-download next chapter; self-hosted crash reporting.
*Done:* the over-60 usability test passes three tasks unaided.

**Phase 5 — Verification, then share.** Full security review against §18.4 (ASVS L2 / MASVS
checklist), fix every High; runbooks written; then the app is shared by word of mouth.

### 18.7 Explicitly rejected (do not reintroduce)
- Store listings, advertising, public links to the app.
- Long-lived or non-rotating tokens; tokens in URLs; password composition rules instead of a
  breached-password check; account-revealing error messages.
- Debug-signed builds; a signing key without an off-site backup; an updater that skips
  hash or signer checks.
- Certificate pinning to Cloudflare's rotating leaf certificate.
- An unbacked-up production database.
- Any screen that needs instructions to use.
