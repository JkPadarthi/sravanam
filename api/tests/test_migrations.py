from alembic import command
from alembic.script import ScriptDirectory
from sqlalchemy import inspect, text

from app.db import engine
from conftest import alembic_cfg

RL = "9c4e1b7a2d58"
IDENTITY = "b5e7c2d4a913"
USER_LANG = "c6f3a1d8e2b7"
DOWNLOAD_TICKETS = "d9e3f2a1b8c4"  # table only; already applied on prod 2026-12-19
MERGE = "de78ab875805"
NEW_TABLES = {"sessions", "email_codes", "reset_tokens", "app_settings", "audit_log"}
NEW_USER_COLS = {"email_verified_at", "approved_at", "token_version", "totp_secret", "totp_enabled_at"}


def _tables():
    return set(inspect(engine).get_table_names())


def _user_cols():
    return {c["name"] for c in inspect(engine).get_columns("users")}


def test_single_head_is_the_merge():
    assert ScriptDirectory.from_config(alembic_cfg()).get_heads() == [MERGE]


def test_rate_limits_down_and_up():
    cfg = alembic_cfg()
    command.downgrade(cfg, ScriptDirectory.from_config(cfg).get_revision(RL).down_revision)
    assert "rate_limits" not in _tables() and "users" in _tables()
    command.upgrade(cfg, RL)
    assert "rate_limits" in _tables()
    cols = {c["name"] for c in inspect(engine).get_columns("rate_limits")}
    assert cols == {"key", "count", "expires_at"}
    command.upgrade(cfg, "head")


def test_identity_down_and_up():
    cfg = alembic_cfg()
    assert NEW_TABLES <= _tables() and NEW_USER_COLS <= _user_cols()
    command.downgrade(cfg, RL)
    assert not (NEW_TABLES & _tables()) and not (NEW_USER_COLS & _user_cols())
    assert "rate_limits" in _tables()
    command.upgrade(cfg, "head")
    assert NEW_TABLES <= _tables() and NEW_USER_COLS <= _user_cols()


def test_identity_backfills_existing_users_only_in_new_columns():
    """The production rows: every existing account is verified and approved, and
    nothing else about it — the password hash above all — changes."""
    cfg = alembic_cfg()
    command.downgrade(cfg, RL)
    with engine.begin() as c:
        c.execute(text(
            "INSERT INTO users (name, email, phone, password_hash, is_admin, created_at) VALUES "
            "('Amma', 'amma@example.org', '+91', '$argon2id$v=19$fake-hash-1', false, '2026-01-01T00:00:00Z'),"
            "('Bunny', 'bunny@example.org', NULL, '$argon2id$v=19$fake-hash-2', true, '2026-02-01T00:00:00Z')"
        ))
        before = c.execute(text("SELECT id, name, email, phone, password_hash, is_admin, created_at "
                                "FROM users ORDER BY id")).all()
    command.upgrade(cfg, "head")
    with engine.connect() as c:
        after = c.execute(text("SELECT id, name, email, phone, password_hash, is_admin, created_at "
                               "FROM users ORDER BY id")).all()
        new = c.execute(text("SELECT email_verified_at, approved_at, token_version, totp_secret, "
                             "totp_enabled_at FROM users ORDER BY id")).all()
    assert after == before
    for verified, approved, cutoff, secret, totp_on in new:
        assert verified is not None and approved is not None
        assert cutoff == 0 and secret is None and totp_on is None


def test_audit_log_is_append_only_in_the_database():
    import pytest

    with engine.begin() as c:
        c.execute(text("INSERT INTO audit_log (action, target, ip_hash, at) VALUES ('t', '', '', now())"))
    for stmt in ("UPDATE audit_log SET action = 'x'", "DELETE FROM audit_log"):
        with pytest.raises(Exception, match="append-only"):
            with engine.begin() as c:
                c.execute(text(stmt))


def test_user_lang_down_and_up_keeps_rows_null():
    """Existing accounts get NULL (bilingual mail): nothing is guessed. The CHECK
    refuses anything but te/en, and the downgrade drops the column cleanly."""
    import pytest
    from sqlalchemy.exc import IntegrityError

    cfg = alembic_cfg()
    command.downgrade(cfg, IDENTITY)
    assert "lang" not in _user_cols()
    with engine.begin() as c:
        c.execute(text("INSERT INTO users (name, email, password_hash, is_admin, created_at) "
                       "VALUES ('Amma', 'amma@example.org', 'h', false, now())"))
    command.upgrade(cfg, "head")
    assert "lang" in _user_cols()
    with engine.begin() as c:
        assert c.execute(text("SELECT lang FROM users")).scalar_one() is None
        c.execute(text("UPDATE users SET lang = 'te'"))
        c.execute(text("UPDATE users SET lang = 'en'"))
        c.execute(text("UPDATE users SET lang = NULL"))
    with pytest.raises(IntegrityError, match="ck_users_lang"):
        with engine.begin() as c:
            c.execute(text("UPDATE users SET lang = 'hi'"))
    command.downgrade(cfg, IDENTITY)
    assert "lang" not in _user_cols()
    command.upgrade(cfg, "head")


def test_download_tickets_table_down_and_up():
    """The table prod already has. Downgrading past it drops it; head restores it."""
    cfg = alembic_cfg()
    assert "download_tickets" in _tables()
    command.downgrade(cfg, IDENTITY)
    assert "download_tickets" not in _tables()
    command.upgrade(cfg, "head")
    assert "download_tickets" in _tables()
