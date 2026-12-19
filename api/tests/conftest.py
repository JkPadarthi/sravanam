"""Test setup: env first (app.config reads it at import), then a migrated
throwaway Postgres, wiped between tests."""

import itertools
import os
import tempfile
from pathlib import Path

import pytest

_DB = os.environ.get("TEST_DATABASE_URL")
if not _DB:
    raise pytest.UsageError("TEST_DATABASE_URL is not set — run the suite with api/tests/run.sh")
if "test" not in _DB.rsplit("/", 1)[-1]:
    raise pytest.UsageError(f"refusing to truncate a database not named *test*: {_DB}")

API = Path(__file__).resolve().parents[1]
_TMP = Path(tempfile.mkdtemp(prefix="sravanam-test-"))
os.environ.update(
    DATABASE_URL=_DB,
    JWT_SECRET="test-secret-" + "x" * 40,
    JWT_ALGORITHM="HS256",
    MEDIA_ROOT=str(_TMP / "media"),
    APK_DIR=str(_TMP / "apk"),
    CACHE_DIR=str(_TMP / "cache"),
    WEB_ROOT=str(API.parent / "web"),
    TRUSTED_PROXIES='["10.99.0.0/16"]',
    PUBLIC_BASE_URL="https://sravanam.test",
    MAIL_BACKEND="console",
)
(_TMP / "media").mkdir()
(_TMP / "apk").mkdir()
os.chdir(API)  # alembic.ini's script_location is relative

from alembic import command  # noqa: E402
from alembic.config import Config  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402
from sqlalchemy import text  # noqa: E402

from app import mailer, models, passwords  # noqa: E402
from app.db import Base, SessionLocal, engine  # noqa: E402
from app.main import app  # noqa: E402
from app.security import create_access_token, hash_password  # noqa: E402

MEDIA_ROOT = _TMP / "media"
PASSWORD = "correct horse battery"


def all_routes(routes=None, prefix: str = ""):
    """Every route object, flattening included routers. FastAPI >= 0.16x keeps an
    included router as one wrapper entry in `app.routes` instead of copying routes."""
    for r in app.routes if routes is None else routes:
        inner = getattr(r, "original_router", None)
        if inner is not None:
            yield from all_routes(inner.routes, prefix + r.include_context.prefix)
        else:
            yield prefix, r


def alembic_cfg() -> Config:
    return Config(str(API / "alembic.ini"))


@pytest.fixture(scope="session", autouse=True)
def _schema():
    with engine.begin() as c:
        c.execute(text("DROP SCHEMA public CASCADE; CREATE SCHEMA public"))
    command.upgrade(alembic_cfg(), "head")
    yield
    engine.dispose()


@pytest.fixture(autouse=True)
def _wipe():
    yield
    names = ", ".join(t.name for t in Base.metadata.sorted_tables)
    with engine.begin() as c:
        c.execute(text(f"TRUNCATE {names} RESTART IDENTITY CASCADE"))


# Range bodies returned by the mocked HIBP call, keyed by SHA-1 prefix; anything
# not listed is "not breached". Tests add entries; nothing ever goes to the network.
HIBP_RANGES: dict[str, str] = {}
REAL_RESEND = mailer._resend  # the un-patched transport, for the one test that fakes httpx


@pytest.fixture(autouse=True)
def _no_network(monkeypatch):
    HIBP_RANGES.clear()
    mailer.OUTBOX.clear()
    monkeypatch.setattr(passwords, "_fetch_range", lambda prefix: HIBP_RANGES.get(prefix, ""))

    def _refuse(*a, **k):
        raise AssertionError("tests must not touch the network")

    monkeypatch.setattr("app.turnstile._siteverify", _refuse)
    monkeypatch.setattr("app.mailer._resend", _refuse)


_ips = itertools.count(1)


def fresh_ip() -> str:
    """A distinct client address per client, so rate limits don't leak between tests."""
    n = next(_ips)
    return f"203.0.{n // 250}.{n % 250 + 1}"


@pytest.fixture
def client():
    with TestClient(app, client=(fresh_ip(), 50000)) as c:
        yield c


@pytest.fixture
def db():
    s = SessionLocal()
    yield s
    s.close()


@pytest.fixture
def make_user(db):
    def make(email: str, admin: bool = False, name: str = "Test") -> tuple[models.User, str]:
        u = models.User(name=name, email=email, password_hash=hash_password(PASSWORD), is_admin=admin)
        db.add(u)
        db.commit()
        db.refresh(u)
        db.expunge(u)  # a plain record: stays readable after the API deletes the row
        return u, create_access_token(u.id)

    return make


def bearer(token: str) -> dict:
    return {"Authorization": f"Bearer {token}"}


@pytest.fixture
def alice(make_user):
    return make_user("alice@example.org")


@pytest.fixture
def bob(make_user):
    return make_user("bob@example.org")


@pytest.fixture
def admin(make_user):
    return make_user("admin@example.org", admin=True)


@pytest.fixture
def catalog(db):
    """One speaker → one series → one book → two chapters, with real files."""
    sp = models.Speaker(name="Chaganti")
    se = models.Series(title="Ramayanam", category="Itihasa", speaker=sp, sort_order=0)
    bk = models.Book(series=se, title="Bala Kanda", sort_order=0)
    db.add_all([sp, se, bk])
    db.flush()
    items = []
    for n in (1, 2):
        rel = f"Ramayanam/Bala_Kanda/Bala_{n}.mp3"
        f = MEDIA_ROOT / rel
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_bytes(b"ID3" + bytes([n]) * 2048)
        it = models.Item(series_id=se.id, book_id=bk.id, title=f"Bala {n}", index_no=n,
                         duration_s=3600.0, size_bytes=f.stat().st_size, file_path=rel)
        db.add(it)
        items.append(it)
    db.commit()
    return {"series": se.id, "book": bk.id, "items": [i.id for i in items]}
