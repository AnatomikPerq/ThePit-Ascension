#!/usr/bin/env python3
"""One-shot generator: Uzi's animation frames, derived from her one drawing.

    python -I tools/art/build_uzi_frames.py

The owner has drawn Uzi exactly once - assets/sprites/uzi/uzi_standing_1.png -
and until he draws the rest she slid around the pit as a still image. This
script fills every reserved slot in `uzi_frames.tres` with a STAND-IN made out
of that drawing, so that she moves like the other two climbers do:

    uzi_standing_2      the breath
    uzi_running_1..3    push off, pass, reach
    uzi_jumping_1       boots tucked up, fists up
    uzi_falling_1       fists thrown up, eyes shut
    uzi_attacking_1     a jab - she has no melee, but the clip must exist
    uzi_aiming_1        both hands where the railgun's grip is
    uzi_shooting_1..2   the recoil, and settling back out of it
    uzi_died            the visor with its eyes crossed out

These are placeholders, and meant to be replaced by his own drawings. Nothing
here is a redesign. Her head is never redrawn: it moves as one piece - a row
down in the breath, a pixel back in the recoil - or not at all, and the only
pixels changed on it are her eyes, one lock of hair in the fall and the tip of
a lock where a raised fist covers it. Every colour is one already in her
sprite, the canvas stays 33x40, and every frame but the jump keeps a boot on
the row the original stands on. A frame he draws simply overwrites the file of
the same name - and then this script must not be run again, because it would
put the stand-in back. It never writes `uzi_standing_1.png`.

HOW A FRAME IS MADE. The method is the one the owner used for Cyn and Tessa,
read off their frames by diffing them: the head never moves in a run, the body
sways a pixel either way under it, and only the legs are really redrawn; a
breath is everything above the legs sinking one row; a fall is the same body
with `> <` for eyes. So each frame below starts as a copy of the original and
is then changed by a short list of explicit operations - "move these rows one
pixel left", "paint this block here" - and the blocks are pictures: one
character is one pixel, the letters are PALETTE, `.` is empty and a space
leaves whatever was there. Where a frame goes further than his do - arms that
leave her hips, which none of Cyn's ever do - it says so at the frame.

The blocks only fit the drawing they were made against, so the script checks a
fingerprint of `uzi_standing_1.png` first and refuses to run if it has been
repainted. That is the moment to draw the other frames by hand, not to re-run
a generator.

Like every `build_*` generator here this is not part of the build: it is
deterministic, re-running it overwrites the PNGs, and the project has to be
re-imported in EDITOR mode afterwards before anything will show the change:

    godot --headless --path . --import
    godot --headless --path . -s tools/build_sprite_frames.gd
"""

import hashlib
import sys
from pathlib import Path

from PIL import Image

DIR = Path(__file__).resolve().parents[2] / "assets" / "sprites" / "uzi"
SOURCE = "uzi_standing_1.png"

# sha256 over the RGBA bytes of the drawing every block below was measured
# against. Not the file's hash: re-saving the same pixels is not a repaint.
SOURCE_PIXELS = "8d2896378980cd46c805452a01b365ee4b8f7c791c181543f761d046bc351d71"

# Every colour is sampled from her sprite; the script verifies that at start.
PALETTE = {
    "#": (1, 1, 1, 255),        # the outline
    "a": (46, 18, 66, 255),     # hair in shadow, and the visor glass
    "d": (66, 44, 108, 255),    # hair
    "e": (114, 67, 167, 255),   # hair lit, and the purple trim on the jacket
    "g": (221, 153, 253, 255),  # her eyes
    "h": (217, 201, 237, 255),  # the face plate
    "l": (140, 126, 164, 255),  # face plate, shaded
    "p": (116, 109, 141, 255),  # face plate in deep shade, and the neck
    "b": (22, 26, 33, 255),     # jacket and beanie, dark
    "c": (38, 45, 55, 255),     # jacket and beanie, lit
    "i": (232, 213, 179, 255),  # hand
    "n": (190, 156, 118, 255),  # hand, shaded
    "o": (117, 76, 73, 255),    # hand, the dark of the fist
    "s": (163, 122, 97, 255),   # hand, one knuckle
    "j": (61, 57, 85, 255),     # stocking and cuff
    "m": (124, 125, 145, 255),  # the pale band on both
    "f": (41, 38, 58, 255),     # boot
    "k": (83, 76, 109, 255),    # boot, lit
}
CLEAR = (0, 0, 0, 0)

