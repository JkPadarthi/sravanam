# Sravanam — Architecture Options

**Status:** proposed, for review before any code is deleted
**Date:** 2026-11-27
**Companion to:** `DESIGN.md` (product decisions — unchanged by this document)

This document compares four architectures for shipping Sravanam **free, to everyone**:
what exists today, what was being considered, a strict improvement, and the state of the
art for zero-cost media apps in 2026.

---

## Decision (2026-11-27): **A — keep the homelab serving, no CDN**

Chosen by the owner. Rationale, measured rather than assumed:

| Evidence | Value |
|---|---|
| Homelab upload, measured (8 MB × 2) | **50.3 Mbps** |
| Concurrent listeners at 94 kbps (60% utilisation) | **~320** |
| Concurrent listeners before the pipe is full | ~535 |
| Load on the Pi at 300 concurrent | 3.5 MB/s, ~54 chunk reads/sec — negligible |
| Connection FUP | **1.5 TB/month = 36,312 listening hours** |
| FUP at 1,210 listeners × 1 h/day | exhausted |
| FUP at a realistic peak (80 concurrent × 6 evening hours) | 40% used |

**Findings that killed the objections:**

- The earlier 9.5 Mbps figment was wrong; the real uplink is 50 Mbps. The ceiling is
  several hundred listeners, not one hundred.
- CPU is not the binding constraint at speech bitrates. Python `FileResponse` carries
  300 streams for less than one core's worth of work.
- FUP only binds under pathological load: 300 concurrent *24/7* exhausts 1.5 TB in 5 days,
  100 concurrent 24/7 in 15 days. Realistic evening-peak usage sits near 40%.

**Standing conditions if this decision is ever revisited:** R2 (Options B–D) remains a
half-day migration, because the catalogue is already correct and `storage_key` is an
additive column. Trigger to revisit: sustained concurrency above ~200 in tunnel analytics,
or an ISP complaint/FUP change.

**Also decided: a native app, not a PWA.** Flutter (Android first; iOS buildable on the
a Mac). This *strengthens* A — native players send `Authorization` headers, so the
`?token=` media workaround disappears by construction, and background playback and offline
downloads behave properly. The web client stays as the shareable link for people who will
not install anything.

---

## 0. Facts this document is built on

Measured from the live deployment on 2026-11-27:

| Metric | Value |
|---|---|
| Series | 24 |
| Items (discourses) | 324 |
| Speakers | 1 |
| Users | 3 |
| Listening time | 277.7 hours |
| Media size | 11.75 GB |
| Average bitrate | 94 kbps (speech; 1 GB ≈ 23.6 listening hours) |
| Media root | `$MEDIA_DIR` → `/media` (read-only bind) |
| API | FastAPI 0.141.1 / Starlette 1.6.0 on `:8110`, uvicorn with `--reload` |
| DB | PostgreSQL 16 on `127.0.0.1:5433` |
| Media delivery | `FileResponse`, JWT required, token passed as `?token=` query param |
| Range requests | supported (Starlette `FileResponse` ≥ 0.36) — seeking works |

Two consequences worth stating plainly:

1. **Every audio byte travels through Python, then through the Pi's uplink.** There is no
   cache, no CDN, no nginx. One `uvicorn` worker per listener is the ceiling.
2. **The library is small and cheap.** 277.7 hours of speech at 94 kbps means the entire
   catalogue fits in a free object-storage tier. Bandwidth, not storage, is the only real cost.

### Verified pricing (checked 2026-11-27)

