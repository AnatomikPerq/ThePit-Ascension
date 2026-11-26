#!/usr/bin/env python3
"""One-shot generator: the game's own pixel font.

    python -I tools/art/build_pixel_font.py                  # writes the font
    python -I tools/art/build_pixel_font.py --specimen DIR   # ...and proof sheets

Writes, into assets/ui/fonts/:

    pit_pixel.png       pit_pixel.fnt        the regular face
    pit_pixel_bold.png  pit_pixel_bold.fnt   the bold face, derived from it

Every glyph is drawn below as rows of `#` and `.`, so the origin of every pixel
on screen is this file: nothing was downloaded and nothing is licensed from
anybody. The .fnt is AngelCode BMFont TEXT format, which Godot imports as a
FontFile with a fixed size.

Like the `build_*.gd` generators next door this is not part of the build. It is
deterministic - same file in, same bytes out - so re-running it is safe, and
after it has run the font has to be re-imported in EDITOR mode before any probe
will show the change (CLAUDE.md, "Re-import after regenerating an asset").

THE GRID. A cell is 11 rows tall:

    row 0-1    above the capitals: the dots of Ё, the breve of Й
    row 2-8    cap height, 7 px      (lower case x-height is rows 4-8, 5 px)
    row 9-10   descenders

so the baseline sits under row 8, `base` is 9 and `lineHeight` is 11. Capitals
are centred in the line box exactly, which is what makes a Label with
vertical_alignment = center look centred. Widths are proportional; the advance
is the glyph's width plus one.

THE SIZE. The .fnt declares size 8, and the import sets integer-only scaling,
so a Label asking for 16 gets every font pixel as a 2x2 block, 24 a 3x3 block,
and nothing in between exists. Ask for multiples of 8.

Eight, and not ten or eleven, because of the fallback. Godot sizes a Label's
line by the tallest font in the chain INCLUDING the fallbacks nobody is drawing
with, and a system sans is about 1.36 of its size from ascender to descender.
At 8 the cell is 1.375 of the size, so this font stays the tallest one and a
line is exactly eleven font pixels high. Declared as 10, every Label came out
six pixels taller than its text for the sake of a font it was not using.

THE FALLBACK is not written by this script: it is two hand-edited lines in each
`.fnt.import` (`fallbacks`, and `scaling_mode=1` for integer-only scaling) and
the chain in assets/ui/fonts/pit_fallback.tres - Arial, then a CJK face, then
an emoji face. Godot's bitmap-font importer switches the automatic system
fallback off and offers no option to turn it back on, so the scripts a chat
message might be typed in are named there one by one. The faces were picked by
measuring: Segoe UI and Segoe UI Symbol are a pixel taller than this font at
16 and would have put that pixel under every line in the game, so they are not
in it. Re-importing keeps both lines; deleting a `.fnt.import` loses them.

THE OUTLINE. Godot cannot stroke a bitmap font the way it strokes a vector one,
but BMFont has a channel layout for a pre-drawn outline and Godot reads it: the
glyph lives in the colour channels and the glyph-plus-one-pixel-border in alpha
(`alphaChnl=1`, `outline=1`). Any Label with `outline_size` above zero then
gets a crisp one-font-pixel outline, scaled with the text. That is why every
cell in the atlas carries a one pixel margin, and why the atlas, opened in an
image viewer, shows white letters with a black edge.

THE BOLD FACE is not drawn twice. Each glyph is smeared one pixel to the right;
where that would close a one-pixel gap between two parallel stems the column is
doubled first, so `"` stays two strokes and Ю keeps its bar. Gaps that are
about to close anyway on the next row - the joint of a K, the diagonal of an N -
are allowed to fuse, which is what a heavier weight does there in any typeface.
"""

import argparse
import os
import sys

from PIL import Image

FONT_SIZE = 8     # BMFont `size`: the request that maps to a scale of 1
ROWS = 11         # rows in a cell
BASE = 9          # rows above the baseline
ATLAS_W = 256     # atlas width; the height is whatever the glyphs need
PAD = 1           # the outline's margin around every glyph
SPACE_ADVANCE = 4

GLYPHS = {}       # char -> (top_row, [row strings])


