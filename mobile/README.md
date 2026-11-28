# Sravanam — Flutter client

A native Android client for the Sravanam pravachanam library, talking to the same
FastAPI server the web client uses. Free, ad-free, no account tier, no analytics.

The design is ported from `web/style.css` — the "night pantry" palette (deep spruce
surfaces, saffron for action, Bricolage Grotesque + Instrument Sans, Telugu via the
system's Noto Sans Telugu).

## What it does (v1)

| Screen | Behaviour |
|---|---|
| Sign in / Create account | Email + password against `POST /auth/login` / `/auth/register`. The host is fixed in `config.dart` and shown read-only at the bottom of the form. |
| Home | Time-of-day-free greeting, **Continue listening** rail from `GET /progress`, full series grid. Pull to refresh. |
| Library | Chips filter (All / In progress / per category), free-text search, and four sort orders: A to Z, Most episodes, Longest, Recently played. Rows carry each series' resume position as a bar + percentage. The chosen order is remembered. |
| Series | Cover, speaker, totals, then every chapter in **index order** (sorted in the app, not trusted from the wire). Each row carries its resume position and download state; the header button starts at the earliest chapter still in progress. |
| Player | Streams with `Range` requests, seek, ±30 s, previous/next, 0.75×–2× speed, sleep timer (10–60 min or end of episode), download toggle. |
| Mini player | Persists above the tab bar across all tabs; lock-screen and notification controls via `just_audio_background`. |
| Downloads | Episodes fetched from the audited `GET /media/{id}/download`, stored in app-private storage, playable with the network off. Indexed in preferences, verified against the filesystem on launch. |
| Requests | `POST /requests` plus the user's own list with status chips. |
| Settings | Appearance (dark / light / system), language (English / తెలుగు), download storage + clear, **playback diagnostics** (last player error + a 4 KB media reachability check), sign out, about. |

Deliberately **not** in v1: admin screens (the API has them; the web client is the
operator's tool), Razorpay sustainer flow (no billing endpoints exist in the API yet),
push notifications, playlists, HLS.

## Layout

```
lib/
├── main.dart          app root, MaterialApp, splash
├── api.dart           HTTP client; routes come from /openapi.json, not the README
├── models.dart        wire models, field-for-field
├── app_state.dart     session, catalogue cache, resume positions, requests, settings
├── player.dart        just_audio queue, progress heartbeat, sleep timer
├── downloads.dart     app-private offline store
├── strings.dart       English + Telugu, formatting helpers
├── theme.dart         "Night pantry" palette as a ThemeExtension + text styles
├── scope.dart         InheritedNotifier over AppState
├── widgets.dart       Cover, Pill, StatusChip, EmptyState, ErrorNote, ProgressLine
├── series_card.dart   grid tile
├── actions.dart       play / resume / download / snack helpers
└── screens/           login, shell+mini player, home, library, series, player,
                       downloads, requests, settings
```

## Building

Builds happen on **jengas** (x86_64 WSL2) — that is where the Android toolchain
lives (Flutter 3.50.1, JDK 17, SDK platforms 34–37, build-tools 36.0.0). The Pi
cannot run Gradle in reasonable time.

```bash
./mobile/build-apk.sh            # release, per-ABI, APK lands in ~/Downloads
./mobile/build-apk.sh --debug    # debug build with flutter logs
```

The script rsyncs `mobile/` to `jengas:~/build/sravanam-mobile`, builds, and refuses
to fetch an APK unless the log says "Built build/app/outputs" **and** the APK's
`versionName` matches `pubspec.yaml`. A failed Gradle run leaves the previous APK in
`build/outputs`; copying that would silently ship an old binary.

Notes baked into the build:

- `compileSdk`/`targetSdk` are pinned to **36** (Play's 2026 target-API rule); they do
  not follow the Flutter SDK.
- `applicationId` = `com.jkpadarthi.sravanam`, `minSdk` = 24.
- Release builds are signed with the **debug key** for sideloading. Play App Signing
  holds the real key later; create `android/key.properties` + a keystore at that point
  and never lose it.
- Cleartext is **off**. The app talks to exactly one `https://` host; there is no
  server picker and no fallback address in the UI, by design.
- Flutter 3.50 deprecated `package:flutter/material.dart`; this app imports
  `package:material_ui/material_ui.dart` (the library itself, now a package).

## Verifying

```bash
# unit + widget tests (models against real payloads, formatting, layout overflow)
flutter test

# live contract check against the running server (catalog, covers, auth,
# Authorization on /media, Range 206, progress round trip, request creation)
BASE=http://100.111.215.112:8110 \
SMOKE_EMAIL=... SMOKE_PASSWORD=... \
dart run tool/smoke.dart
```

`tool/smoke.dart` is the test that matters before a release: it proves the exact
payload shapes the app parses, and that seeking works (a 206 on a `Range` request).

## The one host

`https://sravanam.98487840.xyz` — Cloudflare in front, the Pi behind the tunnel. Every
request goes there: catalogue, covers, audio, downloads, progress, requests.

Measured through the public host on 2026-11-28:

| Check | Result |
|---|---|
| `/health`, `/catalog/series`, cover | 200 |
| `/media/1/stream` with bearer | 200, 27.5 MB in 7.5 s (≈3.7 MB/s) |
| `Range: bytes=500000-500999` | **206** — seeking works through Cloudflare |
| Largest item (173.5 MB, `Srimad Bhagavatam — 14`) | 200, **181,955,973 bytes — complete**, no cap |
| Library | 372 items, 16.42 GB, max 173.5 MB, mean 57 min |

Cloudflare does **not** cache audio here: the API sends `Cache-Control: private,
max-age=86400`, which is why `cf-cache-status` reads `DYNAMIC`. Every byte comes from the
Pi, which is what the Option-A capacity maths assumed.

## Downloads, specifically

- Per **episode**, never per series — a listener picks.
- Fetched from `/media/{id}/download` (the audited endpoint, so `downloads` gets a row;
  `/stream` does not), with the bearer header, over the same public host.
- Written to app-private storage as `<itemId>.mp3`; a `.part` file is renamed only after
  the last byte lands, so a half-download can never look playable.
- Indexed in `shared_preferences` and re-verified against the filesystem on launch.
- Cleared per episode, all at once, or by uninstalling the app.
- Offline playback uses the local file for that episode; the rest of the series still
  streams normally.

## Known constraints
- **The token is stored in `shared_preferences`** — app-private, but not encrypted at
  rest. `flutter_secure_storage` is the upgrade if that matters; it does not today,
  because the token only grants access to freely available audio.
- **One playback queue at a time** and no cross-device "now playing" — resume
  positions sync, playback state does not.
- **Play release** still needs: 12 testers opted into a closed track for 14
  consecutive days, a privacy policy URL, an in-app account-deletion path (the API has
  no `DELETE /auth/me` yet), and an AAB (`flutter build appbundle`).
