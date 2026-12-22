#!/usr/bin/env python3
"""Generate bitmap text and icon fonts for each supported display size.

The 454 px layout is the baseline. Each other size gets its own font atlas,
with glyph sizes scaled and rounded to whole pixels for 1:1 rendering.

Text uses Barlow Condensed. Icons use Material Symbols Outlined, as in Stitch,
instanced at the axes Stitch renders (weight 500, optical size 20, grade 0).
Icons are mapped to letters so they can be drawn with drawText and tinted
with setColor; source/fuseIcons.mc is generated with the mapping.

Requirements: fontbm (https://github.com/vladimirgamalyan/fontbm, on PATH or
in $FONTBM) and fontTools (pip install fonttools).

Usage:
  python3 tools/generate-fonts.py
  python3 tools/generate-fonts.py --subset-from 'MaterialSymbolsOutlined[FILL,GRAD,opsz,wght].ttf'
The second form refreshes the bundled icon subset after editing ICONS, using
the variable font from https://github.com/google/material-design-icons.
"""

import argparse
import copy
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

ROOT = Path(__file__).resolve().parent.parent
FONTS = ROOT / "resources" / "fonts"
DISPLAY_SIZES = (360, 390, 416, 454, 466)
ICON_SOURCE = FONTS / "MaterialSymbolsOutlined-subset.ttf"
ICON_MODULE = ROOT / "source" / "fuseIcons.mc"
UPPER = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
DIGITS = "0123456789"

# Sizes are FR970 pixels (326 ppi), sized for reading on the wrist rather than copied from Stitch CSS.
# (resource, source font, px, characters, tabular digits, letter-spacing px)
SPECS = [
    ("time", "BarlowCondensed-Bold.ttf", 132, DIGITS + ":", True, 0),
    ("metric", "BarlowCondensed-SemiBold.ttf", 40, DIGITS + ",.%-KM", True, 0),
    ("body", "BarlowCondensed-Medium.ttf", 28, UPPER + DIGITS + " :-\u00b7", True, 0),
    ("label", "BarlowCondensed-SemiBold.ttf", 22, UPPER + DIGITS + " -\u00b0", False, 1),
    ("widget_value", "BarlowCondensed-SemiBold.ttf", 34, DIGITS + ",.%-KM", True, 0),
    ("widget_label", "BarlowCondensed-SemiBold.ttf", 19, UPPER + DIGITS + " -%", False, 1),
]

# (resource, px): header icons (heart, alarm) and widget label icons.
ICON_SPECS = [("icons", 28), ("icons_small", 20)]
ICON_AXES = {"FILL": 0, "GRAD": 0, "opsz": 20, "wght": 500}
FILLED_ICONS = {"favorite"}

# (Monkey C constant, Material Symbols name, codepoint)
ICONS = [
    ("HEART", "favorite", 0xE87E),
    ("HRV", "monitor_heart", 0xEAA2),
    ("ALARM", "alarm", 0xE855),
    ("NOTIFICATIONS", "notifications", 0xE7F5),
    ("BLUETOOTH", "bluetooth", 0xE1A7),
    ("BLUETOOTH_OFF", "bluetooth_disabled", 0xE1A9),
    ("DO_NOT_DISTURB", "do_not_disturb_on", 0xF08F),
    ("BATTERY_FULL", "battery_full", 0xE1A5),
    ("BATTERY_6", "battery_6_bar", 0xF0A1),
    ("BATTERY_5", "battery_5_bar", 0xF0A0),
    ("BATTERY_4", "battery_4_bar", 0xF09F),
    ("BATTERY_3", "battery_3_bar", 0xF09E),
    ("BATTERY_2", "battery_2_bar", 0xF09D),
    ("BATTERY_1", "battery_1_bar", 0xF09C),
    ("BATTERY_0", "battery_0_bar", 0xEBDC),
    ("BATTERY_CHARGING", "battery_charging_full", 0xE1A3),
    ("STEPS", "directions_walk", 0xE536),
    ("RUN", "directions_run", 0xE566),
    ("CALORIES", "local_fire_department", 0xEF55),
    ("VO2", "pulmonology", 0xE124),
    ("FLOORS", "stairs", 0xF1A9),
    ("ACTIVE_MINUTES", "timer", 0xE425),
    ("BODY_BATTERY", "bolt", 0xEA0B),
    ("STRESS", "self_improvement", 0xEA78),
    ("SLEEP", "bedtime", 0xF159),
    ("SPO2", "spo2", 0xF6DB),
    ("RESPIRATION", "air", 0xEFD8),
    ("TEMPERATURE", "thermostat", 0xF076),
    ("ELEVATION", "landscape", 0xE564),
    ("DISTANCE", "straighten", 0xE41C),
    ("RECOVERY", "hourglass_top", 0xEA5B),
    ("CALENDAR", "event", 0xE878),
    ("SUNRISE", "wb_twilight", 0xE1C6),
    ("SUNNY", "sunny", 0xE81A),
    ("PARTLY_CLOUDY", "partly_cloudy_day", 0xF172),
    ("CLOUDY", "cloud", 0xF15C),
    ("RAIN", "rainy", 0xF176),
    ("SNOW", "weather_snowy", 0xE2CD),
    ("THUNDERSTORM", "thunderstorm", 0xEBDB),
    ("FOG", "foggy", 0xE818),
    ("HUMIDITY", "water_drop", 0xE798),
    ("NIGHT", "mode_night", 0xF036),
    ("LOAD", "speed", 0xE9E4),
]
ICON_LETTERS = UPPER + UPPER.lower()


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


