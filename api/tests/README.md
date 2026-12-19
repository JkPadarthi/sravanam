# API tests

    bash api/tests/run.sh            # everything
    bash api/tests/run.sh -k media   # any pytest args pass through

## Why a real Postgres, not SQLite

Prod is Postgres 16, and the code depends on it: the rate limiter is an
`INSERT … ON CONFLICT … RETURNING` upsert, migrations use Postgres SQL
(`8b3d1f6c2a45` renumbers with a window function), and timezone-aware columns
behave differently on SQLite. Tests on SQLite would pass on something prod does
not run. So `run.sh` starts the prod image, `postgres:16-alpine`, in a throwaway
container (tmpfs data dir, random localhost port, removed on exit) and the suite
builds the schema with **alembic** — the same migrations prod runs — not
`create_all`.

Needs: docker, python3. `run.sh` makes `api/.venv` and installs
`requirements-dev.txt` into it.

To point at an existing database instead, set `TEST_DATABASE_URL`. The suite
truncates every table between tests, so `conftest.py` refuses any database whose
name does not contain `test`.

## What is covered

| File | Covers |
|---|---|
| `test_auth.py` | register, login, `/auth/me`, account deletion, identical login failures |
| `test_catalog.py` | catalogue reads (public by design) |
| `test_progress.py` | progress write / read / continue / clear |
| `test_media.py` | stream + download via Bearer and signed URL: valid, expired, tampered, other item, other user; TTL |
| `test_authz.py` | route inventory (every route classified), 401 without token, 403 non-admin, cross-user isolation |
| `test_tokens.py` | JWT: `alg=none`, other algs, wrong key, missing/expired `exp`, `iat`; no JWT accepted via query string |
| `test_ratelimit.py` | login / register limits, 429 + Retry-After, trusted-proxy client IP, shared across processes |
| `test_headers.py` | security headers + CSP on API and web responses, HSTS only over TLS, CSP fits `web/` |
| `test_migrations.py` | the `rate_limits` migration down and up again |