def strip(chars, top, art):
    """A row of glyphs drawn side by side, like a line in a type specimen.

    `chars` names them left to right, `top` is the cell row their first drawn
    row sits on, and each column of `art` is one glyph.
    """
    lines = [ln.split() for ln in art.strip("\n").split("\n")]
    for i, ln in enumerate(lines):
        if len(ln) != len(chars):
            raise SystemExit("strip %r: row %d has %d glyphs, wanted %d"
                             % (chars, i, len(ln), len(chars)))
    for col, ch in enumerate(chars):
        rows = [ln[col] for ln in lines]
        width = len(rows[0])
        for r in rows:
            if len(r) != width or set(r) - set("#."):
                raise SystemExit("glyph %r: ragged or dirty row %r" % (ch, r))
        if top + len(rows) > ROWS:
            raise SystemExit("glyph %r: falls out of the cell" % ch)
        if ch in GLYPHS:
            raise SystemExit("glyph %r: drawn twice" % ch)
        GLYPHS[ch] = (top, rows)


# ── Latin capitals ───────────────────────────────────────────────────────────
strip("ABCDEFGHIJKLM", 2, """
.###. ####. .###. ####. #### #### .###. #...# ### ..### #...# #... #.....#
#...# #...# #...# #...# #... #... #...# #...# .#. ....# #..#. #... ##...##
#...# #...# #.... #...# #... #... #.... #...# .#. ....# #.#.. #... #.#.#.#
##### ####. #.... #...# ###. ###. #.### ##### .#. ....# ##... #... #..#..#
#...# #...# #.... #...# #... #... #...# #...# .#. ....# #.#.. #... #.....#
#...# #...# #...# #...# #... #... #...# #...# .#. #...# #..#. #... #.....#
#...# ####. .###. ####. #### #... .###. #...# ### .###. #...# #### #.....#
""")

strip("NOPQRSTUVWXYZ", 2, """
#...# .###. ####. .###. ####. .###. ##### #...# #...# #.....# #...# #...# #####
##..# #...# #...# #...# #...# #...# ..#.. #...# #...# #.....# #...# #...# ....#
#.#.# #...# #...# #...# #...# #.... ..#.. #...# #...# #.....# .#.#. .#.#. ...#.
#.#.# #...# ####. #...# ####. .###. ..#.. #...# #...# #..#..# ..#.. ..#.. ..#..
#..## #...# #.... #.#.# #.#.. ....# ..#.. #...# #...# #..#..# .#.#. ..#.. .#...
#...# #...# #.... #..#. #..#. #...# ..#.. #...# .#.#. #.#.#.# #...# ..#.. #....
#...# .###. #.... .##.# #...# .###. ..#.. .###. ..#.. .#...#. #...# ..#.. #####
""")

# ── Digits ───────────────────────────────────────────────────────────────────
# All five wide, the 1 included: a score that counts up must not shuffle
# sideways as its digits change. The zero is slashed so it is never an O.
strip("0123456789", 2, """
.###. ..#.. .###. ##### ...#. ##### ..##. ##### .###. .###.
#...# .##.. #...# ...#. ..##. #.... .#... ....# #...# #...#
#..## ..#.. ....# ..#.. .#.#. ####. #.... ...#. #...# #...#
#.#.# ..#.. ...#. ...#. #..#. ....# ####. ..#.. .###. .####
##..# ..#.. ..#.. ....# ##### ....# #...# .#... #...# ....#
#...# ..#.. .#... #...# ...#. #...# #...# .#... #...# ...#.
.###. .###. ##### .###. ...#. .###. .###. .#... .###. .##..
""")

# ── Latin lower case ─────────────────────────────────────────────────────────
strip("acemnorsuvwxz", 4, """
.###. .### .###. ###.##. ####. .###. #.## .### #...# #...# #..#..# #...# #####
....# #... #...# #..#..# #...# #...# ##.. #... #...# #...# #..#..# .#.#. ...#.
.#### #... ##### #..#..# #...# #...# #... .##. #...# #...# #..#..# ..#.. ..#..
#...# #... #.... #..#..# #...# #...# #... ...# #...# .#.#. #..#..# .#.#. .#...
.#### .### .###. #..#..# #...# .###. #... ###. .#### ..#.. .##.##. #...# #####
""")

