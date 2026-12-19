from alembic import command
from alembic.script import ScriptDirectory
from sqlalchemy import inspect

from app.db import engine
from conftest import alembic_cfg

RL = "9c4e1b7a2d58"


def _tables():
    return set(inspect(engine).get_table_names())


def test_single_head_is_rate_limits():
    assert ScriptDirectory.from_config(alembic_cfg()).get_heads() == [RL]


def test_rate_limits_down_and_up():
    cfg = alembic_cfg()
    assert "rate_limits" in _tables()
    command.downgrade(cfg, "-1")
    assert "rate_limits" not in _tables() and "users" in _tables()
    command.upgrade(cfg, "head")
    assert "rate_limits" in _tables()
    cols = {c["name"] for c in inspect(engine).get_columns("rate_limits")}
    assert cols == {"key", "count", "expires_at"}
