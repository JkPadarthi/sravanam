# Sravanam — Threat Model

**Date:** 2026-12-19
**Status:** Draft for Phase 1 review
**Scope:** All components described in DESIGN.md and the verified state of the homelab deployment.

---

## 1. What we protect

Sravanam protects five classes of asset: **accounts** (email + Argon2 password hashes for four initial users and any self-registered listener), **listening history** (per-chapter progress that enables cross-device resume and "continue listening"), **admin powers** (account disabling, request resolution, catalogue ingestion via `/admin` endpoints), **backups** (nightly gpg-encrypted pg_dump of the Postgres database stored on abhi and optionally synced to bharat), and the **signing key** for release APKs served from `/app`. We protect these against: internet bots that abuse sign-up or login without Cloudflare's help, a curious family member who could reach the app through the docker bridge if it were bound wider, a stolen phone holding a refresh token in Android Keystore, a compromised abhi (which can read plaintext DB data and media but cannot decrypt old backups since only the public key lives there), a lost laptop that holds the GPG private key for backup decryption, and a supply-chain attack on the APK download path if someone replaces the published binary without a hash/signer check. The threat model is deliberately narrow: Sravanam has no paywall, no DRM, and no public content lock-out — the risks are about identity, data integrity, and operational continuity, not revenue leakage.

---

## 2. Trust boundaries

| # | Boundary | From (trusted) | To (untrusted) | Notes |
|---|----------|----------------|----------------|-------|
| TB-1 | Internet -> Cloudflare edge | Any internet host | Cloudflare IPs | TLS 1.2+; WAF + rate limits at edge |
| TB-2 | Cloudflare tunnel -> abhi origin | `cloudflared` on 172.17.0.1:8110 | API container | Tunnel carries CF-Connecting-IP header |
| TB-3 | Trusted proxy CIDRs -> API | 127.0.0.0/8, 172.16.0.0/12 | `TrustedProxyMiddleware` (web_security.py) | Only these peers may set CF-Connecting-IP / X-Forwarded-Proto |
| TB-4 | API -> Postgres (db container) | API service network | db:5432 on 127.0.0.1 | Internal; no external exposure |
| TB-5 | API -> media bind mount | API process | /media (read-only host volume) | File path validation in `catalog.py::_path_file`, `media.py::_resolve` |
| TB-6 | API -> signed media URLs | Any client | /media/{id}/stream, /download | HMAC-SHA256 per-item signature; no JWT in URL |
| TB-7 | abhi -> bharat (backups) | abhi host (public-key-only) | bharat (private key) | gpg-encrypted pg_dump; private key never on abhi |
| TB-8 | Build host -> APK download | Any internet | /app/download served by API | APK + apk.json manifest with sha256; updater verifies hash+signer (§18.4) |
| TB-9 | Android device -> API | Flutter app (Keystore token) | :8110 via tunnel | Bearer JWT in Authorization header; refresh token in Keystore |
| TB-10 | Web browser -> API | Same-origin web player | :8110 | Cookie-less / header auth; CSP prevents framing (§web_security.py) |

---

## 3. STRIDE threat table