strip("bdfhikl", 2, """
#.... ....# ..## #.... # #... #.
#.... ....# .#.. #.... . #... #.
####. .#### ###. ####. # #..# #.
#...# #...# .#.. #...# # #.#. #.
#...# #...# .#.. #...# # ##.. #.
#...# #...# .#.. #...# # #.#. #.
####. .#### .#.. #...# # #..# .#
""")

strip("t", 3, """
.#..
####
.#..
.#..
.#..
..##
""")

strip("gpqy", 4, """
.#### ####. .#### #...#
#...# #...# #...# #...#
#...# #...# #...# #...#
#...# #...# #...# #...#
.#### ####. .#### .####
....# #.... ....# ....#
.###. #.... ....# .###.
""")

strip("j", 2, """
.#
..
.#
.#
.#
.#
.#
.#
#.
""")

# ── Punctuation ──────────────────────────────────────────────────────────────
strip("!#$%&()/?@[\\]{}", 2, """
# .#.#. ..#.. ##... .##.. .# #. ..# .###. .#####. ## #.. ## ..# #..
# .#.#. .#### ##..# #..#. #. .# ..# #...# #.....# #. #.. .# .#. .#.
# ##### #.#.. ...#. #.#.. #. .# .#. ....# #..##.# #. .#. .# .#. .#.
# .#.#. .###. ..#.. .#... #. .# .#. ...#. #.#.#.# #. .#. .# #.. ..#
# ##### ..#.# .#... #.#.# #. .# .#. ..#.. #..#### #. .#. .# .#. .#.
. .#.#. ####. #..## #..#. #. .# #.. ..... #...... #. ..# .# .#. .#.
# .#.#. ..#.. ...## .##.# .# #. #.. ..#.. .#####. ## ..# ## ..# #..
""")

strip("\"'^`", 2, """
#.# # .#. #.
#.# # #.# .#
""")

strip("*+<>", 3, """
..#.. ..#.. ..# #..
#.#.# ..#.. .#. .#.
.###. ##### #.. ..#
#.#.# ..#.. .#. .#.
..#.. ..#.. ..# #..
""")

strip("-", 5, """
###
""")

strip("=", 4, """
####
....
####
""")

strip("~", 5, """
.#..#
#.##.
""")

# The four below carry an empty column on their right. A stop is one pixel
# wide, and with one pixel of spacing either side `pit.example.com:24565` ran
# together into a single word; the extra pixel goes AFTER the mark, where the
# pause is, so a full stop still sits against the word it ends.
strip(".", 8, """
#.
""")

strip(",", 8, """
.#.
#..
""")

strip(":", 5, """
#.
..
..
#.
""")

strip(";", 5, """
.#.
...
...
.#.
#..
""")

strip("_", 9, """
#####
""")

strip("|", 1, """
#
#
#
#
#
#
#
#
#
""")

# ── Symbols the interface uses ───────────────────────────────────────────────
strip("—–·", 5, """
####### ##### #
""")

strip("•×", 4, """
.#. #.#
### .#.
.#. #.#
""")

strip("…", 8, """
#.#.#
""")

# → ←
strip("→←", 3, """
....#.. ..#....
.....#. .#.....
####### #######
.....#. .#.....
....#.. ..#....
""")

# ↑ ↓ ± №
strip("↑↓±№", 2, """
..#.. ..#.. ..#.. #...#....
.###. ..#.. ..#.. ##..#.###
#.#.# ..#.. ##### #.#.#.#.#
..#.. ..#.. ..#.. #.#.#.###
..#.. #.#.# ..#.. #..##....
..#.. .###. ..... #...#.###
..#.. ..#.. ##### #...#....
""")

# ♥
strip("♥", 3, """
.##.##.
#######
#######
.#####.
..###..
...#...
""")

# « »
strip("«»", 4, """
..#.# #.#..
.#.#. .#.#.
#.#.. ..#.#
.#.#. .#.#.
..#.# #.#..
""")

# °
strip("°", 2, """
.#.
#.#
.#.
""")