# Where things are in the original. Rows are counted from the top of the
# canvas, columns from its left.
HEAD_TOP = 3        # first row with anything in it
BODY_TOP = 22       # first row that is all body: below the chin and the hair
BODY_BOTTOM = 30    # the hem, and the bottom of both fists
LEGS_TOP = 31
FLOOR = 39          # the soles
WIDTH = 33

# The avatar's collision box does not know which frame is showing, so a frame
# whose boots are not on FLOOR hovers. Only these may: build() checks the rest.
AIRBORNE = ("uzi_jumping_1",)

# The big blocks - a body, a pair of legs - are 26 pixels wide and start at
# this column, which leaves room on the left for a boot kicked out behind her
# and on the right for a fist held out in front. Their columns, to count along:
#
#     00000000111111111122222222
#     23456789012345678901234567
LEFT = 2

# ── The eyes ────────────────────────────────────────────────────────────────
# Both are three wide and three tall, at rows 15-17: columns 14-16 and 19-21.
EYE_ROW = 15
EYE_LEFT = 14
EYE_RIGHT = 19

# Looking at something: the top row goes dark, the way Tessa's do when she
# swings. Half a lid.
EYES_NARROW = ("aaa", "ggg", "agg")
# Screwed shut. Cyn falls with exactly these.
EYE_SHUT_LEFT = ("gaa", "agg", "gaa")    # >
EYE_SHUT_RIGHT = ("aag", "gga", "aag")   # <
# A worker drone's dead visor. Drawn in the dimmer of her two purples, so it
# reads as a screen that has gone out and not as a third expression.
EYES_DEAD = ("eae", "aea", "eae")


def eyes(img, left, right=None):
    block(img, EYE_LEFT, EYE_ROW, left)
    block(img, EYE_RIGHT, EYE_ROW, right if right is not None else left)


# ── Operations ──────────────────────────────────────────────────────────────
def block(img, x, y, rows):
    """Paint a picture with its top-left pixel at (x, y)."""
    width = len(rows[0])
    for dy, row in enumerate(rows):
        if len(row) != width:
            raise ValueError("ragged block at row %d: %r" % (dy, row))
        for dx, ch in enumerate(row):
            if ch == " ":
                continue
            img.putpixel((x + dx, y + dy), CLEAR if ch == "." else PALETTE[ch])


def move(img, top, bottom, dx, dy):
    """Slide every pixel in rows top..bottom by (dx, dy).

    What it leaves behind is empty, and its own empty pixels do not erase what
    they land on - it moves the drawing, not the rectangle."""
    box = (0, top, WIDTH, bottom + 1)
    piece = img.crop(box)
    img.paste(CLEAR, box)
    img.paste(piece, (dx, top + dy), piece)


def sway(img, dx):
    """Lean the body one pixel under a head that stays where it is.

    This is the whole of how Cyn's and Tessa's bodies move in a run. Rows
    22-30 slide; the neck and the far shoulder in row 22 are put back, because
    they hang from the chin and the chin has not moved."""
    neck = img.crop((15, BODY_TOP, 20, BODY_TOP + 1))
    move(img, BODY_TOP, BODY_BOTTOM, dx, 0)
    img.paste(CLEAR, (15, BODY_TOP, 21, BODY_TOP + 1))
    img.paste(neck, (15, BODY_TOP))
    if dx < 0:
        # The far shoulder stayed and the sleeve under it left: close the line.
        img.putpixel((18, BODY_TOP + 1), PALETTE["#"])


def legs(img, rows):
    """Replace everything from the hips down."""
    block(img, LEFT, LEGS_TOP, rows)


# ── standing_2: the breath ──────────────────────────────────────────────────
def standing_2(img):
    # Everything above the legs sinks one row, which is how cyn_standing_2 and
    # tessa_standing_2 breathe. Her legs are left alone: the hem comes down
    # over the top of them.
    move(img, HEAD_TOP, BODY_BOTTOM, 0, 1)
    # The near fist hangs a pixel below the hem and now has the gap between
    # her legs under it: give it its outline back.
    block(img, 15, LEGS_TOP + 1, ("##",))


