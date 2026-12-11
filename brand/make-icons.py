#!/usr/bin/env python3
"""Every Sravanam icon, derived from one file.

`brand/icon-1024.png` is the source of record — the macOS app icon, drawn by
`macos-wrapper/make-icon.swift` (శ్ర in Tiro Telugu on the app's own fir green).
This script carves the web favicons and the Android launcher out of it, so the
phone, the browser tab and the Dock cannot drift apart.

    python3 brand/make-icons.py

Android needs two different things and getting them confused is why adaptive
icons look wrong: the legacy `ic_launcher.png` is the whole artwork, while
`ic_launcher_foreground.png` is the glyph alone on transparency, sized to sit
inside the 66 % safe zone the launcher may crop to.
"""

from __future__ import annotations

import io
from pathlib import Path

from fontTools.ttLib import TTFont
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "brand" / "icon-1024.png"
WEB = ROOT / "web"
RES = ROOT / "mobile" / "android" / "app" / "src" / "main" / "res"
TELUGU_WOFF2 = WEB / "fonts" / "anek-telugu.woff2"

GOLD = (244, 179, 61, 255)  # --accent
DARK = (22, 33, 30, 255)  # --surface, the icon's own background family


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


def telugu_font(px: int) -> ImageFont.FreeTypeFont:
    """The site's own Telugu face, converted out of woff2 once."""
    ttf = TTFont(str(TELUGU_WOFF2))
    ttf.flavor = None  # drop the woff2 wrapper so PIL can read it
    buf = io.BytesIO()
    ttf.save(buf)
    buf.seek(0)
    return ImageFont.truetype(buf, px)


def write(img: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path, optimize=True)
    print(f"  {path.relative_to(ROOT)}  {img.size[0]}×{img.size[1]}  {path.stat().st_size:,} B")


def glyph_image(canvas_px: int, fill_ratio: float) -> Image.Image:
    """The శ్ర glyph alone, centred on its INK and scaled to `fill_ratio`.

    PIL anchors text on font metrics, which for Telugu puts the ink well above
    centre — the first pass landed high and clipped the safe zone. Rendering big,
    cropping to the ink box and pasting by that box centres it properly.
    """
    work = 1024
    canvas = Image.new("RGBA", (work, work), (0, 0, 0, 0))
    ImageDraw.Draw(canvas).text(
        (work / 2, work / 2), "శ్ర", font=telugu_font(int(work * 0.88)), fill=GOLD, anchor="mm"
    )
    ink = canvas.getbbox()
    if ink is None:
        raise SystemExit("the Telugu glyph rendered empty — is the font in the repo?")
    glyph = canvas.crop(ink)

    longest = max(glyph.size)
    scale = (canvas_px * fill_ratio) / longest
    glyph = glyph.resize(
        (max(1, round(glyph.width * scale)), max(1, round(glyph.height * scale))),
        Image.Resampling.LANCZOS,
    )
    out = Image.new("RGBA", (canvas_px, canvas_px), (0, 0, 0, 0))
    out.paste(glyph, ((canvas_px - glyph.width) // 2, (canvas_px - glyph.height) // 2), glyph)
    return out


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

    print("android launcher (full artwork):")
    for density, px in (
        ("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)
    ):
        write(src.resize((px, px), Image.Resampling.LANCZOS), RES / f"mipmap-{density}" / "ic_launcher.png")

    print("android adaptive foreground (glyph only, inside the safe zone):")
    for density, px in (
        ("mdpi", 108), ("hdpi", 162), ("xhdpi", 216), ("xxhdpi", 324), ("xxxhdpi", 432)
    ):
        # 58 % still clears the 66 % safe zone a launcher may crop to, with more presence.
        write(glyph_image(px, 0.58), RES / f"mipmap-{density}" / "ic_launcher_foreground.png")

    print("\nremember: values/colors.xml ic_launcher_background must match DARK "
          f"#{DARK[0]:02X}{DARK[1]:02X}{DARK[2]:02X}")


if __name__ == "__main__":
    main()