# ── Cyrillic capitals ────────────────────────────────────────────────────────
# Only the letters that are not already a Latin one; see ALIASES below.
strip("БГЖЗИЛПУФЧШЪЫЬЭЮЯ", 2, """
##### #### #..#..# .###. #...# ..### ##### #...# ..#.. #...# #..#..# ##... #.....# #.... .###. #..###. .####
#.... #... #..#..# #...# #...# .#..# #...# #...# .###. #...# #..#..# .#... #.....# #.... #...# #.#...# #...#
#.... #... .#.#.#. ....# #..## .#..# #...# #...# #.#.# #...# #..#..# .#... #.....# #.... ....# #.#...# #...#
####. #... ..###.. ..##. #.#.# .#..# #...# .#### #.#.# .#### #..#..# .###. ####..# ####. ..### ###...# .####
#...# #... .#.#.#. ....# ##..# .#..# #...# ....# #.#.# ....# #..#..# .#..# #...#.# #...# ....# #.#...# ..#.#
#...# #... #..#..# #...# #...# .#..# #...# #...# .###. ....# #..#..# .#..# #...#.# #...# #...# #.#...# .#..#
####. #... #..#..# .###. #...# #...# #...# .###. ..#.. ....# ####### .###. ####..# ####. .###. #..###. #...#
""")

strip("ДЦЩ", 2, """
..###. #...#. #..#..#.
.#..#. #...#. #..#..#.
.#..#. #...#. #..#..#.
.#..#. #...#. #..#..#.
.#..#. #...#. #..#..#.
.#..#. #...#. #..#..#.
###### ###### ########
#....# .....# .......#
""")

strip("ЁЙ", 0, """
#.#. .#.#.
.... ..#..
#### #...#
#... #...#
#... #..##
###. #.#.#
#... ##..#
#... #...#
#### #...#
""")

# ── Cyrillic lower case ──────────────────────────────────────────────────────
strip("вгжзиклмнптчшъыьэюя", 4, """
####. #### #..#..# ###. #...# #..# ..### #...# #...# ##### ##### #...# #..#..# ##... #....# #... ###. #..##. .####
#...# #... .#.#.#. ...# #..## #.#. .#..# ##.## #...# #...# ..#.. #...# #..#..# .#... #....# #... ...# #.#..# #...#
####. #... ..###.. .##. #.#.# ##.. .#..# #.#.# ##### #...# ..#.. .#### #..#..# .###. ###..# ###. .### ###..# .####
#...# #... .#.#.#. ...# ##..# #.#. .#..# #...# #...# #...# ..#.. ....# #..#..# .#..# #..#.# #..# ...# #.#..# .#..#
####. #... #..#..# ###. #...# #..# #...# #...# #...# #...# ..#.. ....# ####### .###. ###..# ###. ###. #..##. #...#
""")

strip("дцщ", 4, """
..###. #...#. #..#..#.
.#..#. #...#. #..#..#.
.#..#. #...#. #..#..#.
.#..#. #...#. #..#..#.
###### ###### ########
#....# .....# .......#
""")

strip("бёй", 2, """
.#### .#.#. .#.#.
#.... ..... ..#..
####. .###. #...#
#...# #...# #..##
#...# ##### #.#.#
#...# #.... ##..#
.###. .###. #...#
""")

strip("ф", 2, """
..#..
..#..
.###.
#.#.#
#.#.#
#.#.#
.###.
..#..
..#..
""")

# ── Ukrainian, because chat is typed by people ───────────────────────────────
strip("Є", 2, """
.###.
#...#
#....
###..
#....
#...#
.###.
""")

strip("є", 4, """
.###
#...
##..
#...
.###
""")

strip("Ї", 0, """
#.#
...
###
.#.
.#.
.#.
.#.
.#.
###
""")

strip("ї", 2, """
#.#
...
.#.
.#.
.#.
.#.
.#.
""")

strip("Ґ", 1, """
...#
####
#...
#...
#...
#...
#...
#...
""")

strip("ґ", 3, """
...#
####
#...
#...
#...
#...
""")