def run_fontbm(fontbm: str, font_file: Path, output: Path, name: str, size: int, chars: str, tracking: int) -> str:
    codes = ",".join(str(ord(c)) for c in sorted(set(chars)))
    subprocess.run([
        fontbm, "--font-file", str(font_file), "--output", str(output / name),
        "--font-size", str(size), "--chars", codes, "--data-format", "txt",
        "--texture-name-suffix", "none", "--background-color", "0,0,0",
        "--spacing-horiz", "1", "--spacing-vert", "1", "--max-texture-count", "1",
        "--texture-size", "64x64,128x64,128x128,256x128,256x256,512x256,512x512",
    ], check=True)
    return exact_advances((output / f"{name}.fnt").read_text(), font_file, size, tracking)


def subset_icons(full_font: Path) -> None:
    options = subset.Options()
    options.layout_features = []
    options.notdef_outline = True
    font = TTFont(full_font)
    subsetter = subset.Subsetter(options)
    subsetter.populate(unicodes=[code for _, _, code in ICONS])
    subsetter.subset(font)
    font.save(ICON_SOURCE)


def icon_font(target: Path) -> None:
    source = TTFont(ICON_SOURCE)
    font = instancer.instantiateVariableFont(copy.deepcopy(source), ICON_AXES)
    filled = instancer.instantiateVariableFont(source, {**ICON_AXES, "FILL": 1})
    cmap = font.getBestCmap()
    for _, name, code in ICONS:
        if name in FILLED_ICONS:
            font["glyf"][cmap[code]] = filled["glyf"][cmap[code]]
    for table in font["cmap"].tables:
        if table.isUnicode():
            table.cmap = {ord(letter): cmap[code] for letter, (_, _, code) in zip(ICON_LETTERS, ICONS)}
    font.save(target)


def align_icon_box(text: str, size: int) -> str:
    # Stitch draws each icon in a 1em box whose bottom is the baseline, so make
    # the line top the top of the em box: drawText(x, y) then fills (x, y, size, size).
    base = int(re.search(r"base=(\d+)", text).group(1))
    text = re.sub(r"yoffset=(-?\d+)", lambda m: f"yoffset={int(m.group(1)) - (base - size)}", text)
    return re.sub(r"lineHeight=\d+ base=\d+", f"lineHeight={size} base={size}", text)


def write_icon_module() -> None:
    lines = [
        "// Generated by tools/generate-fonts.py. Letters index Rez.Fonts.Icons and IconsSmall.",
        "module Icons {",
    ]
    lines += [f'    const {constant} = "{letter}"; // {name}'
              for letter, (constant, name, _) in zip(ICON_LETTERS, ICONS)]
    lines.append("}")
    ICON_MODULE.write_text("\n".join(lines) + "\n")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--subset-from", type=Path, help="full Material Symbols Outlined variable font")
    args = parser.parse_args()
    if len(ICONS) > len(ICON_LETTERS):
        sys.exit("too many icons for the letter mapping")
    fontbm = os.environ.get("FONTBM") or shutil.which("fontbm")
    if not fontbm:
        sys.exit("fontbm not found: put it on PATH or set FONTBM")
    if args.subset_from:
        subset_icons(args.subset_from)

    with tempfile.TemporaryDirectory() as temp:
        icons = Path(temp) / "icons.ttf"
        icon_font(icons)
        for display in DISPLAY_SIZES:
            output = FONTS if display == 454 else ROOT / f"resources-round-{display}x{display}" / "fonts"
            output.mkdir(parents=True, exist_ok=True)
            if display != 454:
                shutil.copyfile(FONTS / "fonts.xml", output / "fonts.xml")
            for name, source, base_size, chars, tabular, tracking in SPECS:
                size = round(base_size * display / 454)
                font_file = FONTS / source
                if tabular:
                    font_file = Path(temp) / f"{name}.ttf"
                    freeze_tabular(FONTS / source, font_file)
                (output / f"{name}.fnt").write_text(
                    run_fontbm(fontbm, font_file, output, name, size, chars, tracking)
                )
                print(f"{display} {name}: {source} {size}px, tracking {tracking}px")

            for name, base_size in ICON_SPECS:
                size = round(base_size * display / 454)
                text = run_fontbm(fontbm, icons, output, name, size, ICON_LETTERS[:len(ICONS)], 0)
                (output / f"{name}.fnt").write_text(align_icon_box(text, size))
                print(f"{display} {name}: Material Symbols {size}px, {len(ICONS)} icons")
    write_icon_module()


if __name__ == "__main__":
    main()
