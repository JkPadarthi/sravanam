# Sravanam (శ్రవణం)

A free, ad-free way to listen to Telugu pravachanam — **FastAPI + PostgreSQL** backend with a
responsive web client, deployed with Docker Compose.

No paywall, no ads, no tracking. Discourses are linked back to their public sources, and listeners
can request any discourse they want added.

![Sravanam home](docs/screenshots/home.jpg)

| Series page | Phone |
|---|---|
| ![Series page](docs/screenshots/series.jpg) | ![Phone: home and full-screen player](docs/screenshots/mobile.jpg) |

## What it does

- **Catalogue** — speakers, series and individual discourses, ingested from a read-only media
  archive by scanning it into Postgres.
- **Listen** — media is delivered from the mounted archive; playback position is stored per user so
  a discourse resumes where it stopped.
- **Requests** — a listener can ask for a discourse that isn't in the catalogue; admins triage the
  queue.
- **Accounts** — email + password with JWT sessions; admin endpoints are role-gated.
- **One deployable** — the FastAPI process serves both the JSON API and the web client.

## Cover art

Drop an image into a series folder, next to its MP3s, and re-scan (Admin → Re-scan, or
`python -m app.ingest`):

```
/media/Sampoorna_Ramayanam/Sundara_Kanda/cover.jpg
```

Recognised names: `cover`, `folder`, `front` or `artwork` with `.jpg`, `.jpeg`, `.png` or
`.webp` (any case). Square images look best (1000×1000 or larger is plenty). Series without an
image get a generated cover with their Telugu title. Replacing the file and re-scanning updates
it everywhere, including phone lock-screen artwork.

## Stack

| Layer | Choice |
|---|---|
| API | FastAPI, SQLAlchemy 2 (typed `Mapped[...]` models), Pydantic schemas |
| Database | PostgreSQL 16, schema managed by **Alembic** migrations |
| Auth | JWT bearer tokens, **Argon2** password hashing, role-gated admin router |
| Media | Read-only bind mount (`/media`), streamed by the API |
| Client | Vanilla JS + CSS (no build step), baked into the API image and served by FastAPI |
| App | Flutter (Android shipped, iOS buildable) — see [`mobile/`](mobile/README.md) |
| Runtime | Docker Compose on a Raspberry Pi 4 (ARM64) |

## Data model

```
User ──< Progress >── Item >── Series >── Speaker
User ──< Request            Item ──< Download
```

`Item` is a single discourse; `Series` groups them (e.g. *Ayodhya Kanda Parvam*); `Speaker` is the
pravachanakarta. `Progress` and `Download` are per-user, which is what makes a series resumable
across devices.

## API

Routes are served at the root (there is no `/api` prefix). Interactive docs: `/docs`.

| Method | Path | Purpose |
|---|---|---|
| `POST` | `/auth/register` · `/auth/login` | account creation, JWT issue |
| `GET` | `/auth/me` | current user |
| `GET` | `/catalog/series` · `/catalog/series/{id}` · `/catalog/items/{id}` | browse the catalogue |
| `GET` | `/media/{item_id}/url` | short-lived signed stream/download links (for `<audio>`) |
| `GET` | `/media/{item_id}/stream` · `/media/{item_id}/download` | audio delivery — `Authorization: Bearer` header **or** a signed link |
| `GET` | `/progress` | resume positions, most recent first, item embedded |
| `PUT` · `DELETE` | `/progress/{item_id}` | set / forget a resume position |
| `POST` | `/requests` · `GET /requests/mine` | listener requests |
| `GET` | `/admin/summary` | catalogue health |
| `GET` · `PATCH` | `/admin/requests` · `/admin/requests/{id}` | admin triage (status + `resolved_item_id`) |
| `POST` | `/admin/ingest` | re-scan the media archive, returns counts |
| `GET` | `/health` | liveness |

The JWT never goes in a URL: browsers fetch a per-item signature from `/media/{id}/url`
(HMAC over item, user and expiry; 6 h by default, `MEDIA_URL_TTL_MINUTES`). Native clients
send the bearer header directly.

## Services (docker compose)

| Service | Port | Notes |
|---|---|---|
| `db` | `127.0.0.1:5433` | Postgres 16 — bound to localhost only |
| `api` | `8110` | FastAPI — API + web client |

## Quickstart

```bash
cp .env.example .env        # set DB_PASSWORD and JWT_SECRET (the API refuses to start without a real secret)
docker compose up -d --build
docker compose exec api alembic upgrade head
docker compose exec api python -m app.ingest --dry-run   # preview: rolled back, nothing persisted
docker compose exec api python -m app.ingest             # scan /media into the catalogue
curl -s localhost:8110/health
```

Then open <http://localhost:8110/>.

## Mobile app

Live at **<https://sravanam.98487840.xyz>** — Cloudflare in front, the Pi behind the tunnel. The
web client is served from the same host, so a shared link and the app read the same library.

`mobile/` is a Flutter client (Android first, iOS buildable). Same accounts, same resume
positions — listen on the phone, continue on the web. It streams with the bearer header instead
of signed links, so nothing time-limited leaks into a URL, and it keeps episodes offline in
app-private storage. The host is pinned in `mobile/lib/config.dart`: no server picker, and
cleartext HTTP is disabled, because there is exactly one place the app talks to.

```bash
./mobile/build-apk.sh                        # release APK (builds on jengas)
cd mobile && flutter test                    # models, formatting, layout
cd mobile && dart run tool/smoke.dart        # live contract check against the public host
```

Design notes, the measured numbers, and how downloads work:
[`mobile/README.md`](mobile/README.md).

## Status

Backend, web client and Android app are all in production. Still **not implemented**: Play Store
distribution (needs a closed track with 12 testers for 14 days, a privacy-policy URL, and
`DELETE /auth/me`), a Razorpay *sustainer* subscription (the schema has the columns; no router
exists yet — the app is fully usable without paying), and CDN/object-storage delivery for media.

`DESIGN.md` holds the product and architecture decisions.
