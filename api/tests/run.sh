#!/usr/bin/env bash
# One command for the whole API test suite:  bash api/tests/run.sh [pytest args]
#
# Starts a throwaway postgres:16-alpine (the prod image) on a random localhost
# port, migrates it with alembic, runs pytest, and removes the container on exit.
# Set TEST_DATABASE_URL to reuse an existing *test* database instead.
set -euo pipefail
API="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$API"

if [ ! -x .venv/bin/python ]; then
  python3 -m venv .venv
fi
.venv/bin/pip install -q -r requirements-dev.txt

if [ -z "${TEST_DATABASE_URL:-}" ]; then
  NAME="sravanam-test-pg-$$"
  docker run -d --rm --name "$NAME" \
    -e POSTGRES_USER=sravanam_test -e POSTGRES_PASSWORD=sravanam_test -e POSTGRES_DB=sravanam_test \
    -p 127.0.0.1::5432 --tmpfs /var/lib/postgresql/data postgres:16-alpine >/dev/null
  trap 'docker rm -f "$NAME" >/dev/null 2>&1 || true' EXIT
  for _ in $(seq 1 60); do
    docker exec "$NAME" pg_isready -U sravanam_test -d sravanam_test -h 127.0.0.1 >/dev/null 2>&1 && break
    sleep 0.5
  done
  PORT="$(docker port "$NAME" 5432/tcp | head -1 | sed 's/.*://')"
  export TEST_DATABASE_URL="postgresql+psycopg://sravanam_test:sravanam_test@127.0.0.1:${PORT}/sravanam_test"
fi

# Not `exec`: the EXIT trap must still run to remove the container.
.venv/bin/python -m pytest tests "$@"
