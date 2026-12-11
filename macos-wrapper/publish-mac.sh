#!/usr/bin/env bash
# Publish the built Mac app to the site, the same way publish-apk.py does for
# Android: the binary lives on the host, the repo only holds the code that
# serves it.
#
#   ./publish-mac.sh                    # build/Sravanam.app → the site
#   ./publish-mac.sh --notes "what changed"
#
# `ditto` rather than `zip`: it preserves the .app bundle's extended attributes
# and code signature, so the app still launches after unzipping.
set -euo pipefail

HOST="${APK_HOST:-abhi}"
REMOTE_DIR="${APK_REMOTE_DIR:-/home/Bunny/Hermes/data/sravanam/apk}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="$HERE/build/Sravanam.app"

NOTES=""
if [ "${1:-}" = "--notes" ]; then NOTES="${2:-}"; fi

[ -d "$APP" ] || { echo "no build at $APP — run ./build-mac.sh first" >&2; exit 1; }

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" \
  "$APP/Contents/Info.plist")
ZIP="$HERE/build/sravanam-mac.zip"

echo "==> packing $(basename "$APP") v$VERSION"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

SHA=$(shasum -a 256 "$ZIP" | cut -d' ' -f1)
SIZE=$(stat -f%z "$ZIP")
BUILT=$(date -Iseconds)
MANIFEST="$HERE/build/mac.json"
cat > "$MANIFEST" <<JSON
{
  "version": "$VERSION",
  "size_bytes": $SIZE,
  "sha256": "$SHA",
  "built_at": "$BUILT",
  "notes": "$NOTES"
}
JSON

printf "    %.1f MB  sha256 %s…\n" "$(echo "$SIZE / 1048576" | bc -l)" "${SHA:0:16}"

echo "==> publishing to $HOST:$REMOTE_DIR"
ssh "$HOST" "mkdir -p $REMOTE_DIR"
scp -q "$ZIP" "$HOST:$REMOTE_DIR/sravanam-mac.zip"
scp -q "$MANIFEST" "$HOST:$REMOTE_DIR/mac.json"

# Read the bytes back: a truncated zip unzips to a broken .app, and the failure
# surfaces as "Sravanam is damaged" on the listener's Mac.
REMOTE_SHA=$(ssh "$HOST" "sha256sum $REMOTE_DIR/sravanam-mac.zip" | cut -d' ' -f1)
if [ "$REMOTE_SHA" != "$SHA" ]; then
  echo "remote sha256 mismatch: ${REMOTE_SHA:0:16}… != ${SHA:0:16}…" >&2
  exit 1
fi

echo "    sha256 verified on host"
echo "    served at /app/download/mac and /app/mac/release"