| ID | Boundary | Threat | Current control (cite file/function) | Residual risk | Planned fix (DESIGN §18 phase) |
|----|----------|--------|--------------------------------------|---------------|-------------------------------|
| S-01 | TB-2 / TB-3 | **Spoofed client IP:** a client on the docker bridge (not via Cloudflare) sets `CF-Connecting-IP` to any value and bypasses rate limits. | `TrustedProxyMiddleware` in `api/app/web_security.py`: rewrites `scope["client"]` only when socket peer is in `TRUSTED_PROXIES` and validates `CF-Connecting-IP` as a valid IP. | Low | Phase 1 — per-user rate caps on media |
| S-02 | TB-3 | **Untrusted proxy header injection:** a non-trusted client sends a fake `CF-Connecting-IP` that slips past middleware. | `_header()` in `web_security.py` reads raw headers; only trusted peers get their header value applied. | Low | Phase 1 — documented in §18.4 |
| S-03 | TB-9 | **Stolen login token from the phone:** the 7-day JWT is read off a phone (rooted device, `adb backup`, or an Android cloud backup restored elsewhere) and replayed. | **None yet.** Token is stored in plain `SharedPreferences` (`mobile/lib/app_state.dart`, key `auth.token`); `android:allowBackup` is not disabled in `AndroidManifest.xml`, so the token can leave the device in a backup. Verified by Hermes 2026-12-19. | **High** | Phase 2b — move tokens to `flutter_secure_storage` (Keystore-backed), set `allowBackup=false` + data-extraction rules, short-lived access + rotating refresh |
| S-04 | TB-9 | **Replayed refresh token:** the same refresh token is used twice without revocation, allowing parallel sessions on different devices. | Refresh rotation described in §18.3; reuse detection planned but not yet built. | Medium | Phase 2 — rotate refresh token on every use; revoke session family on replay |
| S-05 | TB-9 / S-04 | **Token algorithm confusion:** an attacker issues a JWT signed with `none` or a different algorithm, bypassing signature verification. | `decode_token()` in `api/app/security.py` accepts only the configured HMAC algorithm from `settings.jwt_algorithm`; validator rejects non-HMAC values. | Low | Already implemented — "none" rejected by config validator (§18.3) |
| S-06 | TB-9 | **Enumeration via login:** attacker sends different passwords for unknown/known emails and distinguishes responses by timing (unknown email skips Argon2). | `burn_password_check()` in `api/app/security.py` spends one Argon2 verify on the unknown-email path so response time is indistinguishable. | Low | Already implemented (§18.3) |
| S-07 | TB-9 | **Enumeration via error message:** login returns "email not found" vs "password wrong", leaking account existence. | Generic `_BAD_LOGIN = "Invalid email or password"` in `api/app/routers/auth.py`; same message for both cases. | Low | Already implemented (§18.3) |
| S-08 | TB-5 / S-07 | **Directory traversal on media:** an attacker crafts a path outside MEDIA_ROOT to read arbitrary files from the host. | `catalog.py::_path_file()` and `media.py::_resolve()` both call `.is_relative_to(root)` before serving. | Low | Already implemented |
| S-09 | TB-6 / S-08 | **Media URL leakage:** signed media URLs (for `<audio>` elements) are shared or cached beyond their TTL, allowing unauthorized playback. | `sign_media()` / `verify_media()` in `api/app/security.py`: HMAC-SHA256 over `{item_id}:{user_id}:{exp}`; TTL configurable (`media_url_ttl_minutes`). | Low | Already implemented (§18.3) |
| S-10 | TB-6 | **Cross-user media access:** user A accesses user B's progress/media via a forged query parameter (`?uid=&sig=`). | `get_user_media()` in `api/app/deps.py` validates both the signature and that the uid matches; object-level checks in progress router. | Low | Already implemented (§18.4) |
| S-11 | TB-7 / S-09 | **Backup decryption key compromise:** the GPG private key on bharat (or its offline copy) is stolen, allowing an attacker to decrypt all historical backups. | Private key stored on bharat only; abhi holds public-key-only. `restore_rehearsal.py` runs on bharat. Two backups exist (local + off-site). | Medium | Phase 1 — rehearse restore monthly (§18.6) |
| S-12 | TB-7 / S-10 | **Unencrypted plaintext dump exposure:** the intermediate `pg_dump` output exists briefly in plaintext on abhi before encryption. | `backup_db.py`: dump is written to a throwaway 0700 temp directory; removed after encryption. Atomic replace ensures no plaintext leak to backup dir. | Low | Already implemented (§18.6) |
| S-13 | TB-7 / S-11 | **Backup replay / restore attack:** an attacker restores a crafted dump (with admin accounts or modified data) during a restore operation. | `pg_restore --list` validates TOC; `--clean --if-exists` drops existing objects before recreating. Restore is manual/rehearsed, not automated. | Medium | Phase 1 — rehearse restore (§18.6) |
| S-14 | TB-8 / S-12 | **APK tampering:** an attacker replaces the APK on the download page with a modified build that exfiltrates data. | `apk.json` manifest carries sha256; in-app updater verifies sha256 + signer before install (§18.4, §18.3 point 2). | Medium | Phase 3 — in-app updater with hash+signer verification (§18.6) |
| S-15 | TB-8 / S-13 | **APK supply-chain attack:** the build host's signing key is compromised; a malicious build signed by the same key is accepted. | One release key, encrypted, two backups (one off-site) (§18.4). Updater verifies sha256 AND signer. | Medium | Phase 3 — permanent release key + CI-signed builds (§18.6) |
| S-16 | TB-1 / S-14 | **Cloudflare tunnel hijack:** an attacker gains access to the cloudflared tunnel and routes traffic through a malicious origin. | Tunnel binds to specific origin (`172.17.0.1:8110`). HSTS + TLS pinning posture (§18.4). | Low | Already implemented (§18.4) |
| S-17 | TB-4 / S-15 | **Postgres data exfiltration:** direct access to the db container (e.g., via `docker exec`) allows reading raw database files or executing queries. | DB on encrypted volume; port bound to 127.0.0.1 only (§18.1). `db_data` is a named volume. | Low | Already implemented |
| S-18 | TB-9 / S-16 | **Rate limit bypass on sign-up:** automated bots register many accounts through the open self-sign-up path, consuming resources and polluting the database. | Per-IP rate limits (`rl_register_ip = 3/hour`); disposable email domains refused; admin switch to turn off self-sign-up (§18.3 point 1). | Medium | Phase 2 — sign-up kill-switch + email verification (§18.6) |
| S-19 | TB-9 / S-17 | **Rate limit bypass on login:** a targeted brute-force attack against a single account uses the per-account rate limit while staying under the per-IP limit. | Dual rate limits: `rl_login_ip` (per IP, 20/min) and `rl_login_ip_email` (per IP+email, 5/min) in `ratelimit.py`. Keyed hash identity (§18.3). | Low | Already implemented (§18.3) |
| S-20 | TB-9 / S-18 | **Password brute-force via login endpoint:** repeated login attempts with the same password but different identities (or vice versa) exhaust rate limits gradually. | Progressive delay after failures mentioned in §18.3; generic error message prevents enumeration (§18.3). | Low | Already implemented (§18.3) |
| S-21 | TB-6 / S-19 | **Media path confusion:** the `?token=` query param workaround (still accepted by `deps.py`) allows unauthenticated access if the token is not expired. | `get_user_media()` in `api/app/deps.py` validates `uid`, `exp`, and `sig`; `verify_media()` checks HMAC. Header auth preferred; query params are fallback. | Low | Phase 1 — remove `?token=` media path, signed URLs only (§18.6) |
| S-22 | TB-10 / S-20 | **CSP bypass on web player:** an attacker injects content via a cross-origin frame or script into the web player page. | `SecurityHeadersMiddleware` in `web_security.py`: sets `X-Frame-Options: DENY`, `Content-Security-Policy` with `frame-ancestors 'none'`, `base-uri 'none'`, `form-action 'self'`. | Low | Already implemented (§18.4) |
| S-23 | TB-10 / S-21 | **Admin privilege escalation:** a non-admin user accesses `/admin/*` endpoints and performs admin actions (ingest, request resolution). | `get_current_admin()` in `api/app/deps.py` checks `user.is_admin`; raises 403 for non-admins. | Low | Already implemented (§18.3) |
| S-24 | TB-5 / S-22 | **Media root exhaustion:** a directory listing attack on `/media/{id}/stream` reveals all item IDs and allows bulk scraping of audio files. | Signed URLs are short-lived and per-item; no directory listing exposed (nginx serves individual files). Per-user rate caps planned. | Low | Phase 1 — per-user rate caps on media (§18.6) |
| S-25 | TB-7 / S-23 | **Backup retention gap:** old backups are rotated out before they can be restored, and a single point of failure (abhi's SD card) could lose both live data and recent backups. | Rotation keeps newest 14 by default (`SRAVANAM_BACKUP_KEEP`). Off-host rsync to bharat configurable. Nightly schedule with `Persistent=true` timer. | Medium | Phase 1 — prove restore rehearsed; monthly rehearsals (§18.6) |
| S-26 | TB-3 / S-24 | **Trusted proxy CIDR misconfiguration:** a change to `TRUSTED_PROXIES` that is too wide (e.g., `0.0.0.0/0`) lets any client spoof their IP and bypass rate limits entirely. | Default is `"127.0.0.1/32", "::1/128", "172.16.0.0/12"` (§config.py). Validated as IPv4/IPv6 by `ipaddress.ip_address()`. | Low | Already implemented — config-driven, not hard-coded |
| S-27 | TB-9 / S-25 | **JWT secret compromise:** the `JWT_SECRET` in `.env` is leaked (e.g., via a log line or docker inspect), allowing token forgery. | Secrets in `.env`, mode 600, never logged (§18.4). Rotation runbook exists. | Low | Already implemented (§18.4) |
| S-28 | TB-9 / S-26 | **Password hash side-channel:** the Argon2 hash comparison is constant-time in library implementation, but a timing difference could leak whether an email exists (via `burn_password_check` cost). | `burn_password_check()` in `api/app/security.py` ensures unknown-email path costs same Argon2 work as known-email wrong-password. Verified at deployment. | Low | Already implemented (§18.3) |

---

## 4. Known gaps

| Gap | Description | Mapped phase (DESIGN §18) | Priority |
|-----|-------------|---------------------------|----------|
| G-01 | **Refresh token rotation with reuse detection** — currently not implemented; replayed refresh tokens are accepted, allowing parallel sessions on different devices. | Phase 2 (§18.6) | High |
| G-02 | **Email verification** — self-sign-up is open without email confirmation; verified emails enable reset by link and reduce bot abuse. | Phase 2 (§18.6) | High |
| G-03 | **Admin 2FA (TOTP or passkey)** — admin role currently relies on `is_admin` boolean flag only; no second factor for admin API access. | Phase 2 (§18.6) | Medium |
| G-04 | **Updater signature checks** — in-app updater must verify sha256 AND signer before accepting an APK install (hash check exists, signer verification to be confirmed). | Phase 3 (§18.6) | High |
| G-05 | **Crash reporting** — no self-hosted crash reporting for the Flutter app; failures are invisible until noticed by users. | Phase 4 (§18.6) | Medium |
| G-06 | **Alerts** — uptime and error alerts to Telegram exist, but auth-failure and sign-up-abuse alerts are not yet built. | Phase 1 (§18.6) | Medium |
| G-07 | **Brute-force protection on reset link** — password reset links are single-use but lack rate limiting on the reset endpoint itself. | Phase 2 (§18.6) | Low |
| G-08 | **Session revocation on password change** — changing password should revoke all other sessions; current implementation does not explicitly do this. | Phase 2 (§18.3) | Medium |
| G-09 | **Admin audit log** — append-only log for admin actions (ingest, request resolution, account disable) is planned but not yet built. | Phase 2 (§18.6) | Medium |
| G-10 | **DB restore runbook rehearsed** — the restore procedure exists in ops/README.md but has not been formally rehearsed as a documented process. | Phase 1 (§18.6) | High |

---

- **G-11 — Token at rest on the phone (Phase 2b):** login token in plain SharedPreferences and included in Android backups. See S-03.

## 5. Review checklist

Use this checklist whenever a new endpoint, host, or dependency is added to Sravanam.

- [ ] **Identity** — Is the new surface covered by JWT/Argon2 auth? Are error messages generic (no account enumeration)?
- [ ] **Rate limits** — Does the new endpoint use `ratelimit.hit()` with an appropriate bucket and identity key?
- [ ] **Trusted proxy** — If the new host is behind Cloudflare tunnel, is its CIDR in `TRUSTED_PROXIES`?
- [ ] **Media paths** — If serving files, does the path resolve within MEDIA_ROOT (`is_relative_to`)?
- [ ] **Signed URLs** — If using HMAC signatures, do they include item_id, user_id, and expiry?
- [ ] **CSP headers** — Does the new HTML page have a Content-Security-Policy? Is it hash-based for inline scripts?
- [ ] **Data at rest** — Is any sensitive data stored encrypted (passwords = Argon2id, backups = gpg)?
- [ ] **Secrets** — Are new secrets kept in `.env` (mode 600), never logged or committed?
- [ ] **Trust boundaries** — Has a new trust boundary been documented in section 2 (TB-n)?
- [ ] **STRIDE rows** — Has a new STRIDE row been added if the threat model changed (section 3)?
- [ ] **Known gaps** — Is anything deferred explicitly listed in section 4 with its phase mapping?
- [ ] **Backups** — If a new data store is added, is it included in the nightly backup or has an equivalent mechanism?
- [ ] **Admin access** — Are admin-only surfaces gated by `get_current_admin` (or equivalent)?
- [ ] **CORS / framing** — Is `X-Frame-Options: DENY` set? Is CORS configured for the correct origins?

---

*End of threat model.*