| Service | Free allowance | Then | Egress |
|---|---|---|---|
| Cloudflare R2 | 10 GB-month | $0.015/GB-month | **$0** at any volume |
| Cloudflare Workers | 100,000 req/day | $5/mo plan | $0 |
| Cloudflare D1 | 5M rows read/day, 100k rows written/day, 5 GB | included in paid | $0 |
| Cloudflare Workers KV | 100k reads/day, **1k writes/day**, 1 GB | paid plan | $0 |
| Firebase Hosting | 360 MB/day transfer (Spark) | $0.15/GiB cached | billed |
| Firebase Storage (`firebasestorage.app`) | 5 GB-month, 100 GB/mo download *(us-central1/us-west1/us-east1 only)* | ~$0.12/GB | billed |
| Firebase Auth | 50k MAU (email/social) | — | SMS OTP is Blaze-only, billed per SMS |
| Supabase | 500 MB DB, **5 GB bandwidth/mo**, 2 projects | $25/mo Pro | **pauses after 7 days idle** |

Note on Cloudflare's terms: the old §2.8 restriction on serving non-HTML content has been
**removed**, and serving large media through the CDN is explicitly permitted when the content
is hosted on a Cloudflare service (R2, Stream, Images). Serving audio yourself from a
tunnelled homelab origin is the pattern that was historically discouraged; serving it from R2
is the pattern Cloudflare now names as correct.

---

## A. Present — "The Homelab Temple"

```
                      ┌──────────────────────────────┐
   listener ──HTTPS──►│ Cloudflare tunnel            │
                      └──────────────┬───────────────┘
                                     ▼
                      ┌──────────────────────────────┐
                      │ reverse proxy (:443)         │
                      └──────────────┬───────────────┘
                                     ▼
        ┌────────────────────────────────────────────────┐
        │ Pi :8110     FastAPI (uvicorn --reload)        │
        │   ├─ StaticFiles  → web/  (583 LOC vanilla JS) │
        │   ├─ /auth/*      → JWT + Argon2              │
        │   ├─ /catalog/*   → SQLAlchemy                │
        │   ├─ /media/{id}/stream → FileResponse        │
        │   │        └── /media  (11.75 GB, ro bind)    │
        │   ├─ /progress/*                              │
        │   └─ /requests  /admin/*                      │
        └───────────────┬────────────────────────────────┘
                        ▼
              ┌──────────────────────┐
              │ PostgreSQL 16 :5433  │
              └──────────────────────┘
```

**Cost:** ₹0 (ignoring electricity).
**Serves audio:** the Pi.
**Ceiling:** ~320 concurrent listeners at 60% of the measured 50 Mbps uplink (~535 at saturation); one CPU core
saturating sooner than that if many range requests land together.
**Fails when:** home internet drops, the Pi reboots, uvicorn dies, or a link gets shared widely.
**Strengths:** real data model (Speaker → Series → Item), per-user cross-device progress,
request queue, admin ingest, migrations. This is a *working product*, not a demo.

**Specific weaknesses to fix regardless of which option wins:**

- ~~`--reload` is a development flag running in a production compose file.~~ Fixed: the image
  runs uvicorn without `--reload` and with the source baked in.
- ~~The JWT is passed as a `?token=` query parameter.~~ Fixed: media uses short-lived per-item
  HMAC signatures from `/media/{id}/url`; the JWT stays in the `Authorization` header.
- ~~No cache headers anywhere.~~ Fixed: media responses send `Cache-Control: private, max-age=86400`.
- ~~The README documents `/api/...` routes that do not exist.~~ Fixed.
- ~~Single worker.~~ Fixed: `--workers 2`.

---

## B. The option under consideration — "Split the bytes off"

Keep the API, move the audio out of the request path.

```
   listener ──► Cloudflare edge ──┬──► cdn.sravanam.tld  ──► R2 bucket (audio, immutable)
                                  │
                                  └──► api.sravanam.tld  ──► Pi :8110  (catalogue, auth,
                                                              progress, requests)
```

`Item` gains `storage_key`; the API returns a plain HTTPS URL for each item instead of
proxying bytes. Auth stays for catalogue and progress; **audio URLs are public** (they are,
after all, free for all). Progress, requests and admin are unchanged.

