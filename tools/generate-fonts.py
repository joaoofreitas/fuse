#!/usr/bin/env python3
"""Generate the FR970 bitmap fonts from Barlow Condensed with fontbm.

Sizes come from the Stitch design, which renders the 454 px watch display at
392 CSS px, so every CSS size is multiplied by 454 / 392 and rounded to whole
device pixels. Glyphs are rendered 1:1 at that size and are never scaled.

Requirements: fontbm (https://github.com/vladimirgamalyan/fontbm, on PATH or
in $FONTBM) and fontTools (pip install fonttools).

Usage: python3 tools/generate-fonts.py
"""

import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parent.parent
FONTS = ROOT / "resources" / "fonts"
STITCH_SCALE = 454 / 392
UPPER = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
DIGITS = "0123456789"

# (resource, source font, Stitch CSS px, characters, tabular digits, Stitch letter-spacing CSS px)
SPECS = [
    ("time", "BarlowCondensed-Bold.ttf", 88, DIGITS + ":", True, 0.0),
    ("metric", "BarlowCondensed-SemiBold.ttf", 22, DIGITS + ",-KM", True, 0.0),
    ("body", "BarlowCondensed-Medium.ttf", 14, UPPER + DIGITS + " :-", True, 0.1),
    ("label", "BarlowCondensed-SemiBold.ttf", 12, UPPER + DIGITS + " -", False, 0.8),
]


def freeze_tabular(source: Path, target: Path) -> None:
    # FreeType does not apply OpenType features, so map digits to their .tf glyphs.
    font = TTFont(source)
    order = set(font.getGlyphOrder())
    names = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
    for table in font["cmap"].tables:
        if table.isUnicode():
            for digit, name in zip(DIGITS, names):
                if ord(digit) in table.cmap and f"{name}.tf" in order:
                    table.cmap[ord(digit)] = f"{name}.tf"
    font.save(target)


def exact_advances(text: str, font_file: Path, size: int, tracking: int) -> str:
    # fontbm rounds hinted advances up (FT_CEIL), which makes small text too wide;
    # use the design advance rounded to the nearest pixel, plus letter-spacing.
    font = TTFont(font_file)
    cmap = font.getBestCmap()
    metrics = font["hmtx"]
    scale = size / font["head"].unitsPerEm

    def advance(match: re.Match) -> str:
        width = metrics[cmap[int(match.group(1))]][0]
        return f"{match.group(0).split('xadvance=')[0]}xadvance={round(width * scale) + tracking}"

    return re.sub(r"char id=(\d+)\s.*?xadvance=-?\d+", advance, text)


def main() -> None:
    fontbm = os.environ.get("FONTBM") or shutil.which("fontbm")
    if not fontbm:
        sys.exit("fontbm not found: put it on PATH or set FONTBM")
    with tempfile.TemporaryDirectory() as temp:
        for name, source, css_size, chars, tabular, css_tracking in SPECS:
            font_file = FONTS / source
            if tabular:
                font_file = Path(temp) / f"{name}.ttf"
                freeze_tabular(FONTS / source, font_file)
            size = round(css_size * STITCH_SCALE)
            tracking = round(css_tracking * STITCH_SCALE)
            codes = ",".join(str(ord(c)) for c in sorted(set(chars)))
            subprocess.run([
                fontbm, "--font-file", str(font_file), "--output", str(FONTS / name),
                "--font-size", str(size), "--chars", codes, "--data-format", "txt",
                "--texture-name-suffix", "none", "--background-color", "0,0,0",
                "--spacing-horiz", "1", "--spacing-vert", "1", "--max-texture-count", "1",
                "--texture-size", "64x64,128x64,128x128,256x128,256x256,512x256,512x512",
            ], check=True)
            descriptor = FONTS / f"{name}.fnt"
            descriptor.write_text(exact_advances(descriptor.read_text(), font_file, size, tracking))
            print(f"{name}: {source} {css_size}px -> {size}px, tracking {tracking}px")


if __name__ == "__main__":
    main()
