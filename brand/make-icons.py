#!/usr/bin/env python3
"""Every Sravanam icon, derived from one file.

`brand/icon-1024.png` is the source of record — the macOS app icon, drawn by
`macos-wrapper/make-icon.swift`: a fir-green plate, a muted gold medallion, and
శ్ర in fine gold line work. This script carves the web favicons and the Android
launcher out of it, so the phone, the browser tab and the Dock cannot drift apart.

    python3 brand/make-icons.py

Two traps this script exists to avoid:

1. Android's adaptive icon is a BACKGROUND colour plus a FOREGROUND layer, and
   only the middle 66 % of that layer is guaranteed visible. Redrawing the glyph
   alone on flat green threw the medallion away and left a naked letterform — the
   artwork belongs in the foreground, not a reconstruction of it.
2. The foreground must sit inside the safe zone, so the medallion is scaled to
   the same 63 % of the canvas it occupies on the Mac plate (measured: 192…836 px
   across a 1024 plate). Under any launcher mask it reads as the Dock icon, which
   is the whole point.
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "brand" / "icon-1024.png"
WEB = ROOT / "web"
RES = ROOT / "mobile" / "android" / "app" / "src" / "main" / "res"

DARK = (22, 33, 30)  # the plate's own corner, used as the adaptive background
MEDALLION_RATIO = 0.63  # medallion diameter ÷ plate width, measured off the art
FEATHER = 10  # px of soft rim on the cut-out disc


def rounded(img: Image.Image, radius_ratio: float = 0.22) -> Image.Image:
    """A rounded square with transparent corners, for browsers that do not mask."""
    size = img.size[0]
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, size - 1, size - 1), radius=int(size * radius_ratio), fill=255
    )
    out = img.convert("RGBA")
    out.putalpha(mask)
    return out


def medallion(src: Image.Image) -> Image.Image:
    """The gold disc and glyph, cut out of the plate with a feathered rim."""
    side = src.size[0]
    radius = int(side * MEDALLION_RATIO / 2) + FEATHER
    mid = side // 2
    disc = src.crop((mid - radius, mid - radius, mid + radius, mid + radius)).convert("RGBA")

    d = disc.size[0]
    mask = Image.new("L", (d, d), 0)
    ImageDraw.Draw(mask).ellipse((0, 0, d - 1, d - 1), fill=255)
    mask = mask.filter(ImageFilter.GaussianBlur(FEATHER / 2))

    # The blur softens the whole disc, not just its rim, so put the interior back.
    solid = Image.new("L", (d, d), 0)
    inset = int(d * 0.10)
    ImageDraw.Draw(solid).ellipse((inset, inset, d - 1 - inset, d - 1 - inset), fill=255)
    disc.putalpha(Image.composite(solid, mask, solid))
    return disc


def write(img: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path, optimize=True)
    print(f"  {path.relative_to(ROOT)}  {img.size[0]}×{img.size[1]}  {path.stat().st_size:,} B")


def main() -> None:
    if not SOURCE.is_file():
        raise SystemExit(f"missing source icon: {SOURCE}")
    src = Image.open(SOURCE).convert("RGBA")
    if src.size != (1024, 1024):
        raise SystemExit(f"source must be 1024×1024, got {src.size}")

    print("web:")
    for size, name in ((32, "favicon-32.png"), (192, "icon-192.png"), (512, "icon-512.png")):
        write(rounded(src.resize((size, size), Image.Resampling.LANCZOS)), WEB / name)
    # iOS masks apple-touch-icons itself; pre-rounding it shows dark corners.
    write(src.resize((180, 180), Image.Resampling.LANCZOS), WEB / "apple-touch-icon.png")

    print("android launcher (full artwork, for pre-8.0 and unmasked launchers):")
    for density, px in (
        ("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)
    ):
        write(src.resize((px, px), Image.Resampling.LANCZOS), RES / f"mipmap-{density}" / "ic_launcher.png")

    print("android adaptive foreground (medallion + glyph, inside the safe zone):")
    disc = medallion(src)
    for density, px in (
        ("mdpi", 108), ("hdpi", 162), ("xhdpi", 216), ("xxhdpi", 324), ("xxxhdpi", 432)
    ):
        target = round(px * MEDALLION_RATIO)
        d = disc.resize((target, target), Image.Resampling.LANCZOS)
        canvas = Image.new("RGBA", (px, px), (0, 0, 0, 0))
        canvas.paste(d, ((px - target) // 2, (px - target) // 2), d)
        write(canvas, RES / f"mipmap-{density}" / "ic_launcher_foreground.png")

    print("\nremember: values/colors.xml ic_launcher_background must stay "
          f"#{DARK[0]:02X}{DARK[1]:02X}{DARK[2]:02X}")


if __name__ == "__main__":
    main()
