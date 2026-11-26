#!/usr/bin/env python3
"""One-shot generator: the interface kit - frames, widgets and icons.

    python -I tools/art/build_ui_kit.py                 # writes the kit
    python -I tools/art/build_ui_kit.py --sheet DIR     # ...and contact sheets

Writes:

    assets/ui/kit/*.png     nine-patch frames and widget parts, for the Theme
    assets/ui/icons/*.png   ability icons (16x16) and HUD glyphs (12x12)

assets/ui/pit_theme.tres is what uses the first folder; this script does not
write the theme, because the theme is authored - margins, colours and font
sizes are edited in the inspector and must survive a re-run of this.

SCALE. Everything in kit/ is drawn here at 1x and WRITTEN at 2x, nearest
neighbour. That is not a shortcut: a StyleBoxTexture has no scale of its own,
it draws a nine-patch's corners at the texture's size and nothing else, so a
frame that should have two-pixel pixels on a 1080p screen has to arrive that
way. Two, because the world is drawn at two and so is body text. The numbers in
the theme (texture margins, content margins) are therefore in SCREEN pixels,
twice the ones in this file.

Everything in icons/ is written at 1x. A TextureRect scales those itself, and
the project's default filter is nearest, so 16x16 shown at 48 or 64 is crisp.

Icons are drawn as rows of characters against PALETTE and given their dark
outline by the script, so a new one is a block of text and a name. Frames are
built from rings - a frame is a list of one-pixel rings from the outside in,
each with a colour for its top-left half and one for its bottom-right - because
a bevel is exactly that and typing forty of them as pictures is forty chances
to make two corners disagree.

Like every `build_*` generator here this is not part of the build: it is
deterministic, re-running it overwrites the PNGs, and the project has to be
re-imported in EDITOR mode afterwards before a probe will show the change.
"""

import argparse
import os
import sys

from PIL import Image

KIT_SCALE = 2

# ── Palette ──────────────────────────────────────────────────────────────────
# Taken off the sprites, so the interface is made of the same stuff as the pit:
# the rust of the platforms, Cyn's yellow, the heart's red, the gunmetal of the
# railgun, the slime's green.
INK = (8, 3, 10)            # the outline everything sits in
PANEL = (20, 10, 18)        # a panel's inside
WELL = (12, 6, 11)          # a recess: a text field, a track, a list
FACE = (36, 19, 27)         # a button
RUST_DARK = (110, 61, 20)
RUST_DEEP = (138, 79, 27)
RUST = (185, 106, 38)
ORANGE = (230, 153, 64)
AMBER = (240, 168, 74)
YELLOW = (250, 204, 77)
PALE = (255, 240, 168)

PALETTE = {
    ".": None,
    "K": INK,
    "k": PANEL,
    "j": WELL,
    "W": (255, 255, 255),
    "w": PALE,
    "y": YELLOW,
    "Y": (255, 255, 37),    # the solver yellow of Cyn's strike
    "o": ORANGE,
    "O": (196, 122, 46),
    "R": RUST,
    "r": RUST_DEEP,
    "q": RUST_DARK,
    "x": (234, 56, 76),     # heart_full.png
    "X": (255, 138, 148),
    "d": (155, 31, 51),
    "S": (155, 173, 183),   # the steel on the golem and the pursuer
    "s": (97, 92, 87),
    "T": (112, 122, 136),   # gunmetal, off the oil can and the railgun
    "t": (66, 72, 86),
    "n": (16, 12, 20),
    "a": (246, 198, 60),
    "C": (214, 245, 255),
    "c": (153, 229, 255),   # shockwave_ring.png
    "u": (79, 159, 196),
    "G": (180, 253, 18),    # railgun energy
    "g": (65, 183, 24),
    "V": (221, 153, 253),   # Uzi
    "v": (114, 67, 167),
    "b": (187, 214, 224),   # the sword
    "B": (113, 148, 164),
    "p": (140, 255, 166),   # the green of the +1 HP popup
    "l": (58, 44, 48),      # switched off
    "L": (74, 58, 60),
}


# ── Drawing ──────────────────────────────────────────────────────────────────
def blank(width, height):
    return [[None] * width for _ in range(height)]


