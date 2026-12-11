#!/usr/bin/env bash
# Build Sravanam.app on macOS. Needs only the Command Line Tools — no Xcode
# project, no signing identity: the app is ad-hoc signed, which is enough to run
# it on this Mac. Handing it to anyone else needs a Developer ID + notarisation.
#
#   ./build-mac.sh            # build into ./build/Sravanam.app
#   ./build-mac.sh --install   # build, then copy to /Applications and open it
set -euo pipefail

NAME="Sravanam"
BUNDLE_ID="ai.jkpadarthi.sravanam.mac"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$HERE/build"
APP="$BUILD/$NAME.app"

cd "$HERE"
mkdir -p "$BUILD"

echo "==> icon"
swiftc -O -o "$BUILD/make-icon" make-icon.swift
( cd "$BUILD" && ./make-icon )

echo "==> iconset"
ICONSET="$BUILD/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
# iconutil needs these exact names; each @2x is the next size up.
for spec in "16:16x16" "32:16x16@2x" "32:32x32" "64:32x32@2x" \
            "128:128x128" "256:128x128@2x" "256:256x256" "512:256x256@2x" \
            "512:512x512" "1024:512x512@2x"; do
  px="${spec%%:*}"
  out="${spec##*:}"
  sips -z "$px" "$px" "$BUILD/icon_1024.png" --out "$ICONSET/icon_${out}.png" >/dev/null
done

echo "==> bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Universal: the app is tiny, and "works on Intel too" is either true or a lie on
# the download page. One binary for both arches.
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -target "${arch}-apple-macos13.0" \
    -o "$BUILD/Sravanam-$arch" main.swift -framework Cocoa -framework WebKit
done
lipo -create -output "$APP/Contents/MacOS/$NAME" "$BUILD/Sravanam-arm64" "$BUILD/Sravanam-x86_64"
lipo -info "$APP/Contents/MacOS/$NAME"
cp Info.plist "$APP/Contents/Info.plist"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

echo "==> sign (ad-hoc)"
codesign --force --deep --sign - "$APP"
codesign --verify --verbose=2 "$APP" 2>&1 | tail -2

echo "==> built $APP"
# Gatekeeper runs an ad-hoc signed app from the local machine fine, but the
# quarantine flag from any download would block it — clear it defensively.
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true

if [ "${1:-}" = "--install" ]; then
  echo "==> installing to /Applications"
  rm -rf "/Applications/$NAME.app"
  cp -R "$APP" "/Applications/$NAME.app"
  xattr -dr com.apple.quarantine "/Applications/$NAME.app" 2>/dev/null || true
  open "/Applications/$NAME.app"
  echo "==> launched"
fi
