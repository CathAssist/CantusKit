"""Regenerate the checked-in subsets with fonttools 4.69.1 and Noto Sans CJK SC 2.004."""
from pathlib import Path
import hashlib
import sys
import xml.etree.ElementTree as ET

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

assets = Path(__file__).resolve().parents[1] / "assets"


demo = assets.parents[2] / "demo/assets"


def convert(source, codes, family, folder=assets):
    cmap = source.getBestCmap()
    chars = {c: cmap[c] for c in sorted(codes) if c in cmap}
    order = [".notdef", *dict.fromkeys(chars.values())]
    font = FontBuilder(source["head"].unitsPerEm, isTTF=True)
    font.setupGlyphOrder(order)
    font.setupCharacterMap(chars)
    outlines = source.getGlyphSet()
    glyphs = {}
    for name in order:
        pen = TTGlyphPen(None)
        outlines[name].draw(Cu2QuPen(pen, 0.7, reverse_direction=True))
        glyphs[name] = pen.glyph()
    font.setupGlyf(glyphs)
    font.setupHorizontalMetrics({n: source["hmtx"][n] for n in order})
    hhea = source["hhea"]
    font.setupHorizontalHeader(ascent=hhea.ascent, descent=hhea.descent)
    font.setupNameTable(dict(familyName=family, styleName="Regular", fullName=family,
                             psName=family, copyright=source["name"].getDebugName(0),
                             licenseDescription="SIL Open Font License 1.1"))
    font.setupOS2(sTypoAscender=hhea.ascent, sTypoDescender=hhea.descent,
                  usWinAscent=hhea.ascent, usWinDescent=-hhea.descent)
    font.setupPost(keepGlyphNames=False)
    font.font["head"].created = font.font["head"].modified = source["head"].modified
    font.save(folder / (family + ".ttf"))


def convert_music():
    music = TTFont(assets.parents[1] / "cantus_flutter/assets/bravura/Bravura.otf")
    # Both painters use Bravura for articulations, fermatas and ornaments.
    convert(music, [*range(0xe000, 0xe0a5), 0xe1e7, *range(0xe220, 0xe223), *range(0xe240, 0xe265),
                    *range(0xe4a0, 0xe4a4), 0xe4ce, *range(0xe4c0, 0xe4ca), *range(0xe4e2, 0xe4ec),
                    *range(0xe566, 0xe569), 0xe56c, 0xe56d], "CantusMusic")


if sys.argv[1:] == ["--music-only"]:
    convert_music()
    sys.exit()


# https://github.com/notofonts/noto-cjk/blob/main/Sans/OTF/SimplifiedChinese/NotoSansCJKsc-Regular.otf
path = Path(sys.argv[1])
if hashlib.sha256(path.read_bytes()).hexdigest() != "2c76254f6fc379fddfce0a7e84fb5385bb135d3e399294f6eeb6680d0365b74b":
    raise ValueError("Expected NotoSansCJKsc-Regular.otf 2.004")
noto = TTFont(path)
# GB 2312 plus Latin text, punctuation, music symbols and the bundled scores.
codes = {c for c in noto.getBestCmap() if 32 <= c <= 0x024f or 0x2000 <= c <= 0x26ff}
for high in range(0xa1, 0xf8):
    for low in range(0xa1, 0xff):
        codes.update(map(ord, bytes([high, low]).decode("gb2312", errors="ignore")))
for path in (demo / "scores").glob("*.musicxml"):
    for node in ET.parse(path).iter():
        if node.tag in ("text", "words", "creator", "work-title", "movement-title", "part-name"):
            codes.update(map(ord, node.text or ""))
convert(noto, codes, "NotoSansSC-Subset", demo)
convert(noto, range(32, 127), "NotoSansDigits")
convert_music()
