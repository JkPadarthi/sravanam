# Sravanam for macOS — a thin wrapper

A native shell around the web client: `WKWebView`, a real window, a Dock icon,
and a session that survives a relaunch. ~1.3 MB, no bundled library.

**Why not the Flutter app.** The Android player *is* native Android — Media3
behind `MethodChannel("sravanam/media")`. There is no such channel on macOS, so a
Flutter macOS build would draw a library that cannot play a single word. The web
client already plays, already carries the whole catalogue, and needs no second
player kept in step with the phone.

**Build** (Command Line Tools only — no Xcode project, no signing identity):

```bash
./build-mac.sh              # → build/Sravanam.app
./build-mac.sh --install    # build, copy to /Applications, launch it
```

The bundle is ad-hoc signed (`codesign -s -`), which is enough to run it locally.
Handing it to anyone else needs a Developer ID and notarisation.

**Icon** is generated, not committed: `make-icon.swift` draws శ్ర in Tiro Telugu —
the same face the site loads — at 1024², and `build-mac.sh` runs it through
`iconutil` into `AppIcon.icns`. Edit the Swift file, rerun, get a new icon.

**What it deliberately does not do:** offline downloads (that is the phone app),
media-key handling beyond what WebKit gives you, or its own copy of any content.
Everything inside the window comes from `https://sravanam.98487840.xyz`, so the
shell never needs rebuilding for content changes.

If the Mac ever becomes a primary listening device, the honest upgrade is a
`flutter create --platforms=macos .` target with a real AVPlayer backend — not a
thicker wrapper.
