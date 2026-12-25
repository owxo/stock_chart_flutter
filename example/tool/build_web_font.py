"""Refresh localized UI and issuer-name glyphs with fonttools 4.60.2.

Run python3 example/tool/build_web_font.py after changing chart or example text.
For offline regeneration, pass the original TTFs in SC, KR, Thai, Arabic,
Devanagari, Hebrew, Noto Sans Regular order.
"""

import argparse
import hashlib
import io
from pathlib import Path
from urllib.request import urlopen

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

EXAMPLE = Path(__file__).resolve().parents[1]
FONTS = EXAMPLE / "assets/fonts"
# Noto Sans SC and KR 2.004 share the copyright and license in OFL.txt.
BASE = ("https://raw.githubusercontent.com/google/fonts/"
        "2894aab31764f10f29c421bdfd2340d3b382d384/ofl/")
SC_SHA256 = "a3041811a78c361b1de50f953c805e0244951c21c5bd412f7232ef0d899af0da"
KR_SHA256 = "194018e6b2b293a7964f037b25c0249ce1418bc9ab3c971060a03aa57861e252"
THAI_SHA256 = "db2bc1c62fae2df814edff7705ddb560d47d742274ed9947b7ddf1a6cb1c17b6"
ARABIC_SHA256 = "0034c0191a40ff93d03409e666be59c1dbb5b7a54f0e300a864b588ba850ad5b"
DEVANAGARI_SHA256 = "02b053e964463622c753f474918846343eb45407545eeb9ed517ac0136ab211b"
HEBREW_SHA256 = "7e197d232e50491826862c0d8e2b39cd12a9ce0edc2c5a0d60d0e9bb9fb856f5"
GREEK_SHA256 = "a3c4b14201354e76f360300cccf688162280b90ea1639092f1e76706a040fab4"


def issuer_codepoints():
    # Company names arrive after startup. Bundle both levels of GB 2312
    # Han characters and its CJK punctuation/fullwidth rows with the UI.
    # Keep Latin text and digits in Flutter's default font.
    for row in (0xA1, 0xA3, *range(0xB0, 0xF8)):
        for column in range(0xA1, 0xFF):
            # A few positions in the first level are unassigned.
            char = bytes((row, column)).decode("gb2312", errors="ignore")
            if char and ord(char) >= 0x3000:
                yield ord(char)


def build_subset(source, family, digest, codepoints, output):
    complex_script = family not in ("NotoSansSC", "NotoSansKR")
    if source:
        data = source.read_bytes()
    else:
        axes = "wdth,wght" if complex_script else "wght"
        filename = ("NotoSans-Regular.ttf" if family == "NotoSans"
                    else f"{family}%5B{axes}%5D.ttf")
        url = f"{BASE}{family.lower()}/{filename}"
        with urlopen(url, timeout=60) as response:
            data = response.read()
    if hashlib.sha256(data).hexdigest() != digest:
        raise SystemExit(f"Unexpected {family} font. Check the revision and license.")
    font = TTFont(io.BytesIO(data), recalcTimestamp=False)
    # Neither source has the small disclosure triangles. Use the corresponding
    # full-size triangle outlines so these controls also render offline.
    for table in font["cmap"].tables:
        if table.isUnicode():
            for small, regular in (("▴", "▲"), ("▾", "▼")):
                if ord(regular) in table.cmap:
                    table.cmap.setdefault(ord(small), table.cmap[ord(regular)])
    options = subset.Options()
    options.name_IDs = ["*"]  # Preserve copyright and license metadata.
    # Keep joining forms, substitutions and mark positioning for Arabic,
    # Thai, Devanagari and Hebrew, including glyphs without their own codepoint.
    options.layout_features = ["*"] if complex_script else []
    subsetter = subset.Subsetter(options=options)
    subsetter.populate(unicodes=codepoints.intersection(font.getBestCmap()))
    subsetter.subset(font)
    if "fvar" in font:
        axes = {axis.axisTag: axis.defaultValue for axis in font["fvar"].axes}
        axes["wght"] = 400
        instantiateVariableFont(font, axes, inplace=True, updateFontNames=not complex_script)
    font.save(output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sc_source", type=Path, nargs="?")
    parser.add_argument("kr_source", type=Path, nargs="?")
    parser.add_argument("thai_source", type=Path, nargs="?")
    parser.add_argument("arabic_source", type=Path, nargs="?")
    parser.add_argument("devanagari_source", type=Path, nargs="?")
    parser.add_argument("hebrew_source", type=Path, nargs="?")
    parser.add_argument("greek_source", type=Path, nargs="?")
    parser.add_argument("--check", action="store_true", help="check coverage offline")
    args = parser.parse_args()
    ui = {
        ord(char)
        for root in (EXAMPLE / "lib", EXAMPLE.parent / "lib")
        for path in root.rglob("*.dart")
        for char in path.read_text(encoding="utf-8")
        if not char.isascii()
    }
    codepoints = ui.union(issuer_codepoints())
    # Use one font for Greek letters with and without tonos. The CJK fonts
    # only cover unaccented Greek. SC includes kana and KR covers Hangul.
    greek = {cp for cp in ui if 0x0370 <= cp <= 0x03FF or 0x1F00 <= cp <= 0x1FFF}
    missing = codepoints.copy()
    total_bytes = 0
    for source, family, digest, filename in (
        (args.greek_source, "NotoSans", GREEK_SHA256, "ChartGreek.ttf"),
        (args.sc_source, "NotoSansSC", SC_SHA256, "ChartChinese.ttf"),
        (args.kr_source, "NotoSansKR", KR_SHA256, "ChartKorean.ttf"),
        (args.thai_source, "NotoSansThai", THAI_SHA256, "ChartThai.ttf"),
        (args.arabic_source, "NotoSansArabic", ARABIC_SHA256, "ChartArabic.ttf"),
        (args.devanagari_source, "NotoSansDevanagari", DEVANAGARI_SHA256, "ChartDevanagari.ttf"),
        (args.hebrew_source, "NotoSansHebrew", HEBREW_SHA256, "ChartHebrew.ttf"),
    ):
        output = FONTS / filename
        if not args.check:
            build_subset(source, family, digest, greek if family == "NotoSans" else missing, output)
        with TTFont(output) as font:
            if family == "NotoSans" and not greek.issubset(font.getBestCmap()):
                raise SystemExit(f"{filename} does not cover the Greek UI text")
            missing.difference_update(font.getBestCmap())
            if family not in ("NotoSansSC", "NotoSansKR"):
                if "GSUB" not in font or "GPOS" not in font:
                    raise SystemExit(f"{filename} lacks required shaping tables")
        total_bytes += output.stat().st_size
    if missing:
        sample = "".join(map(chr, sorted(missing)[:30]))
        raise SystemExit(f"Missing {len(missing)} glyphs, including {sample}")
    print(f"{len(codepoints)} characters covered, including {len(ui)} UI characters, "
          f"in {total_bytes} bytes")


if __name__ == "__main__":
    main()
