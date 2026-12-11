#!/usr/bin/env python3
"""Publish a built APK to the site so anyone can install it.

    python3 scripts/publish-apk.py ~/Downloads/sravanam-v1.8.0.apk \
        --notes "Now Playing takes its backdrop from the cover art"

Copies the binary to the host's durable APK dir and writes `apk.json` beside
it. The API serves both (`/app/download`, `/app/release`); the dir is mounted
read-only, so no restart is needed after publishing.

Why the binary is not in git: 19 MB per version, forever, in history. Git holds
the code that serves it; the host holds the artifact.

The APK dir must be the same path compose mounts (`APK_HOST_DIR`, default
`/home/Bunny/Hermes/data/sravanam/apk` on abhi).
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import os
import re
import subprocess
import sys
import zipfile
from pathlib import Path

HOST = os.environ.get("APK_HOST", "abhi")
REMOTE_DIR = os.environ.get(
    "APK_REMOTE_DIR", "/home/Bunny/Hermes/data/sravanam/apk"
)
APK_NAME = "sravanam.apk"


def version_of(apk: Path) -> str:
    """versionName straight out of the binary AndroidManifest.

    Read from the APK, not from pubspec: publishing proves what is *in* the
    file, and a build script that named the file wrongly then fails here
    instead of on someone's phone.
    """
    with zipfile.ZipFile(apk) as z:
        raw = z.read("AndroidManifest.xml")
    for run in re.findall(rb"(?:[\x20-\x7e]\x00){3,}", raw):
        s = run.decode("utf-16-le")
        if re.fullmatch(r"\d+\.\d+\.\d+", s):
            return s
    raise SystemExit("no versionName found — is this actually an APK?")


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("apk")
    ap.add_argument("--notes", default="", help="one line shown on the download page")
    args = ap.parse_args()

    apk = Path(args.apk).expanduser().resolve()
    if not apk.is_file():
        raise SystemExit(f"no such file: {apk}")
    if not zipfile.is_zipfile(apk):
        raise SystemExit(f"not a zip/apk: {apk}")

    version = version_of(apk)
    digest = sha256(apk)
    size = apk.stat().st_size
    manifest = {
        "version": version,
        "size_bytes": size,
        "sha256": digest,
        "built_at": dt.datetime.now().astimezone().isoformat(timespec="seconds"),
        "notes": args.notes,
    }

    tmp = Path(os.environ.get("TMPDIR", "/tmp")) / "sravanam-apk.json"
    tmp.write_text(json.dumps(manifest, indent=2))

    print(f"==> publishing sravanam v{version} ({size / 1048576:.1f} MB) to {HOST}:{REMOTE_DIR}")
    subprocess.run(["ssh", HOST, f"mkdir -p {REMOTE_DIR}"], check=True)
    subprocess.run(
        ["scp", "-q", str(apk), f"{HOST}:{REMOTE_DIR}/{APK_NAME}"], check=True
    )
    subprocess.run(
        ["scp", "-q", str(tmp), f"{HOST}:{REMOTE_DIR}/apk.json"], check=True
    )

    # Read the bytes back. scp exiting 0 does not prove the file arrived
    # intact, and a truncated APK fails to install with a message that blames
    # the listener's phone.
    remote = subprocess.run(
        ["ssh", HOST, f"sha256sum {REMOTE_DIR}/{APK_NAME}"],
        check=True,
        capture_output=True,
        text=True,
    ).stdout.split()[0]
    if remote != digest:
        sys.exit(f"remote sha256 mismatch: {remote[:12]}… != {digest[:12]}…")

    print(f"    sha256 verified on host: {digest[:16]}…")
    print("    served at /app/download and /app/release")
    print("    if the mount is new, redeploy once so compose picks it up")


if __name__ == "__main__":
    main()