**Cost:** $0.03/month storage, $0 egress.
**Serves audio:** Cloudflare's edge, from R2. Never the Pi.
**Ceiling:** effectively unlimited for audio; the Pi now only answers JSON.
**Fails when:** the Pi/home internet is down → the app cannot even list series.
**Migration effort:** ~1 day. Upload 11.75 GB with `rclone`, add `storage_key`, change one
`<audio src>` in `web/app.js`, swap `FileResponse` for a URL in the API.

This is the highest value-per-hour change available. It removes the only resource that
actually runs out (uplink) and deletes an entire class of bug (Python in the data path).

---

## C. Better than present — "Edge reads, homelab writes"

B, plus: catalogue reads stop touching the Pi at all.

```
   listener ──► Cloudflare edge
                  ├── Pages / cache ── catalog.json  (s-maxage=3600, stale-while-revalidate)
                  ├── cdn.sravanam.tld ──► R2 audio
                  └── api.sravanam.tld ──► Pi :8110  (writes only: progress, requests, admin)

   client: service-worker precache shell + Cache Storage for downloaded items
           IndexedDB queue for progress writes when offline
```

**Cost:** $0.03/month.
**Serves audio:** R2. **Serves catalogue:** edge cache. **Pi sees:** only writes.
**Ceiling:** unlimited reads; writes are a few thousand tiny requests a day.
**Fails when:** home is down → browsing and playing still work from cache; only new progress
saves queue locally and flush later. This is a *degraded* mode, not an outage.
**Migration effort:** 2–3 days (cache rules + a service worker + offline queue).
**Bonus:** the PWA becomes genuinely usable on a 2G connection and while commuting — which
`DESIGN.md` names as the primary persona's listening context.

---

## D. The best free architecture available today — "Static-first, edge-native"

The request path contains **no server of yours at all**.

```
  BUILD TIME (on the Pi, only when content is added)
  ┌───────────────────────────────────────────────────────────┐
  │  ingest CLI:  yt-dlp → transcode/verify → mutagen (duration)│
  │      ├── Postgres          = catalogue of record (admin)    │
  │      ├── rclone → R2       = audio objects, immutable/etag  │
  │      ├── emit catalog.json = ~90 KB for 324 items           │
  │      └── wrangler deploy   = Pages (shell + catalog.json)   │
  └───────────────────────────────────────────────────────────┘

  REQUEST TIME (global edge, no homelab involvement)
  ┌───────────────────────────────────────────────────────────┐
  │  user ──► Cloudflare (HYD / BOM / CCU / MAA POPs)          │
  │            ├── sravanam.tld          Pages: PWA shell, JSON │
  │            ├── cdn.sravanam.tld      R2: audio, Range, HIT  │
  │            └── api.sravanam.tld      Worker → D1: progress, │
  │                                       requests, counters    │
  │  push: FCM (free) or Telegram on "your request is added"    │
  └───────────────────────────────────────────────────────────┘
```

**Why this is the state of the art for zero-cost media, not just for Sravanam:**

- The **application is a file.** The shell, the catalogue and the audio are all immutable
  objects on a CDN. Nothing needs to be awake, healthy, or patched to serve a listener.
- **Storage is the only bill, and it is $0.03/month.** Egress is $0 forever, so popularity is
  free. This inverts the usual cloud cost curve, which is the entire problem with Firebase
  Storage (~$115/mo at 25,000 listening hours/month) and Supabase (5 GB/mo bandwidth, then
  paused for inactivity).
- **Writes are tiny.** Progress is ~40 bytes; a request is ~200. 100k D1 writes/day covers
  tens of thousands of listeners. Reads never hit a database because reads are files.
- **Seeking is native.** R2 answers `Range` at the edge; no Python, no partial-read bugs.
- **Cloudflare's own terms point here.** §2.8 was removed; large media through the CDN is
  permitted when hosted on R2.
- The homelab keeps its proper job: **it is the studio, not the stage.** You add content on
  the Pi; the Pi is then idle. The Pi can reboot, lose power, or move house without any
  listener noticing.

