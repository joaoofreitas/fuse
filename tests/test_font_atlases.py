import re
import struct
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
SIZES = (360, 390, 416, 454, 466)
BASE = ROOT / "resources" / "fonts"


def atlas(size):
    return BASE if size == 454 else ROOT / f"resources-round-{size}x{size}" / "fonts"


def read_font(folder, filename):
    text = (folder / filename).read_text()
    size = abs(int(re.search(r"\bsize=(-?\d+)", text).group(1)))
    glyphs = [
        tuple(map(int, match.groups()))
        for match in re.finditer(
            r"char id=(\d+)\s+x=(\d+)\s+y=(\d+)\s+width=(\d+)\s+height=(\d+)", text
        )
    ]
    return size, glyphs


class FontAtlasTests(unittest.TestCase):
    def test_native_atlases_have_matching_glyphs_and_valid_bounds(self):
        declarations = ET.parse(BASE / "fonts.xml").getroot()
        for declaration in declarations:
            filename = declaration.attrib["filename"]
            original_size, original_glyphs = read_font(BASE, filename)
            for display in SIZES:
                with self.subTest(font=filename, display=display):
                    folder = atlas(display)
                    size, glyphs = read_font(folder, filename)
                    self.assertEqual(size, round(original_size * display / 454))
                    self.assertEqual([g[0] for g in glyphs], [g[0] for g in original_glyphs])
                    self.assertGreater(len(glyphs), 0)
                    image = (folder / filename.replace(".fnt", ".png")).read_bytes()
                    self.assertEqual(image[:8], b"\x89PNG\r\n\x1a\n")
                    width, height = struct.unpack(">II", image[16:24])
                    for _, x, y, glyph_width, glyph_height in glyphs:
                        self.assertLessEqual(x + glyph_width, width)
                        self.assertLessEqual(y + glyph_height, height)

    def test_screen_overrides_declare_same_font_ids(self):
        base = [(entry.attrib["id"], entry.attrib["filename"])
                for entry in ET.parse(BASE / "fonts.xml").getroot()]
        for display in SIZES:
            with self.subTest(display=display):
                entries = [(entry.attrib["id"], entry.attrib["filename"])
                           for entry in ET.parse(atlas(display) / "fonts.xml").getroot()]
                self.assertEqual(entries, base)


if __name__ == "__main__":
    unittest.main()
