#!/usr/bin/env python3
"""Rehearse restoring a Sravanam backup into a throwaway Postgres container.

Takes a `.dump.gpg` (default: newest in the backup directory), decrypts it to a
0700 temp dir, boots a uniquely named `postgres:16-alpine` container with a
random password, no published port and no network, restores the dump into it,
then prints a row count for every table and checks that `users` and `items`
exist and are non-empty. The container and plaintext temp file are always
removed.

This script never talks to the production container; it only ever addresses the
throwaway container it creates.
"""
from __future__ import annotations

import os
import pathlib
import secrets
import shutil
import subprocess
import sys
import tempfile
import time
import uuid

DEFAULT_BACKUP_DIR = "/home/Bunny/backups/sravanam"
DEFAULT_IMAGE = "postgres:16-alpine"
REQUIRED_TABLES = ("users", "items")


def log(message: str) -> None:
    print(message, flush=True)


def fail(message: str) -> None:
    print(f"FAIL: {message}", file=sys.stderr, flush=True)


def find_backup(argv: list[str]) -> pathlib.Path | None:
    if len(argv) > 1:
        return pathlib.Path(argv[1])
    backup_dir = pathlib.Path(os.getenv("SRAVANAM_BACKUP_DIR", DEFAULT_BACKUP_DIR))
    candidates = sorted(backup_dir.glob("sravanam-*.dump.gpg"))
    return candidates[-1] if candidates else None


def decrypt(backup: pathlib.Path, dest: pathlib.Path) -> bool:
    try:
        subprocess.run(
            [
                "gpg",
                "--batch",
                "--yes",
                "--decrypt",
                "--output",
                str(dest),
                str(backup),
            ],
            check=True,
        )
    except subprocess.CalledProcessError as exc:
        fail(f"gpg decrypt of {backup} failed: {exc}")
        return False
    return dest.exists() and dest.stat().st_size > 0


def docker_run(name: str, password: str, image: str) -> bool:
    try:
        subprocess.run(
            [
                "docker",
                "run",
                "-d",
                "--rm",
                "--name",
                name,
                "--network",
                "none",
                "-e",
                f"POSTGRES_PASSWORD={password}",
                "-e",
                "POSTGRES_USER=sravanam",
                "-e",
                "POSTGRES_DB=sravanam",
                image,
            ],
            stdout=subprocess.DEVNULL,
            check=True,
        )
    except subprocess.CalledProcessError as exc:
        fail(f"could not start throwaway container {name}: {exc}")
        return False
    return True


def wait_ready(name: str, timeout_s: int = 60) -> bool:
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        result = subprocess.run(
            ["docker", "exec", name, "pg_isready", "-U", "sravanam", "-d", "sravanam"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        if result.returncode == 0:
            return True
        time.sleep(1)
    return False


def pg_restore_into(name: str, plain: pathlib.Path) -> bool:
    try:
        with open(plain, "rb") as source:
            subprocess.run(
                [
                    "docker",
                    "exec",
                    "-i",
                    name,
                    "pg_restore",
                    "-U",
                    "sravanam",
                    "-d",
                    "sravanam",
                    "--no-owner",
                    "--no-privileges",
                ],
                stdin=source,
                check=True,
            )
    except subprocess.CalledProcessError as exc:
        fail(f"pg_restore into {name} failed: {exc}")
        return False
    return True


def psql_query(name: str, query: str) -> str | None:
    result = subprocess.run(
        [
            "docker",
            "exec",
            name,
            "psql",
            "-U",
            "sravanam",
            "-d",
            "sravanam",
            "-tAc",
            query,
        ],
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        fail(f"psql query failed: {result.stderr.strip()}")
        return None
    return result.stdout.strip()


def table_counts(name: str) -> dict[str, int] | None:
    raw = psql_query(
        name,
        "SELECT tablename FROM pg_tables WHERE schemaname = 'public' ORDER BY tablename",
    )
    if raw is None:
        return None
    tables = [line.strip() for line in raw.splitlines() if line.strip()]
    counts: dict[str, int] = {}
    for table in tables:
        quoted = '"' + table.replace('"', '""') + '"'
        value = psql_query(name, f"SELECT count(*) FROM {quoted}")
        if value is None:
            return None
        try:
            counts[table] = int(value)
        except ValueError:
            fail(f"unexpected count for {table}: {value!r}")
            return None
    return counts


def remove_container(name: str) -> None:
    subprocess.run(
        ["docker", "rm", "-f", name],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


def main(argv: list[str] | None = None) -> int:
    argv = sys.argv if argv is None else argv
    backup = find_backup(argv)
    if backup is None or not backup.exists():
        fail(f"backup file not found: {backup}")
        return 1

    image = os.getenv("SRAVANAM_RESTORE_IMAGE", DEFAULT_IMAGE)
    name = f"sravanam-restore-{uuid.uuid4().hex[:12]}"
    password = secrets.token_urlsafe(24)

    temp_dir = pathlib.Path(tempfile.mkdtemp(prefix="sravanam-restore-"))
    os.chmod(temp_dir, 0o700)
    plain = temp_dir / "sravanam.dump"
    started = False
    try:
        log(f"decrypting {backup} ...")
        if not decrypt(backup, plain):
            return 1

        log(f"starting throwaway container {name} ({image}, no port, no network) ...")
        if not docker_run(name, password, image):
            return 1
        started = True

        log("waiting for Postgres to accept connections ...")
        if not wait_ready(name):
            fail(f"throwaway container {name} did not become ready")
            return 1

        log("restoring dump ...")
        if not pg_restore_into(name, plain):
            return 1

        counts = table_counts(name)
        if counts is None:
            return 1

        log(f"row counts ({len(counts)} tables):")
        for table in sorted(counts):
            log(f"  {table}: {counts[table]}")

        ok = True
        for required in REQUIRED_TABLES:
            if required not in counts:
                fail(f"required table {required!r} is missing")
                ok = False
            elif counts[required] <= 0:
                fail(f"required table {required!r} is empty")
                ok = False
        if not counts:
            fail("no tables found after restore")
            ok = False

        if ok:
            log(
                f"ok: restore rehearsal passed ({len(counts)} tables, "
                f"users={counts['users']}, items={counts['items']})"
            )
            return 0
        return 1
    finally:
        if started:
            remove_container(name)
        shutil.rmtree(temp_dir, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
