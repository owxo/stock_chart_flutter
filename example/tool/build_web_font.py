"""Refresh Chinese UI and issuer-name glyphs with fonttools 4.60.2.

Run python3 example/tool/build_web_font.py after adding Chinese UI text.
Pass the original TTF as an optional argument to regenerate offline.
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
OUTPUT = EXAMPLE / "assets/fonts/ChartChinese.ttf"
# Noto Sans SC 2.004. The upstream license accompanies the subset in OFL.txt.
URL = ("https://raw.githubusercontent.com/google/fonts/"
       "2894aab31764f10f29c421bdfd2340d3b382d384/ofl/notosanssc/"
       "NotoSansSC%5Bwght%5D.ttf")
SHA256 = "a3041811a78c361b1de50f953c805e0244951c21c5bd412f7232ef0d899af0da"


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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, nargs="?")
    parser.add_argument("--check", action="store_true", help="check coverage offline")
    args = parser.parse_args()
    ui = {
        ord(char)
        for root in (EXAMPLE / "lib", EXAMPLE.parent / "lib")
        for path in root.rglob("*.dart")
        for char in path.read_text(encoding="utf-8")
        if ord(char) >= 0x3000
    }
    codepoints = ui.union(issuer_codepoints())
    if not args.check:
        if args.source:
            data = args.source.read_bytes()
        else:
            with urlopen(URL, timeout=60) as response:
                data = response.read()
        if hashlib.sha256(data).hexdigest() != SHA256:
            raise SystemExit("Unexpected source font. Check the revision and license.")
        font = TTFont(io.BytesIO(data), recalcTimestamp=False)
        options = subset.Options()
        options.name_IDs = ["*"]  # Preserve copyright and license metadata.
        options.layout_features = []
        subsetter = subset.Subsetter(options=options)
        subsetter.populate(unicodes=codepoints)
        subsetter.subset(font)
        instantiateVariableFont(font, {"wght": 400}, inplace=True, updateFontNames=True)
        font.save(OUTPUT)
    missing = codepoints.difference(TTFont(OUTPUT).getBestCmap())
    if missing:
        sample = "".join(map(chr, sorted(missing)[:30]))
        raise SystemExit(f"Missing {len(missing)} glyphs, including {sample}")
    print(f"{len(codepoints)} characters covered, including {len(ui)} UI characters, "
          f"in {OUTPUT.stat().st_size} bytes")


if __name__ == "__main__":
    main()