# Letters and marks that are, pixel for pixel, one already drawn.
ALIASES = {
    "А": "A", "В": "B", "Е": "E", "К": "K", "М": "M", "Н": "H", "О": "O",
    "Р": "P", "С": "C", "Т": "T", "Х": "X",
    "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "у": "y", "х": "x",
    "І": "I", "і": "i",
    "‘": "'", "’": "'", "“": "\"", "”": "\"",
}
for alias, source in ALIASES.items():
    if alias in GLYPHS:
        raise SystemExit("alias %r is also drawn" % alias)
    GLYPHS[alias] = GLYPHS[source]

# What the brief asks for. Anything missing is a hard error, not a tofu box
# somebody finds in a chat window a month from now.
REQUIRED = (
    [chr(c) for c in range(33, 127)]
    + [chr(c) for c in range(0x410, 0x450)] + ["Ё", "ё"]
    + list("—–·•×…←→↑↓♥"
           "«»№°±")
)
_missing = [c for c in REQUIRED if c not in GLYPHS]
if _missing:
    raise SystemExit("no glyph for: %s" % " ".join(_missing))


# ── Weights ──────────────────────────────────────────────────────────────────
def embolden(rows):
    """One pixel heavier, without closing a gap between parallel strokes."""
    width = len(rows[0])
    height = len(rows)

    def ink(r, c):
        return 0 <= r < height and 0 <= c < width and rows[r][c] == "#"

    doubled = set()
    for r in range(height):
        for c in range(1, width - 1):
            if ink(r, c) or not (ink(r, c - 1) and ink(r, c + 1)):
                continue
            # A one-pixel gap. If it is already closed on the row above or
            # below, this is a joint and may fuse; otherwise it is the space
            # between two strokes and has to survive.
            if not (ink(r - 1, c) or ink(r + 1, c)):
                doubled.add(c)
    columns = []
    for c in range(width):
        columns.append(c)
        if c in doubled:
            columns.append(c)
    out = []
    for row in rows:
        wide = "".join(row[c] for c in columns) + "."
        out.append("".join(
            "#" if wide[i] == "#" or (i > 0 and wide[i - 1] == "#") else "."
            for i in range(len(wide))))
    return out


# The few the smear gets wrong: shapes made of diagonals, where every gap is a
# joint by the rule above and the whole glyph fuses into a block. Drawn by hand.
BOLD = {
    "м": (4, """
##...##
###.###
##.#.##
##...##
##...##
"""),
    "%": (2, """
###...##
###..##.
....##..
...##...
..##....
.##..###
##...###
"""),
    "№": (2, """
##...##.....
###..##.####
####.##.#..#
####.##.####
##.####.....
##...##.####
##...##.....
"""),
}


def face_regular():
    return {ch: (top, rows) for ch, (top, rows) in GLYPHS.items()}


def face_bold():
    face = {ch: (top, embolden(rows)) for ch, (top, rows) in GLYPHS.items()}
    for ch, (top, art) in BOLD.items():
        rows = art.split()
        if len({len(r) for r in rows}) != 1 or top + len(rows) > ROWS:
            raise SystemExit("bold %r: ragged, or falls out of the cell" % ch)
        face[ch] = (top, rows)
    return face