# ── running ─────────────────────────────────────────────────────────────────
# Three frames at 150 ms, and the boots are the owner's own two - slid, never
# redrawn. 1: one boot has landed in front and the other is leaving the ground
# behind her. 2: the planted boot is under her and the other passes it, lifted.
# 3: a boot is down behind and the other reaches ahead, in the air - which is
# the one that has landed when the loop comes back round to 1. Wide, narrow,
# wide: that is what reads as running at this size, where a boot moving one
# pixel reads as nothing at all. The body leans back, stands, leans forward.
def running_1(img):
    sway(img, -1)
    legs(img, (
        ".........#j####j#.........",
        "........#m#....#m#........",
        "......####......#j#.......",
        ".....#fk#......####.......",
        ".....#ff#......#fk#.......",
        "....#ff#.......#ff#.......",
        "....#fkk#.....#ffk##......",
        "....#####.....#fffkk#.....",
        "..............#######.....",
    ))


def running_2(img):
    legs(img, (
        "...........#j###j#........",
        "...........####m#.........",
        "..........#fk##j#.........",
        "..........#ff####.........",
        ".........#ff##fk#.........",
        ".........#fkk#ff#.........",
        ".........#####fk##........",
        "............#fffkk#.......",
        "............#######.......",
    ))


def running_3(img):
    sway(img, 1)
    legs(img, (
        "............#j###j#.......",
        "..........##m#..####......",
        ".........#jj#...#fk#......",
        ".........####...#ff#......",
        "........#fk#...#ffk##.....",
        "........#ff#...#fffkk#....",
        ".......#ff#....#######....",
        ".......#fkk#..............",
        ".......#####..............",
    ))


# ── jumping_1 ───────────────────────────────────────────────────────────────
def jumping_1(img):
    # Going up. The far fist comes out to the side, as Cyn's does; the near
    # one is pulled up two rows; both boots leave the floor, the near knee
    # higher. With the fists gone from her hips the hem of the jacket shows.
    block(img, LEFT, BODY_TOP, (
        ".......#b##bc#p#c#..##....",
        ".......#cc###b#bcc##in#...",
        ".......#bjm#bcec#bciioi#..",
        "........##jm#in#####on#...",
        "..........##iiis#...##....",
        "...........#iioi#.........",
        "..........#b#on#b#........",
        ".........#bbb##cb#........",
        ".........#########........",
    ))
    legs(img, (
        "...........#j###j#........",
        "..........######m#........",
        ".........#fk#.####........",
        ".........#ff#.#fk#........",
        "........#ff#..#ff#........",
        "........#fkk##ffk##.......",
        "........######fffkk#......",
        ".............#######......",
        "..........................",
    ))


# ── falling_1 ───────────────────────────────────────────────────────────────
def falling_1(img):
    eyes(img, EYE_SHUT_LEFT, EYE_SHUT_RIGHT)
    # Both fists thrown up. The near arm keeps its sleeve where the original
    # has it and bends at the elbow, so the fist comes up beside her shoulder
    # in the empty corner under her hair - straight out, it left her body a
    # bare column and she stopped looking like herself. The far arm is short
    # enough to go straight; its fist covers the tip of a lock.
    block(img, LEFT, BODY_TOP - 2, (
        "   ##               ##    ",
        "  #in#            # in#   ",
    ))
    block(img, LEFT, BODY_TOP, (
        ".#iioi##b##bc#p#ccciioi#..",
        "..#on####cb##b#b#bc#on#...",
        "...#jm###bb#bcec###.##....",
        "....#ccccc##bcce#.........",
        ".....#bbbb##bcce#.........",
        "......######bccc#.........",
        "..........#bbcccb#........",
        ".........#bbbcccb#........",
        ".........#########........",
    ))
    # The loose lock on that side is lifted a row by the air going past.
    block(img, 25, 15, (
        " aa",
        "  .",
        " . ",
        ".  ",
    ))
    # The near boot stays on the row it lands on, so touching down does not
    # pop her a pixel; the far leg hangs loose.
    legs(img, (
        "...........#j###j#........",
        "..........#m#...#m#.......",
        ".........#jj#..####.......",
        ".........####..#fk#.......",
        "........#fk#...#ff#.......",
        "........#ff#..#ffk##......",
        ".......#ff#...#fffkk#.....",
        ".......#fkk#..#######.....",
        ".......#####..............",
    ))


# ── aiming_1, and what is built on it ───────────────────────────────────────
# The railgun is a separate sprite drawn over her, turning about its grip, and
# the grip is pinned at the bottom-right corner of her chin (`grip_offset` in
# data/weapons/railgun.tres, which is column 19.5, row 21 of this canvas). The
# gun is thick enough to hide anything within six pixels of that point at any
# angle, so both hands go there and what is actually SEEN of this pose is the
# near elbow, the forearm across her and her hips with no fists on them.
ARMS_ON_THE_GRIP = (
    ".......#b##bc#p#c#in##....",
    "........#cb##b#b#iiisi#...",
    "........#bb#bce##iioin#...",
    ".......#cc#####jm#on###...",
    ".......#bcccbccj####......",
    "........#########.........",
    "..........#bbcccb#........",
    ".........#bbbcccb#........",
    ".........#########........",
)


