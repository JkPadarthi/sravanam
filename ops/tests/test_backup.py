"""Tests for ops/backup_db.py. No docker, gpg or network is touched."""
from __future__ import annotations

import os
import pathlib
import stat
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

OPS = pathlib.Path(__file__).resolve().parents[1]
if str(OPS) not in sys.path:
    sys.path.insert(0, str(OPS))

import backup_db  # noqa: E402


class FakeSubprocess:
    """Stand-in for subprocess.run that fakes pg_dump/gpg/rsync effects."""

    def __init__(self, fail_on: str | None = None, dump_bytes: bytes | None = None):
        self.fail_on = fail_on
        self.dump_bytes = dump_bytes if dump_bytes is not None else b"PGDMP" + b"x" * 4096
        self.calls: list[tuple[list[str], dict]] = []
        self.dump_output_path: pathlib.Path | None = None

    def __call__(self, cmd, **kwargs):
        cmd = [str(part) for part in cmd]
        self.calls.append((cmd, kwargs))
        if self.fail_on and self.fail_on in " ".join(cmd):
            raise subprocess.CalledProcessError(1, cmd)

        if "pg_dump" in cmd:
            out = kwargs.get("stdout")
            if out is not None:
                out.write(self.dump_bytes)
                name = getattr(out, "name", None)
                if name:
                    self.dump_output_path = pathlib.Path(name)
            return subprocess.CompletedProcess(cmd, 0)
        if "pg_restore" in cmd:
            return subprocess.CompletedProcess(cmd, 0)
        if cmd and cmd[0] == "gpg":
            target = pathlib.Path(cmd[cmd.index("--output") + 1])
            target.write_bytes(b"GPG" + b"e" * 600)
            return subprocess.CompletedProcess(cmd, 0)
        return subprocess.CompletedProcess(cmd, 0)

    def ran(self, name: str) -> bool:
        return any(name in cmd for cmd, _ in self.calls)


class BackupTests(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.dir = pathlib.Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()

    def run_backup(self, fake: FakeSubprocess, **overrides):
        env = {
            "SRAVANAM_BACKUP_GPG_RECIPIENT": "test@example.com",
            "SRAVANAM_BACKUP_DIR": str(self.dir),
        }
        env.update(overrides)
        with mock.patch.dict(os.environ, env, clear=True), mock.patch.object(
            backup_db.subprocess, "run", fake
        ):
            return backup_db.main()

    def seed(self, count: int) -> None:
        for index in range(count):
            (self.dir / f"sravanam-20240101-0000{index:02d}.dump.gpg").write_bytes(b"old")

    def test_success_writes_only_an_encrypted_file(self):
        fake = FakeSubprocess()
        rc = self.run_backup(fake)

        self.assertEqual(rc, 0)
        files = list(self.dir.iterdir())
        self.assertEqual(len(files), 1)
        self.assertRegex(files[0].name, r"^sravanam-\d{8}-\d{6}\.dump\.gpg$")
        self.assertEqual(stat.S_IMODE(files[0].stat().st_mode), 0o600)
        self.assertEqual(stat.S_IMODE(self.dir.stat().st_mode), 0o700)

        # The plaintext dump lived outside the backup dir and is gone now.
        self.assertIsNotNone(fake.dump_output_path)
        self.assertNotEqual(fake.dump_output_path.parent, self.dir)
        self.assertFalse(fake.dump_output_path.exists())

    def test_missing_recipient_fails_without_writing_anything(self):
        fake = FakeSubprocess()
        with mock.patch.dict(
            os.environ, {"SRAVANAM_BACKUP_DIR": str(self.dir)}, clear=True
        ), mock.patch.object(backup_db.subprocess, "run", fake):
            rc = backup_db.main()

        self.assertNotEqual(rc, 0)
        self.assertEqual(fake.calls, [])
        self.assertEqual(list(self.dir.iterdir()), [])

    def test_rotation_keeps_newest_fourteen(self):
        self.seed(15)
        fake = FakeSubprocess()
        rc = self.run_backup(fake)

        self.assertEqual(rc, 0)
        names = sorted(path.name for path in self.dir.glob("sravanam-*.dump.gpg"))
        self.assertEqual(len(names), 14)
        self.assertNotIn("sravanam-20240101-000000.dump.gpg", names)

    def test_failed_run_never_rotates(self):
        self.seed(15)
        fake = FakeSubprocess(fail_on="pg_dump")
        rc = self.run_backup(fake)

        self.assertNotEqual(rc, 0)
        self.assertEqual(len(list(self.dir.glob("sravanam-*.dump.gpg"))), 15)
        # No partial ciphertext or plaintext is left behind.
        self.assertEqual(len(list(self.dir.iterdir())), 15)

    def test_rsync_failure_fails_but_keeps_local_copy(self):
        fake = FakeSubprocess(fail_on="rsync")
        rc = self.run_backup(fake, SRAVANAM_BACKUP_RSYNC_DEST="user@host:/tmp/backups/")

        self.assertNotEqual(rc, 0)
        files = list(self.dir.glob("sravanam-*.dump.gpg"))
        self.assertEqual(len(files), 1)
        self.assertGreater(files[0].stat().st_size, 0)

    def test_tiny_dump_is_rejected_before_encrypting(self):
        fake = FakeSubprocess(dump_bytes=b"x" * 10)
        rc = self.run_backup(fake)

        self.assertNotEqual(rc, 0)
        self.assertFalse(fake.ran("gpg"))
        self.assertEqual(list(self.dir.iterdir()), [])

    def test_pg_restore_list_failure_aborts_before_encrypting(self):
        fake = FakeSubprocess(fail_on="pg_restore")
        rc = self.run_backup(fake)

        self.assertNotEqual(rc, 0)
        self.assertFalse(fake.ran("gpg"))
        self.assertEqual(list(self.dir.iterdir()), [])

    def test_encrypt_uses_trust_model_always(self):
        fake = FakeSubprocess()
        self.run_backup(fake)

        # Find the gpg call and verify --trust-model always is present
        gpg_calls = [
            (cmd, kwargs) for cmd, kwargs in fake.calls if "gpg" in cmd
        ]
        self.assertGreater(len(gpg_calls), 0, "Expected at least one gpg call")

        # Check that --trust-model and always appear consecutively in the argv
        found = False
        for cmd, _ in gpg_calls:
            str_cmd = [str(part) for part in cmd]
            for i, arg in enumerate(str_cmd):
                if arg == "--trust-model" and i + 1 < len(str_cmd) and str_cmd[i + 1] == "always":
                    found = True
                    break
        self.assertTrue(found, "Expected --trust-model always in gpg argv")


if __name__ == "__main__":
    unittest.main()