# ── Atlas and .fnt ───────────────────────────────────────────────────────────
def build(face, name, title, bold, out_dir):
    cell_h = ROWS + 2 * PAD
    order = sorted(face)
    placed = []          # (char, x, y, cell_w, glyph_w)
    x = y = 0
    for ch in order:
        glyph_w = len(face[ch][1][0])
        cell_w = glyph_w + 2 * PAD
        if x + cell_w > ATLAS_W:
            x = 0
            y += cell_h + 1
        placed.append((ch, x, y, cell_w, glyph_w))
        x += cell_w + 1
    atlas_h = 1
    while atlas_h < y + cell_h:
        atlas_h *= 2

    # Glyph in RGB, glyph plus its one pixel border in alpha. See THE OUTLINE.
    atlas = Image.new("RGBA", (ATLAS_W, atlas_h), (0, 0, 0, 0))
    px = atlas.load()
    for ch, cx, cy, cell_w, glyph_w in placed:
        top, rows = face[ch]
        inked = [(cx + PAD + c, cy + PAD + top + r)
                 for r, row in enumerate(rows)
                 for c, v in enumerate(row) if v == "#"]
        for ix, iy in inked:
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    if px[ix + dx, iy + dy][3] == 0:
                        px[ix + dx, iy + dy] = (0, 0, 0, 255)
        for ix, iy in inked:
            px[ix, iy] = (255, 255, 255, 255)

    os.makedirs(out_dir, exist_ok=True)
    png_path = os.path.join(out_dir, name + ".png")
    atlas.save(png_path, optimize=False)

    lines = [
        'info face="%s" size=%d bold=%d italic=0 charset="" unicode=1 '
        'stretchH=100 smooth=0 aa=0 padding=%d,%d,%d,%d spacing=1,1 outline=%d'
        % (title, FONT_SIZE, bold, PAD, PAD, PAD, PAD, PAD),
        "common lineHeight=%d base=%d scaleW=%d scaleH=%d pages=1 packed=0 "
        "alphaChnl=1 redChnl=0 greenChnl=0 blueChnl=0"
        % (ROWS, BASE, ATLAS_W, atlas_h),
        'page id=0 file="%s.png"' % name,
        "chars count=%d" % (len(placed) + 2),
        # Space and the no-break space: an empty cell and an advance.
        "char id=32 x=0 y=0 width=0 height=0 xoffset=0 yoffset=0 "
        "xadvance=%d page=0 chnl=15" % SPACE_ADVANCE,
        "char id=160 x=0 y=0 width=0 height=0 xoffset=0 yoffset=0 "
        "xadvance=%d page=0 chnl=15" % SPACE_ADVANCE,
    ]
    for ch, cx, cy, cell_w, glyph_w in placed:
        lines.append(
            "char id=%d x=%d y=%d width=%d height=%d xoffset=%d yoffset=%d "
            "xadvance=%d page=0 chnl=15"
            % (ord(ch), cx, cy, cell_w, cell_h, -PAD, -PAD, glyph_w + 1))
    fnt_path = os.path.join(out_dir, name + ".fnt")
    with open(fnt_path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    return png_path, fnt_path, len(placed) + 2, (ATLAS_W, atlas_h)


# ── Proof sheets ─────────────────────────────────────────────────────────────
# Drawn from the .fnt and .png that were just written, not from the tables
# above, so a sheet that looks right is a font file that is right.
class Proof:
    def __init__(self, fnt_path):
        self.chars = {}
        folder = os.path.dirname(fnt_path)
        with open(fnt_path, encoding="utf-8") as f:
            for line in f:
                kind, _, rest = line.strip().partition(" ")
                keys = dict(kv.split("=", 1) for kv in rest.split(" ") if "=" in kv)
                if kind == "common":
                    self.line_height = int(keys["lineHeight"])
                elif kind == "page":
                    self.atlas = Image.open(
                        os.path.join(folder, keys["file"].strip('"'))).convert("RGBA")
                elif kind == "char":
                    self.chars[int(keys["id"])] = {k: int(v) for k, v in keys.items()}

    def width(self, text):
        return sum(self.chars.get(ord(c), self.chars[ord("?")])["xadvance"] for c in text)

    def draw(self, image, x, y, text, colour, outline=None):
        r_chan, _, _, a_chan = self.atlas.split()
        for layer, tint in ((a_chan, outline), (r_chan, colour)):
            if tint is None:
                continue
            pen = x
            for c in text:
                g = self.chars.get(ord(c), self.chars[ord("?")])
                if g["width"]:
                    box = (g["x"], g["y"], g["x"] + g["width"], g["y"] + g["height"])
                    mask = layer.crop(box)
                    image.paste(tint, (pen + g["xoffset"], y + g["yoffset"]), mask)
                pen += g["xadvance"]


def sheet(proof, lines, path, scale=4, outlined=()):
    pad = 6
    gap = 3
    width = max(proof.width(t) for t in lines) + 2 * pad
    height = len(lines) * (proof.line_height + gap) + 2 * pad
    image = Image.new("RGB", (width, height), (24, 14, 22))
    y = pad
    for i, text in enumerate(lines):
        if i in outlined:
            proof.draw(image, pad, y, text, (250, 204, 77), outline=(64, 13, 5))
        else:
            proof.draw(image, pad, y, text, (236, 232, 226))
        y += proof.line_height + gap
    image = image.resize((width * scale, height * scale), Image.NEAREST)
    image.save(path)


def write_specimens(folder, regular_fnt, bold_fnt):
    os.makedirs(folder, exist_ok=True)
    regular = Proof(regular_fnt)
    bold = Proof(bold_fnt)
    latin = [
        "ABCDEFGHIJKLM NOPQRSTUVWXYZ",
        "abcdefghijklm nopqrstuvwxyz",
        "The quick brown fox jumps over the lazy dog.",
        "PACK MY BOX WITH FIVE DOZEN LIQUOR JUGS",
        "Illinois 1lI| O0o Q8B S5 Z2 rn m cl d vv w",
        "Wavy Typography: AVATAR, Toy, fjord, gypsy, jiffy.",
    ]
    cyrillic = [
        "АБВГДЕЁЖЗИЙКЛМ НОПРСТУФХЦЧШЩЪЫЬЭЮЯ",
        "абвгдеёжзийклм нопрстуфхцчшщъыьэюя",
        "Съешь же ещё этих мягких французских булок, да выпей чаю.",
        "ШИРОКАЯ ЭЛЕКТРИФИКАЦИЯ ЮЖНЫХ ГУБЕРНИЙ ДАСТ МОЩНЫЙ ТОЛЧОК",
        "З3 Б6В ИЙ ЦЩ ьъы ЬЪЫ О0 Ч4 бв вь гт пл лд шщ иий",
        "ЄєЇїІіҐґ: Їжак з'їв ґудзик і є щасливий.",
    ]
    digits = [
        "0123456789  000000  16000  127.0.0.1:24565",
        "! \" # $ % & ' ( ) * + , - . / : ; < = > ? @",
        "[ \\ ] ^ _ ` { | } ~   (a) [b] {c} <d> a/b a\\b",
        "— – · • × … ← → ↑ ↓ ♥ « » № ° ±",
        "x3  +300  ×2  50%  #1  A/D — move  Q/E  1 / 8  №7  -5°  ±2",
        "«цитата» \"quote\" 'q' it's e-mail@host.net a_b ~ 3+4=7",
    ]
    ui = [
        "CHOOSE UPGRADE",
        "Press SPACE to Restart",
        "ВЫБЕРИ УЛУЧШЕНИЕ",
        "Щёлкните, чтобы начать",
        "SCORE 001250   DEPTH: 15872   COMBO x4   FPS: 144",
        "A/D — move      SPACE — jump      S — dash down",
        "You start at depth 16000. The surface does not expect you.",
        "LEVEL 3 / 8  ·  THE FOUNDRY    RESTART FOR EVERYONE",
        "WATCHING PLAYER 2   ·   A/D switch   ·   TAB free cam",
    ]
    sheet(regular, latin, os.path.join(folder, "specimen_latin.png"))
    sheet(regular, cyrillic, os.path.join(folder, "specimen_cyrillic.png"))
    sheet(regular, digits, os.path.join(folder, "specimen_digits.png"))
    sheet(regular, ui, os.path.join(folder, "specimen_ui.png"), outlined=(0, 2))
    sheet(bold, latin[:4] + cyrillic[:4], os.path.join(folder, "specimen_bold.png"))
    sheet(bold, digits + ui[:5] + ["THE PIT   PAUSED   GG   YOU DIED   MULTIPLAYER"],
          os.path.join(folder, "specimen_bold_ui.png"), outlined=(11,))


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--specimen", metavar="DIR",
                        help="also write proof sheets (x4 PNGs) into DIR")
    args = parser.parse_args()

    root = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
    out_dir = os.path.join(root, "assets", "ui", "fonts")
    written = []
    for face, name, title, bold in (
            (face_regular(), "pit_pixel", "Pit Pixel", 0),
            (face_bold(), "pit_pixel_bold", "Pit Pixel Bold", 1)):
        png, fnt, count, size = build(face, name, title, bold, out_dir)
        written.append(fnt)
        print("%s: %d glyphs, atlas %dx%d" % (os.path.relpath(fnt, root), count, size[0], size[1]))
    if args.specimen:
        write_specimens(args.specimen, written[0], written[1])
        print("proof sheets in %s" % args.specimen)
    print("re-import before trusting any probe:  godot --headless --path . --import")


if __name__ == "__main__":
    sys.exit(main())