# Holding that much gun, she plants her boots: each a pixel further out.
BRACED = (
    "...........#j###j#........",
    ".........##m#...#m#.......",
    "........#jj#....#j#.......",
    "........####...####.......",
    ".......#fk#....#fk#.......",
    ".......#ff#....#ff#.......",
    "......#ff#....#ffk##......",
    "......#fkk#...#fffkk#.....",
    "......#####...#######.....",
)


def aiming_1(img):
    eyes(img, EYES_NARROW)
    block(img, LEFT, BODY_TOP, ARMS_ON_THE_GRIP)
    legs(img, BRACED)


def shooting_1(img):
    # The shot. Everything above the legs is knocked a pixel back over boots
    # that hold, and she flinches.
    aiming_1(img)
    eyes(img, EYE_SHUT_LEFT, EYE_SHUT_RIGHT)
    move(img, HEAD_TOP, BODY_BOTTOM, -1, 0)


def shooting_2(img):
    # Coming back out of it: upright again, one eye still shut. The clip does
    # not loop, so this is the frame she holds until the gun has settled.
    aiming_1(img)
    block(img, EYE_LEFT, EYE_ROW, EYE_SHUT_LEFT)


# ── attacking_1 ─────────────────────────────────────────────────────────────
def attacking_1(img):
    # She has no melee and nothing plays this, but a CharacterDef must carry
    # the clip. A jab: the near arm straight out in front of her, the far fist
    # still on her hip, the same planted boots.
    eyes(img, EYES_NARROW)
    # The fist comes up under a lock of hair; its tip becomes the fist's edge.
    block(img, 20, BODY_TOP - 1, ("#",))
    block(img, LEFT, BODY_TOP, (
        ".......#b##bc#p#c#in#.....",
        "........#cbccbcjmiiis#....",
        "........#bbbccbjmiioi#....",
        "........##########on#.....",
        "...........#bccec###......",
        "...........#bcccc#in#.....",
        "..........#bbccc#iioi#....",
        ".........#bbbccc##on##....",
        ".........############.....",
    ))
    legs(img, BRACED)


# ── died ────────────────────────────────────────────────────────────────────
def died(img):
    # Upright, like cyn_died: the game lays the drawing on its back itself.
    eyes(img, EYES_DEAD)


FRAMES = {
    "uzi_standing_2": standing_2,
    "uzi_running_1": running_1,
    "uzi_running_2": running_2,
    "uzi_running_3": running_3,
    "uzi_jumping_1": jumping_1,
    "uzi_falling_1": falling_1,
    "uzi_attacking_1": attacking_1,
    "uzi_aiming_1": aiming_1,
    "uzi_shooting_1": shooting_1,
    "uzi_shooting_2": shooting_2,
    "uzi_died": died,
}


def source():
    img = Image.open(DIR / SOURCE).convert("RGBA")
    if hashlib.sha256(img.tobytes()).hexdigest() != SOURCE_PIXELS:
        sys.exit(
            "%s is not the drawing these frames were made from.\n"
            "It has been repainted, so the blocks in this script no longer fit "
            "it - draw the\nother frames to match by hand instead of "
            "regenerating the stand-ins." % SOURCE)
    used = {colour for _, colour in img.getcolors(img.width * img.height)}
    strangers = [k for k, v in PALETTE.items() if v not in used]
    if strangers:
        sys.exit("PALETTE has colours that are not in her sprite: %s" % strangers)
    return img


def build():
    """Every frame, by file stem. Nothing is written."""
    base = source()
    out = {}
    for name, draw in FRAMES.items():
        frame = base.copy()
        draw(frame)
        on_floor = any(frame.getpixel((x, FLOOR))[3] for x in range(WIDTH))
        if on_floor == (name in AIRBORNE):
            sys.exit("%s: boots %s the floor row" % (
                name, "are on" if on_floor else "have left"))
        out[name] = frame
    return out


def main():
    for name, frame in build().items():
        frame.save(DIR / (name + ".png"))
        print("wrote assets/sprites/uzi/%s.png" % name)
    print("now re-import in EDITOR mode, then re-run tools/build_sprite_frames.gd")


if __name__ == "__main__":
    main()
