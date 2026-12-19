#!/usr/bin/env python3
"""Encrypted nightly backup of Sravanam's Postgres database.

Runs `pg_dump -Fc` inside the live `db` container, checks that the dump is real,
encrypts it with gpg, and only then writes it into the backup directory. The
plaintext dump lives in a throwaway 0700 directory and is removed on the way out,
so an unencrypted copy never reaches the backup dir (and never survives a failure).

Keeps the newest `SRAVANAM_BACKUP_KEEP` (default 14) files. Rotation only runs
after a new backup has been written, so a failed run never deletes good history.
If `SRAVANAM_BACKUP_RSYNC_DEST` is set, the new file is copied off-host; a copy
failure makes the run exit non-zero (so the timer's failure is visible) while the
local copy is kept.

Run by `sravanam-backup.timer` on the production host (daily 04:00). stdlib only.
"""
from __future__ import annotations

import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time

DEFAULT_CONTAINER = "sravanam-db-1"
DEFAULT_BACKUP_DIR = "/home/Bunny/backups/sravanam"
DEFAULT_KEEP = 14
MIN_DUMP_BYTES = 1024


def log(message: str) -> None:
    print(message, flush=True)


def fail(message: str) -> None:
    print(f"FAIL: {message}", file=sys.stderr, flush=True)


def dump_plaintext(container: str, user: str, db: str, dest: pathlib.Path) -> None:
    """Stream a custom-format pg_dump from the container into `dest`."""
    with open(dest, "wb") as out:
        subprocess.run(
            ["docker", "exec", container, "pg_dump", "-U", user, "-d", db, "-Fc"],
            stdout=out,
            check=True,
        )


def verify_plaintext(container: str, path: pathlib.Path) -> None:
    """Ask pg_restore, inside the same container, to read the dump's TOC."""
    with open(path, "rb") as source:
        subprocess.run(
            ["docker", "exec", "-i", container, "pg_restore", "--list"],
            stdin=source,
            stdout=subprocess.DEVNULL,
            check=True,
        )


def encrypt(recipient: str, plain: pathlib.Path, dest: pathlib.Path) -> None:
    subprocess.run(
        [
            "gpg",
            "--batch",
            "--yes",
            "--trust-model",
            "always",
            "--encrypt",
            "--recipient",
            recipient,
            "--output",
            str(dest),
            str(plain),
        ],
        check=True,
    )


def rotate(backup_dir: pathlib.Path, keep: int) -> int:
    """Delete the oldest backups beyond `keep`. Returns how many were removed."""
    if keep <= 0:
        return 0
    backups = sorted(backup_dir.glob("sravanam-*.dump.gpg"))
    pruned = 0
    for old in backups[:-keep]:
        old.unlink()
        pruned += 1
    return pruned


def main() -> int:
    container = os.getenv("SRAVANAM_DB_CONTAINER", DEFAULT_CONTAINER)
    user = os.getenv("SRAVANAM_DB_USER", "sravanam")
    db = os.getenv("SRAVANAM_DB_NAME", "sravanam")
    backup_dir = pathlib.Path(os.getenv("SRAVANAM_BACKUP_DIR", DEFAULT_BACKUP_DIR))
    recipient = os.getenv("SRAVANAM_BACKUP_GPG_RECIPIENT", "").strip()
    rsync_dest = os.getenv("SRAVANAM_BACKUP_RSYNC_DEST", "").strip()
    try:
        keep = int(os.getenv("SRAVANAM_BACKUP_KEEP", str(DEFAULT_KEEP)))
    except ValueError:
        fail("SRAVANAM_BACKUP_KEEP must be an integer")
        return 1

    # Check this before touching anything: never write an unencrypted dump.
    if not recipient:
        fail(
            "SRAVANAM_BACKUP_GPG_RECIPIENT is not set; refusing to write an "
            "unencrypted dump to the backup directory"
        )
        return 1

    try:
        backup_dir.mkdir(parents=True, exist_ok=True)
        os.chmod(backup_dir, 0o700)
    except OSError as exc:
        fail(f"cannot prepare backup directory {backup_dir}: {exc}")
        return 1

    stamp = time.strftime("%Y%m%d-%H%M%S")
    final = backup_dir / f"sravanam-{stamp}.dump.gpg"
    encrypted_tmp = backup_dir / f".sravanam-{stamp}.dump.gpg.tmp"

    temp_dir = pathlib.Path(tempfile.mkdtemp(prefix="sravanam-backup-"))
    os.chmod(temp_dir, 0o700)
    plain = temp_dir / "sravanam.dump"

    try:
        log(f"dumping {db} from container {container} ...")
        try:
            dump_plaintext(container, user, db, plain)
        except subprocess.CalledProcessError as exc:
            fail(f"pg_dump failed in container {container}: {exc}")
            return 1

        size = plain.stat().st_size
        if size <= MIN_DUMP_BYTES:
            fail(f"dump is suspiciously small ({size} bytes, need > {MIN_DUMP_BYTES})")
            return 1

        log(f"verifying dump ({size} bytes) with pg_restore --list ...")
        try:
            verify_plaintext(container, plain)
        except subprocess.CalledProcessError as exc:
            fail(f"pg_restore --list rejected the dump: {exc}")
            return 1

        log(f"encrypting for {recipient} ...")
        try:
            encrypt(recipient, plain, encrypted_tmp)
        except subprocess.CalledProcessError as exc:
            fail(f"gpg encryption failed: {exc}")
            return 1

        if not encrypted_tmp.exists() or encrypted_tmp.stat().st_size == 0:
            fail("gpg produced no output; refusing to publish an empty backup")
            return 1

        os.chmod(encrypted_tmp, 0o600)
        os.replace(encrypted_tmp, final)
        os.chmod(final, 0o600)
        log(f"wrote {final} ({final.stat().st_size} bytes, mode 600)")
    finally:
        shutil.rmtree(temp_dir, ignore_errors=True)
        # If we failed before the atomic replace, remove the partial ciphertext.
        try:
            encrypted_tmp.unlink()
        except FileNotFoundError:
            pass

    # Rotation happens only after a good backup exists, so failures keep history.
    pruned = rotate(backup_dir, keep)
    kept = len(sorted(backup_dir.glob("sravanam-*.dump.gpg")))

    status = 0
    if rsync_dest:
        log(f"copying {final.name} to {rsync_dest} ...")
        try:
            subprocess.run(["rsync", "-a", str(final), rsync_dest], check=True)
        except subprocess.CalledProcessError as exc:
            fail(f"off-host copy to {rsync_dest} failed (local copy kept): {exc}")
            status = 1

    log(f"ok: {final.name} ({final.stat().st_size} bytes, kept={kept}, pruned={pruned})")
    return status


if __name__ == "__main__":
    raise SystemExit(main())