**Cost:** $0.03/month, flat, independent of audience size.
**Ceiling:** Cloudflare's edge. A viral share in a Telugu WhatsApp group is a non-event.
**Fails when:** almost nothing — a Cloudflare-wide outage, or D1's free write limit is
exceeded by pathological client behaviour (mitigate: save progress every 60 s or on
`visibilitychange`, batch writes, never one row per timeupdate).
**Migration effort:** 3–5 days from today, because the objects already exist and the
catalogue is already correct.

**Honest trade-offs:**

| Trade-off | Assessment |
|---|---|
| No server-side secrets | Fine — nothing here is secret. |
| Content is public and scrapable | Acceptable: it is free for all. Put speaker, series and source attribution on every item page. |
| "Gated" downloads disappear | Becomes a plain link. Acceptable; the gate existed only for a paywall that no longer exists. |
| Progress needs a Worker | 100k req/day free. Batch client-side. |
| Postgres leaves the request path | It stays as the authoring database and source of truth for ingest. `alembic` and the admin router still work; only the runtime reads change. |
| Built-in analytics disappear | Cloudflare Web Analytics is free and sufficient. |
| Vendor gravity | Real, but shallow: R2 is S3-compatible (`rclone`/`aws s3`), D1 is SQLite, and the shell is static. Leaving means copying files, not a rewrite. |

---

## Comparison

| | A. Present | B. Split bytes | C. Edge reads | D. Static-first |
|---|---|---|---|---|
| Cost/month | ₹0 | **$0.03** | **$0.03** | **$0.03** |
| Who serves audio | Pi 4 uplink | R2 edge | R2 edge | R2 edge |
| Who serves catalogue | Pi | Pi | R2/edge cache | Cloudflare Pages |
| Concurrent listener ceiling | ~100–300 | unlimited | unlimited | unlimited |
| Works while home internet is down | no | no | browsing + cached audio | **yes** |
| Offline listening | no | no | yes | **yes** |
| Pi in request path | every byte | JSON only | writes only | **never** |
| Ops surface | uvicorn, PG, Pi, tunnel | + R2 | + cache rules | **none** |
| Migration effort from today | — | ~1 day | 2–3 days | 3–5 days |

---

## Recommendation (pre-decision analysis — superseded)

> **Superseded by the decision at the top of this document (A — keep the homelab serving).**
> This section is kept as the record of the original analysis and as the migration plan if
> the revisit trigger (sustained concurrency above ~200, or an FUP/ISP change) is ever hit.

**Target D, ship in the order B → C → D.** Each step is independently valuable, reversible,
and leaves a working product at every point on the road.

1. **Step 1 (half a day):** copy the 11.75 GB to R2 with `rclone`, attach `cdn.` custom domain,
   add `storage_key` to `Item`, return URLs instead of proxying, drop the `?token=` on media.
   *Immediate win: the uplink stops mattering.*
2. **Step 2 (a day):** publish `catalog.json` at ingest and serve the shell with a service
   worker; add offline downloads to Cache Storage. *Immediate win: the app works on a train.*
3. **Step 3 (a day or two):** move `/progress` and `/requests` to a Worker + D1; retire the
   FastAPI runtime from the public path. Keep the API as an internal admin/ingest surface
   behind the tunnel — it is already written and it is the right tool for that job.
4. **Step 4:** Flutter app against the same three URLs (Pages, R2, Worker). No backend work
   needed; the app is a different face on the same files. FCM for "your request is added".

**Do not** host the audio on Firebase Storage, Supabase Storage, GitHub Releases, or a
tunnelled homelab origin. The first two bill you for being popular, the third is against its
terms and throttles, and the fourth fails the day someone shares the link.

**Generalisation:** this shape — static shell + R2 objects + a tiny D1/Worker write path —
is a reusable ₹0 template for any small app that serves media or reads a catalogue.