def ring(canvas, inset, top_left, bottom_right=None):
    """One pixel ring, `inset` in from the edge. The top row and left column
    take the first colour, the bottom row and right column the second - light
    from the top left, which is all a bevel is."""
    if bottom_right is None:
        bottom_right = top_left
    h = len(canvas)
    w = len(canvas[0])
    x0, y0, x1, y1 = inset, inset, w - 1 - inset, h - 1 - inset
    for x in range(x0, x1 + 1):
        canvas[y1][x] = bottom_right
    for y in range(y0, y1 + 1):
        canvas[y][x1] = bottom_right
    for x in range(x0, x1 + 1):
        canvas[y0][x] = top_left
    for y in range(y0, y1 + 1):
        canvas[y][x0] = top_left
    canvas[y0][x1] = top_left if top_left is None else _mix(top_left, bottom_right)
    canvas[y1][x0] = canvas[y0][x1]


def _mix(a, b):
    if a is None or b is None:
        return a
    return tuple((a[i] + b[i]) // 2 for i in range(3)) + tuple(a[3:])


def fill(canvas, inset, colour):
    h = len(canvas)
    w = len(canvas[0])
    for y in range(inset, h - inset):
        for x in range(inset, w - inset):
            canvas[y][x] = colour


def cut(canvas, corners="tl tr bl br", colour=INK):
    """Knock the four corner pixels off, and carry the outline across the gap.
    One pixel is enough to stop a frame looking like a spreadsheet cell."""
    h = len(canvas)
    w = len(canvas[0])
    spots = {"tl": (0, 0, 1, 1), "tr": (w - 1, 0, w - 2, 1),
             "bl": (0, h - 1, 1, h - 2), "br": (w - 1, h - 1, w - 2, h - 2)}
    for name in corners.split():
        x, y, ix, iy = spots[name]
        canvas[y][x] = None
        canvas[iy][ix] = colour


def frame(width, height, rings, inside, corners="tl tr bl br"):
    canvas = blank(width, height)
    fill(canvas, 0, inside)
    for i, colours in enumerate(rings):
        ring(canvas, i, *colours)
    if corners:
        cut(canvas, corners, rings[0][0])
    return canvas


def art(text):
    rows = text.strip("\n").split("\n")
    width = len(rows[0])
    for r in rows:
        if len(r) != width:
            raise SystemExit("ragged art:\n%s" % text)
        for ch in r:
            if ch not in PALETTE:
                raise SystemExit("no colour %r in:\n%s" % (ch, text))
    return [[PALETTE[ch] for ch in r] for r in rows]


def outlined(canvas, colour=INK):
    """Every empty pixel that touches a drawn one, side to side or top to
    bottom, becomes the outline. Diagonals are left open on purpose: it keeps
    the corners of a shape round instead of boxing it in."""
    h = len(canvas)
    w = len(canvas[0])
    out = [row[:] for row in canvas]
    for y in range(h):
        for x in range(w):
            if canvas[y][x] is not None:
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < w and 0 <= ny < h and canvas[ny][nx] is not None:
                    out[y][x] = colour
                    break
    return out


def flipped(canvas, horizontal=False, vertical=False):
    rows = [row[::-1] if horizontal else row[:] for row in canvas]
    return rows[::-1] if vertical else rows


def turned(canvas):
    """A quarter turn clockwise."""
    h = len(canvas)
    w = len(canvas[0])
    return [[canvas[h - 1 - x][y] for x in range(h)] for y in range(w)]


def to_image(canvas, scale=1):
    h = len(canvas)
    w = len(canvas[0])
    image = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = image.load()
    for y in range(h):
        for x in range(w):
            c = canvas[y][x]
            if c is not None:
                px[x, y] = c if len(c) == 4 else c + (255,)
    if scale != 1:
        image = image.resize((w * scale, h * scale), Image.NEAREST)
    return image


def alpha(colour, a):
    return colour[:3] + (a,)


# ── Frames ───────────────────────────────────────────────────────────────────
KIT = {}        # file name -> canvas, at 1x


def kit(name, canvas):
    if name in KIT:
        raise SystemExit("kit piece %r built twice" % name)
    KIT[name] = canvas


I = (INK, INK)

# The panel. A raised band of rust between two outlines: its outer edge is lit
# from the top left and its inner edge from the bottom right, which is what
# makes it a rim standing up rather than a line drawn round a box. A pale rivet
# in each corner.
_RIM = [I, (AMBER, RUST_DARK), (RUST, RUST), (RUST_DARK, (201, 138, 42)), I]


def _riveted(canvas):
    h = len(canvas)
    w = len(canvas[0])
    for x, y in ((2, 2), (w - 3, 2), (2, h - 3), (w - 3, h - 3)):
        canvas[y][x] = PALE
    return canvas


kit("panel", _riveted(frame(18, 18, _RIM, alpha(PANEL, 246))))

# The same panel with a hazard band under its top edge. The band is eight
# pixels to the stripe, and the middle of the texture is eight wide, so the
# theme TILES this one sideways instead of stretching it.
_hazard = _riveted(frame(18, 20, _RIM, alpha(PANEL, 246)))
for _y in range(5, 9):
    for _x in range(5, 13):
        _lit = ((_x - 5) + (_y - 5)) % 8 < 4
        _hazard[_y][_x] = (YELLOW if _y < 8 else (201, 138, 42)) if _lit else (26, 18, 8)
for _x in range(5, 13):
    _hazard[9][_x] = INK
kit("panel_hazard", _hazard)

# A smaller, brighter frame: the revive sign, a tooltip, a dropdown.
kit("plaque", frame(12, 12, [I, (YELLOW, (201, 138, 42)), I], alpha(PANEL, 240)))
kit("tooltip", frame(10, 10, [I, (ORANGE, RUST)], (29, 16, 24)))

# A dropdown opens over other controls, so unlike the panels it is solid: the
# first one let the checkbox underneath read through the list.
kit("menu", frame(12, 12, [I, ((217, 138, 54), RUST_DEEP), I], (23, 12, 20)))

# A recess: something set into the panel rather than standing on it.
kit("inset", frame(10, 10, [((5, 2, 8), (44, 28, 37)), ((9, 4, 9), WELL)],
                   alpha(WELL, 235), corners=""))

# A row in a list, barely raised.
kit("row", frame(8, 8, [((46, 28, 38), (14, 7, 12))], (28, 16, 24), corners=""))

# The same row while the control on it has the keyboard. A slider has no focus
# frame of its own to draw - the engine only swaps its grabber for a paler one,
# which nobody can find on a screen of six sliders - so the whole row lights up
# instead: the hover plate of a button, in the yellow of the focus bracket.
kit("row_focus", frame(8, 8, [(PALE, YELLOW), ((92, 53, 39), (46, 22, 18))], (53, 29, 24), corners=""))

# Buttons. Normal is a dark plate in a rust rim; hover warms the plate and
# turns the rim yellow; pressed is the plate pushed in, which is also what a
# toggle looks like while it is on.
kit("button_normal", frame(12, 12, [I, ((217, 138, 54), RUST_DEEP), ((52, 32, 43), (26, 13, 19))], FACE))
kit("button_hover", frame(12, 12, [I, ((255, 224, 138), (217, 160, 58)), ((92, 53, 39), (46, 22, 18))], (67, 36, 27)))
kit("button_pressed", frame(12, 12, [I, (YELLOW, (201, 138, 42)), ((42, 20, 13), (122, 68, 32))], (90, 44, 22)))
kit("button_disabled", frame(12, 12, [I, ((74, 58, 60), (46, 34, 38))], (24, 16, 21)))

# Keyboard focus. Drawn OUTSIDE the button it is on (the theme expands it), so
# it is a second frame and not a recolouring of the first: pale brackets on the
# corners, a yellow line between them.
_focus = blank(14, 14)
ring(_focus, 0, YELLOW)
for _i in range(14):
    for _j in range(14):
        _edge = _i in (0, 13) or _j in (0, 13)
        _corner = (_i < 4 or _i > 9) and (_j < 4 or _j > 9)
        if _edge and _corner:
            _focus[_j][_i] = PALE
        elif _corner and (_i in (1, 12) or _j in (1, 12)):
            _focus[_j][_i] = PALE
for _x, _y in ((0, 0), (13, 0), (0, 13), (13, 13)):
    _focus[_y][_x] = None
kit("focus", _focus)

# The frame around the character you have picked. Same idea, heavier.
_selected = blank(12, 12)
ring(_selected, 0, INK)
ring(_selected, 1, PALE, YELLOW)
ring(_selected, 2, YELLOW, (201, 138, 42))
ring(_selected, 3, INK)
cut(_selected)
kit("selected", _selected)

# Text fields.
kit("field", frame(10, 10, [I, (RUST_DARK, RUST_DEEP), ((7, 3, 8), WELL)], WELL))
kit("field_focus", frame(10, 10, [I, ((201, 138, 42), YELLOW), ((7, 3, 8), WELL)], (16, 8, 13)))
kit("field_readonly", frame(10, 10, [I, ((58, 44, 48), (74, 58, 60))], (18, 10, 16)))

# The HUD's ability chip, and a key cap to print a key on.
kit("slot", frame(12, 12, [I, (RUST, RUST_DARK), ((5, 2, 8), (44, 28, 37))], alpha(PANEL, 220)))
_key = frame(10, 11, [I], YELLOW)
for _x in range(1, 9):
    _key[1][_x] = PALE
    _key[8][_x] = (168, 101, 31)
    _key[9][_x] = (168, 101, 31)
kit("keycap", _key)

# A badge, in white, so one drawing can be tinted three ways by the scene.
_badge = frame(8, 8, [((255, 255, 255), (255, 255, 255))], (255, 255, 255), corners="")
for _x in range(8):
    _badge[7][_x] = (190, 190, 190)
for _x, _y in ((0, 0), (7, 0), (0, 7), (7, 7)):
    _badge[_y][_x] = None
kit("badge", _badge)

# Tabs. The selected one has no bottom edge: it runs into the page under it.
_tab_on = frame(12, 10, [I, (ORANGE, RUST)], PANEL, corners="tl tr")
for _y in (8, 9):
    for _x in range(2, 10):
        _tab_on[_y][_x] = PANEL
    _tab_on[_y][0] = INK
    _tab_on[_y][11] = INK
    _tab_on[_y][1] = ORANGE
    _tab_on[_y][10] = RUST
kit("tab_selected", _tab_on)
_tab_off = frame(12, 10, [I, (RUST_DARK, RUST_DARK)], WELL, corners="tl tr")
_tab_hover = frame(12, 10, [I, (RUST, RUST_DEEP)], (29, 16, 24), corners="tl tr")
_tab_dead = frame(12, 10, [I, ((58, 44, 48), (58, 44, 48))], WELL, corners="tl tr")
for _tab in (_tab_off, _tab_hover, _tab_dead):
    for _x in range(12):
        _tab[9][_x] = INK
kit("tab_unselected", _tab_off)
kit("tab_hovered", _tab_hover)
kit("tab_disabled", _tab_dead)
kit("tab_panel", frame(12, 12, [I, (RUST, RUST_DARK)], PANEL, corners="bl br"))

# Scrollbars, sliders, the progress bar.
kit("scroll_track", frame(8, 8, [((5, 2, 8), (44, 28, 37))], WELL, corners=""))
kit("scroll_grabber", frame(8, 8, [I, (RUST, RUST_DARK)], RUST_DEEP))
kit("scroll_grabber_hover", frame(8, 8, [I, (AMBER, RUST)], (196, 122, 46)))
kit("scroll_grabber_pressed", frame(8, 8, [I, (PALE, (201, 138, 42))], YELLOW))
kit("slider_track", frame(8, 6, [I, ((7, 3, 8), (44, 28, 37))], WELL))
kit("slider_fill", frame(8, 6, [I, (AMBER, RUST)], ORANGE))
kit("progress_bg", frame(8, 8, [I, (RUST_DARK, RUST_DEEP), ((7, 3, 8), WELL)], WELL))
kit("progress_fill", frame(8, 8, [I, ((255, 224, 138), (201, 138, 42))], AMBER))


def _grabber(rim_light, rim_dark, body, notch):
    canvas = frame(8, 10, [I, (rim_light, rim_dark)], body)
    for y in range(3, 7):
        canvas[y][3] = notch
        canvas[y][4] = rim_light
    return canvas


kit("slider_grabber", _grabber(PALE, (201, 138, 42), YELLOW, (168, 101, 31)))
kit("slider_grabber_hover", _grabber((255, 255, 255), (230, 184, 74), (255, 224, 138), (201, 138, 42)))
kit("slider_grabber_disabled", _grabber((120, 104, 104), (58, 44, 48), (74, 58, 60), (46, 34, 38)))

# ── Widget parts drawn as pictures ───────────────────────────────────────────
kit("check_off", art("""
.KKKKKKKK.
KqqqqqqqqK
KqjjjjjjrK
KqjjjjjjrK
KqjjjjjjrK
KqjjjjjjrK
KqjjjjjjrK
KqjjjjjjrK
KqrrrrrrrK
.KKKKKKKK.
"""))

kit("check_on", art("""
.KKKKKKKK.
KooooooooK
KojjjjjjyK
KojjjjjwyK
KojjjjwwyK
KowjjwwjyK
KowwwwjjyK
KojwwjjjyK
KoyyyyyyyK
.KKKKKKKK.
"""))

kit("check_off_disabled", art("""
.KKKKKKKK.
KllllllllK
KlkkkkkklK
KlkkkkkklK
KlkkkkkklK
KlkkkkkklK
KlkkkkkklK
KlkkkkkklK
KllllllllK
.KKKKKKKK.
"""))

kit("check_on_disabled", art("""
.KKKKKKKK.
KllllllllK
KlkkkkkklK
KlkkkkkLlK
KlkkkkLLlK
KlLkkLLklK
KlLLLLkklK
KlkLLkkklK
KllllllllK
.KKKKKKKK.
"""))

kit("radio_off", art("""
...KKKK...
.KKqqqqKK.
.KqjjjjrK.
KqjjjjjjrK
KqjjjjjjrK
KqjjjjjjrK
KqjjjjjjrK
.KqjjjjrK.
.KKrrrrKK.
...KKKK...
"""))

kit("radio_on", art("""
...KKKK...
.KKooooKK.
.KojjjjyK.
KojjwwjjyK
KojwwwwjyK
KojwwwwjyK
KojjwwjjyK
.KojjjjyK.
.KKyyyyKK.
...KKKK...
"""))

kit("switch_off", art("""
.KKKKKKKKKKKKKKKK.
KqqqqqqqqqqqqqqqqK
KqjjjjjjjjjjjjjjrK
KqjSSSSSjjjjjjjjrK
KqjSTTTTjjjjjjjjrK
KqjSTTTTjjjjjjjjrK
KqjTtttsjjjjjjjjrK
KqjjjjjjjjjjjjjjrK
KqrrrrrrrrrrrrrrrK
.KKKKKKKKKKKKKKKK.
"""))

kit("switch_on", art("""
.KKKKKKKKKKKKKKKK.
KooooooooooooooooK
KoRRRRRRRRRRRRRRyK
KoRRRRRRRRwwwwwRyK
KoRRRRRRRRwyyyyRyK
KoRRRRRRRRwyyyyRyK
KoRRRRRRRRyOOOORyK
KoRRRRRRRRRRRRRRyK
KoyyyyyyyyyyyyyyyK
.KKKKKKKKKKKKKKKK.
"""))

kit("switch_off_disabled", art("""
.KKKKKKKKKKKKKKKK.
KllllllllllllllllK
KlkkkkkkkkkkkkkklK
KlkLLLLLkkkkkkkklK
KlkLllllkkkkkkkklK
KlkLllllkkkkkkkklK
KlkllllkkkkkkkkklK
KlkkkkkkkkkkkkkklK
KllllllllllllllllK
.KKKKKKKKKKKKKKKK.
"""))

kit("switch_on_disabled", art("""
.KKKKKKKKKKKKKKKK.
KllllllllllllllllK
KlkkkkkkkkkkkkkklK
KlkkkkkkkkLLLLLklK
KlkkkkkkkkLllllklK
KlkkkkkkkkLllllklK
KlkkkkkkkkllllkklK
KlkkkkkkkkkkkkkklK
KllllllllllllllllK
.KKKKKKKKKKKKKKKK.
"""))

_arrow = art("""
.........
.yy...yy.
.yyy.yyy.
..yyyyy..
...yyy...
....y....
.........
""")
kit("arrow_down", outlined(_arrow))
kit("arrow_up", outlined(flipped(_arrow, vertical=True)))
kit("arrow_left", outlined(turned(_arrow)))
kit("arrow_right", outlined(flipped(turned(_arrow), horizontal=True)))

kit("updown", outlined(art("""
.........
....y....
...yyy...
..yyyyy..
.yyy.yyy.
.........
.........
.yyy.yyy.
..yyyyy..
...yyy...
....y....
.........
""")))

kit("clear", outlined(art("""
.........
.oo...oo.
.ooo.ooo.
..ooooo..
...ooo...
..ooooo..
.ooo.ooo.
.oo...oo.
.........
""")))

# ── Icons ────────────────────────────────────────────────────────────────────
ICONS = {}      # file name -> canvas, at 1x


def icon(name, text, size):
    canvas = outlined(art(text))
    if len(canvas) != size or len(canvas[0]) != size:
        raise SystemExit("icon %r is not %dx%d" % (name, size, size))
    if name in ICONS:
        raise SystemExit("icon %r drawn twice" % name)
    ICONS[name] = canvas


# Abilities, 16x16. Drawn inside a one pixel margin so the outline has room.
icon("double_jump", """
................
................
.......ww.......
......wyyw......
.....wy..yw.....
....wy....yw....
...yy......yy...
................
.......oo.......
......oRRo......
.....oR..Ro.....
....oR....Ro....
...RR......RR...
................
................
................
""", 16)

icon("triple_jump", """
................
.......ww.......
......wyyw......
.....wy..yw.....
....yy....yy....
................
.......yy.......
......yooy......
.....yo..oy.....
....oo....oo....
................
.......oo.......
......oRRo......
.....oR..Ro.....
....RR....RR....
................
""", 16)

# Cyn's strike is the three-pronged mark in assets/sprites/punch_1.png.
icon("strike", """
................
.......YY.......
......YYYY......
.....YYYYYY.....
.......YY.......
.......YY.......
......YYYY......
.....YYYYYY.....
......YYYY......
.....YY..YY.....
..Y.YY....YY.Y..
..YYY......YYY..
..YYY......YYY..
..YYYY....YYYY..
................
................
""", 16)

icon("sword", """
................
.............Wb.
............WbB.
...........WbB..
..........WbB...
.........WbB....
........WbB.....
.......WbB......
..S...WbB.......
..SS.WbB........
...SSbB.........
....SSS.........
...rRsSS........
..rR...Ss.......
.rR.............
................
""", 16)

icon("pistol", """
................
................
................
................
.SSSSSSSSSSSSS..
.STTTTTTTTTTTs..
.TTTTTTTTTTTTs..
.ttttttttttt....
..RRRt.t.t......
..RRRt.tt.......
.RRRr...........
.RRRr...........
.RRRr...........
.rrrr...........
................
................
""", 16)

icon("shockwave", """
................
.....CCCCCC.....
...CCccccccCC...
..Cc........cC..
..c..........c..
.Cc..........cC.
.Cc....uu....cC.
.Cc...u..u...cC.
.Cc...u..u...cC.
.Cc....uu....cC.
.Cc..........cC.
..c..........c..
..Cc........cC..
...CCccccccCC...
.....CCCCCC.....
................
""", 16)

icon("max_hp", """
................
............p...
............p...
..........ppppp.
............p...
..xxx.xxx...p...
.xXXxxxxxx......
.xXxxxxxxx......
.xxxxxxxxd......
..xxxxxxd.......
...xxxxd........
....xxd.........
.....d..........
................
................
................
""", 16)

icon("railgun", """
................
................
................
................
......G..G......
.tTTTTTTTTTTTt..
.TnnGGGGGGGGgTT.
.TnnngggggggnT..
.tTTTTTTTTTTt...
..tt..tvt.......
..tt..tVt.......
......ttt.......
................
................
................
................
""", 16)

icon("air_dash", """
................
................
................
................
..........yy....
...ww......yy...
............yy..
.wwwooyyyyyyyyy.
.wwwooyyyyyyyyy.
............yy..
...ww......yy...
..........yy....
................
................
................
................
""", 16)

icon("dash_down", """
................
.w....yyyy....w.
.w....yyyy....w.
......yyyy......
.w....yyyy....w.
.w....yyyy....w.
......yyyy......
..oyyyyyyyyyyo..
...oyyyyyyyyo...
....oyyyyyyo....
.....oyyyyo.....
......oyyo......
.......oo.......
................
................
................
""", 16)

# HUD glyphs, 12x12: small enough to sit on a line of text.
icon("skull", """
............
...SSSSSS...
..SWWWWWWS..
.SWWWWWWWWS.
.SWnnWWnnWS.
.SWnnWWnnWS.
.SWWWnnWWWS.
..SWWWWWWS..
...SWnWnWS..
...SWnWnWS..
............
............
""", 12)

icon("clock", """
............
....SSSS....
..SSWWWWSS..
.SWWWnWWWWS.
.SWWWnWWWWS.
.SWWWnWWWWS.
.SWWWnnnWWS.
.SWWWWWWWWS.
.SWWWWWWWWS.
..SSWWWWSS..
....SSSS....
............
""", 12)

icon("depth", """
............
.yyyyyyyyyy.
............
.....yy.....
.....yy.....
.....yy.....
..yy.yy.yy..
...yyyyyy...
....yyyy....
.....yy.....
............
............
""", 12)

icon("score", """
............
.....yy.....
.....yy.....
....ywwy....
.yyyywwyyyy.
..yywwwwyy..
...ywwwwy...
...yyyyyy...
..yyy..yyy..
..yy....yy..
............
............
""", 12)

# The longest chain of kills: a bolt, because a combo is a thing that strikes
# repeatedly and the star is already the score.
icon("combo", """
............
......wyy...
.....wyy....
....wyy.....
...wyyyyy...
..yyyyyyo...
.....yyo....
....yyo.....
...yyo......
..yoo.......
............
............
""", 12)

# Oil is black here, as it is in the show: a drop with a gunmetal rim, because
# a black drop on a black HUD is not an icon.
icon("oil", """
............
.....TT.....
....TnnT....
....TnnT....
...TnnnnT...
..TnnnnnnT..
..TnWnnnnT..
..TnWnnnnT..
..TnnWnnnT..
...TnnnnT...
....TTTT....
............
""", 12)


# ── The logo ─────────────────────────────────────────────────────────────────
# THE PIT as a drawing, not as type. The game's font is seven pixels tall and
# its outline is one font pixel, so at the size of a title the outlines of
# neighbouring letters met and the word became a plate with holes in it. A logo
# wants its own letters anyway: these are slabs, six pixels to the stroke, lit
# like the thing the game is about - red hot at the bottom of the shaft, yellow
# where it meets the air - and standing two pixels off the page.
#
# ASCENSION under it is the game's own font (the glyphs are imported from
# build_pixel_font.py, not redrawn), spaced out to exactly the width of the
# word above. Written at 1x like the icons; the menu shows it at 6.
LOGO_WORDS = "THE PIT"
LOGO_STRAP = "ASCENSION"
LOGO_HEIGHT = 24
LOGO_GAP = 5            # between letters
LOGO_SPACE = 15         # between the two words
LOGO_DEPTH = 2          # how far the letters stand off the page
LOGO_STRAP_GAP = 4      # rows between the slabs and the strap

# letter -> (width, slabs), a slab being (x, y, width, height) in the cell.
LOGO_LETTERS = {
    "T": (18, [(0, 0, 18, 6), (6, 0, 6, 24)]),
    "H": (18, [(0, 0, 6, 24), (12, 0, 6, 24), (0, 9, 18, 6)]),
    "E": (16, [(0, 0, 6, 24), (0, 0, 16, 6), (0, 9, 13, 6), (0, 18, 16, 6)]),
    "P": (18, [(0, 0, 6, 24), (0, 0, 18, 6), (12, 0, 6, 15), (0, 9, 18, 6)]),
    "I": (14, [(0, 0, 14, 6), (4, 0, 6, 24), (0, 18, 14, 6)]),
}

# The face of a letter from the top down: (first row, colour).
LOGO_FACE = [(0, (255, 224, 138)), (3, YELLOW), (8, (245, 150, 58)),
             (13, (242, 100, 46)), (19, (214, 58, 44))]
LOGO_SIDE = [(124, 28, 34), (78, 14, 24)]       # the two steps of the depth


def _logo_mask():
    """Where the slabs are: a grid of booleans, and nothing about colour."""
    placed = []         # (x, slabs)
    x = 0
    for ch in LOGO_WORDS:
        if ch == " ":
            x += LOGO_SPACE - LOGO_GAP
            continue
        letter_width, slabs = LOGO_LETTERS[ch]
        placed.append((x, slabs))
        x += letter_width + LOGO_GAP
    width = x - LOGO_GAP
    mask = [[False] * width for _ in range(LOGO_HEIGHT)]
    for left, slabs in placed:
        for sx, sy, sw, sh in slabs:
            for yy in range(sy, sy + sh):
                for xx in range(left + sx, left + sx + sw):
                    mask[yy][xx] = True

    def at(xx, yy):
        return 0 <= yy < LOGO_HEIGHT and 0 <= xx < width and mask[yy][xx]

    # Knock off every outside corner, once: a slab with square corners is a
    # rectangle, and one pixel is what makes it a piece of cut steel.
    chipped = [row[:] for row in mask]
    for yy in range(LOGO_HEIGHT):
        for xx in range(width):
            if not mask[yy][xx]:
                continue
            for dx, dy in ((-1, -1), (1, -1), (-1, 1), (1, 1)):
                if not at(xx + dx, yy) and not at(xx, yy + dy):
                    chipped[yy][xx] = False
    return chipped


def _logo_strap(width):
    """ASCENSION in the game's own face, justified to `width`."""
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from build_pixel_font import GLYPHS
    glyphs = [GLYPHS[ch][1] for ch in LOGO_STRAP]
    ink = sum(len(rows[0]) for rows in glyphs)
    gaps = len(glyphs) - 1
    spare = width - ink
    rows = [[False] * width for _ in range(len(glyphs[0]))]
    x = 0
    for i, glyph in enumerate(glyphs):
        for yy, line in enumerate(glyph):
            for xx, ch in enumerate(line):
                if ch == "#":
                    rows[yy][x + xx] = True
        # The remainder goes to the gaps from the left, a pixel each, so the
        # last letter ends exactly under the last slab.
        x += len(glyph[0]) + spare // gaps + (1 if i < spare % gaps else 0)
    return rows


def logo():
    mask = _logo_mask()
    width = len(mask[0])
    strap = _logo_strap(width)
    strap_top = 1 + LOGO_HEIGHT + LOGO_DEPTH + 1 + LOGO_STRAP_GAP
    canvas = blank(width + LOGO_DEPTH + 2, strap_top + len(strap) + 1)

    def lit(xx, yy):
        return 0 <= yy < LOGO_HEIGHT and 0 <= xx < width and mask[yy][xx]

    # The depth first, furthest step first, so the face is painted over it.
    for step in range(LOGO_DEPTH, 0, -1):
        for yy in range(LOGO_HEIGHT):
            for xx in range(width):
                if mask[yy][xx]:
                    canvas[1 + yy + step][1 + xx + step] = LOGO_SIDE[step - 1]
    for yy in range(LOGO_HEIGHT):
        colour = [c for first, c in LOGO_FACE if first <= yy][-1]
        for xx in range(width):
            if not mask[yy][xx]:
                continue
            shade = colour
            if not lit(xx, yy - 1):
                shade = PALE                                    # an edge catching the light
            elif not lit(xx, yy + 1) or not lit(xx + 1, yy):
                shade = tuple(c * 3 // 4 for c in colour)       # and one turned from it
            canvas[1 + yy][1 + xx] = shade
    for yy, line in enumerate(strap):
        for xx, on in enumerate(line):
            if on:
                canvas[strap_top + yy][1 + xx] = YELLOW
    return outlined(canvas)


# ── Output ───────────────────────────────────────────────────────────────────
def contact_sheet(pieces, scale, path, columns=8):
    """Everything on one page over two backgrounds, for looking at."""
    cell_w = max(len(c[0]) for c in pieces.values()) * scale + 12
    cell_h = max(len(c) for c in pieces.values()) * scale + 12
    names = sorted(pieces)
    rows = (len(names) + columns - 1) // columns
    image = Image.new("RGBA", (columns * cell_w, rows * cell_h), (20, 10, 18, 255))
    for i, name in enumerate(names):
        x = (i % columns) * cell_w
        y = (i // columns) * cell_h
        if (i + i // columns) % 2:
            Image.Image.paste(image, (52, 40, 52, 255), (x, y, x + cell_w, y + cell_h))
        tile = to_image(pieces[name], scale)
        image.alpha_composite(tile, (x + 6, y + 6))
    image.save(path)
    return names


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--sheet", metavar="DIR",
                        help="also write contact sheets into DIR")
    args = parser.parse_args()

    root = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
    kit_dir = os.path.join(root, "assets", "ui", "kit")
    icon_dir = os.path.join(root, "assets", "ui", "icons")
    os.makedirs(kit_dir, exist_ok=True)
    os.makedirs(icon_dir, exist_ok=True)
    for name, canvas in sorted(KIT.items()):
        to_image(canvas, KIT_SCALE).save(os.path.join(kit_dir, name + ".png"))
    for name, canvas in sorted(ICONS.items()):
        to_image(canvas, 1).save(os.path.join(icon_dir, name + ".png"))
    mark = logo()
    to_image(mark, 1).save(os.path.join(root, "assets", "ui", "logo.png"))
    print("assets/ui/kit: %d pieces at %dx" % (len(KIT), KIT_SCALE))
    print("assets/ui/icons: %d icons at 1x" % len(ICONS))
    print("assets/ui/logo.png: %dx%d at 1x" % (len(mark[0]), len(mark)))
    if args.sheet:
        os.makedirs(args.sheet, exist_ok=True)
        to_image(mark, 6).save(os.path.join(args.sheet, "sheet_logo.png"))
        for label, pieces, scale, columns in (
                ("kit", KIT, 8, 8), ("icons", ICONS, 8, 5)):
            names = contact_sheet(pieces, scale, os.path.join(args.sheet, "sheet_%s.png" % label), columns)
            print("%s sheet, left to right: %s" % (label, " ".join(names)))
    print("re-import before trusting any probe:  godot --headless --path . --import")


if __name__ == "__main__":
    sys.exit(main())
