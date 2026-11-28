#!/usr/bin/env bash
# Build the Sravanam Flutter client on jengas (x86_64 WSL2) and fetch the APK.
#
#   ./mobile/build-apk.sh              # release APKs (what you sideload) + the AAB
#   ./mobile/build-apk.sh --debug      # debug build, for flutter logs
#
# The .aab is what Google Play takes; the APKs are what you install by hand.
#
# iOS needs macOS: run `flutter build ios` from the MacBook Air, which is why the
# Dart code lives here and the platform folders are generated per host.
set -euo pipefail

HOST="${HOST:-jaswanth@100.99.54.8}"
REMOTE="${REMOTE:-build/sravanam-mobile}"
MODE="${1:-release}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOWNLOADS="${HOME}/Downloads"

echo "==> syncing mobile/ to $HOST:~/$REMOTE"
# android/local.properties holds the SDK paths and is generated per host, so it is
# excluded (and, because rsync protects excluded files from --delete, left alone).
rsync -a --delete \
  --exclude 'build/' --exclude '.dart_tool/' --exclude '.idea/' \
  --exclude 'android/.gradle/' --exclude 'android/local.properties' \
  --exclude 'ios/Pods/' --exclude '*.iml' \
  "$HERE/" "$HOST:$REMOTE/"

if [ "$MODE" = "--debug" ]; then
  FLAGS="--debug --split-per-abi"
  OUT_NAME="app-arm64-v8a-debug.apk"
  LOCAL="sravanam-debug-arm64.apk"
else
  # --no-shrink: R8 renaming hid the very facts we needed while debugging the
  # blank screen (was MainActivity really extending AudioServiceActivity?), and
  # shrinking saves almost nothing on an app this small. Keep the dex readable.
  FLAGS="--release --no-shrink --split-per-abi"
  OUT_NAME="app-arm64-v8a-release.apk"
  LOCAL="sravanam-arm64.apk"
fi

echo "==> building ($FLAGS)"
ssh "$HOST" "rm -f ~/sravanam-build.log; cd ~/$REMOTE && setsid nohup env \
    PATH=\$HOME/flutter/bin:\$HOME/android-build/tools/jdk17/bin:\$PATH \
    JAVA_HOME=\$HOME/android-build/tools/jdk17 \
    ANDROID_HOME=\$HOME/android-build/sdk \
    ANDROID_SDK_ROOT=\$HOME/android-build/sdk \
    flutter build apk $FLAGS > ~/sravanam-build.log 2>&1 < /dev/null & \
  for i in \$(seq 1 180); do sleep 5; \
    grep -q 'Built build/app/outputs' ~/sravanam-build.log && break; \
    grep -qE 'FAILURE|Gradle task assemble.* failed|Error: ' ~/sravanam-build.log && break; \
  done; tail -8 ~/sravanam-build.log"

# A failed Gradle run leaves the PREVIOUS apk in build/outputs, so trust the log,
# never the presence of a file — otherwise an old binary ships under a new version.
if ! ssh "$HOST" "grep -q 'Built build/app/outputs' ~/sravanam-build.log"; then
  echo "!! BUILD FAILED — refusing to fetch a stale APK" >&2
  ssh "$HOST" "grep -E '^e: |error:|What went wrong' ~/sravanam-build.log | head -25" >&2 || true
  exit 1
fi

echo "==> fetching APK"
mkdir -p "$DOWNLOADS"
scp -q "$HOST:~/$REMOTE/build/app/outputs/flutter-apk/$OUT_NAME" "$DOWNLOADS/$LOCAL"

VERSION="$(grep -m1 '^version:' "$HERE/pubspec.yaml" | sed 's/version: *//; s/+.*//')"
# Check the binary before it is given a release name: naming it first is how a
# mismatched APK ends up sitting in ~/Downloads looking shippable.
ACTUAL="$(ssh "$HOST" "\$HOME/android-build/sdk/build-tools/36.0.0/aapt2 dump badging \
  ~/$REMOTE/build/app/outputs/flutter-apk/$OUT_NAME 2>/dev/null | sed -n \"s/.*versionName='\([^']*\)'.*/\1/p\" | head -1")"
if [ -z "$ACTUAL" ]; then
  echo "!! could not read versionName from the APK — refusing to name it" >&2
  exit 1
fi
if [ "$ACTUAL" != "$VERSION" ]; then
  echo "!! APK reports versionName '$ACTUAL' but pubspec says '$VERSION' — not shipping" >&2
  exit 1
fi
NAMED="$DOWNLOADS/sravanam-v${VERSION}.apk"
cp -f "$DOWNLOADS/$LOCAL" "$NAMED"

ls -lh "$NAMED"

# ---- Play Store artifact ----
if [ "$MODE" != "--debug" ]; then
  echo "==> building appbundle"
  ssh "$HOST" "rm -f ~/sravanam-bundle.log; cd ~/$REMOTE && setsid nohup env \\
      PATH=\$HOME/flutter/bin:\$HOME/android-build/tools/jdk17/bin:\$PATH \\
      JAVA_HOME=\$HOME/android-build/tools/jdk17 \\
      ANDROID_HOME=\$HOME/android-build/sdk \\
      ANDROID_SDK_ROOT=\$HOME/android-build/sdk \\
      PLAY_SIGNING=1 flutter build appbundle --release --no-shrink > ~/sravanam-bundle.log 2>&1 < /dev/null & \\
    for i in \$(seq 1 180); do sleep 5; \\
      grep -q 'Built build/app/outputs' ~/sravanam-bundle.log && break; \\
      grep -qE 'FAILURE|Error: ' ~/sravanam-bundle.log && break; \\
    done; tail -4 ~/sravanam-bundle.log"
  if ssh "$HOST" "grep -q 'Built build/app/outputs/bundle' ~/sravanam-bundle.log"; then
    scp -q "$HOST:~/$REMOTE/build/app/outputs/bundle/release/app-release.aab" \
      "$DOWNLOADS/sravanam-v${VERSION}.aab"
    ls -lh "$DOWNLOADS/sravanam-v${VERSION}.aab"
  else
    echo "!! AAB BUILD FAILED (the APK above is still fine, the bundle is not)" >&2
    ssh "$HOST" "grep -E '^e: |error:|What went wrong' ~/sravanam-bundle.log | head -20" >&2 || true
    # A stale bundle left under this version's name is what gets uploaded to Play.
    rm -f "$DOWNLOADS/sravanam-v${VERSION}.aab"
    exit 1
  fi
fi

echo "==> install: adb install -r $NAMED"
