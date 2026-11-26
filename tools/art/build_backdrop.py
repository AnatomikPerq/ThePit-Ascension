#!/usr/bin/env python3
"""One-shot generator for everything under assets/backdrop/.

    python -I tools/art/build_backdrop.py                 # writes assets/backdrop/*.png
    python -I tools/art/build_backdrop.py --preview DIR   # ... and mock frames into DIR

Like every tools/build_* script this is NOT part of the build: it produced the
textures once, and it is here so that their origin is traceable and so that the
backdrop can be re-cut when the owner draws a new enemy. Re-running it
overwrites what is there.

What it makes is deliberately not *painted*. Every layer is composed out of the
sprites the game already has (assets/sprites/golem_*.png, slime_*.png,
bomb_falling_*.png, wall_map.png, platform_part.png), pushed into a narrow band
of values so they read as "the same things, a long way off". The few shapes that
have no sprite to come from - a chain link, a pipe, a cable, the moon - are
drawn pixel by pixel in flat colours with no anti-aliasing, at the game's own
pixel size, so nothing in the backdrop is smoother than the things in front of
it.

Depth is NOT baked in. The textures hold their local contrast; how far away a
layer looks is `fog_amount` on its material in scenes/fx/Backdrop.tscn, and what
colour the air is comes from the WorldTheme gradients. Repainting a mood is an
inspector edit, not a re-run of this file.

Deterministic: every draw comes from a random.Random seeded with a literal, and
the output is byte-identical between runs. Needs Python 3 and Pillow, nothing
else.

AFTER RUNNING IT: re-import, or every game-mode run keeps showing the old
textures and agrees with itself perfectly (CLAUDE.md, section 5):

    godot --headless --path . --import
"""

import math
import os
import random
import sys

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
SPRITES = os.path.join(ROOT, "assets", "sprites")
OUT = os.path.join(ROOT, "assets", "backdrop")

CLEAR = (0, 0, 0, 0)


# -- small tools ---------------------------------------------------------------
def sprite(name):
    return Image.open(os.path.join(SPRITES, name)).convert("RGBA")


def clamp8(v):
    return 0 if v < 0 else 255 if v > 255 else int(v + 0.5)


def tone(img, lo, hi, keep=0.35, gamma=1.0):
    """Push a sprite into the value band lo..hi, keeping a little of its hue.

    Black becomes `lo`, white becomes `hi`. `keep` is how much of the original
    chroma survives - 0 is a grey statue, 1 is the sprite merely dimmed. Alpha is
    made hard: a backdrop with soft edges stops looking like pixel art.
    """
    out = Image.new("RGBA", img.size, CLEAR)
    src = img.load()
    dst = out.load()
    chroma = keep * (hi - lo) / 255.0 * 2.2
    for y in range(img.height):
        for x in range(img.width):
            r, g, b, a = src[x, y]
            if a < 128:
                continue
            lum = 0.299 * r + 0.587 * g + 0.114 * b
            v = lo + (hi - lo) * ((lum / 255.0) ** gamma)
            dst[x, y] = (
                clamp8(v + (r - lum) * chroma),
                clamp8(v + (g - lum) * chroma),
                clamp8(v + (b - lum) * chroma),
                255,
            )
    return out


def outlined(img, colour):
    """The sprite with a one-pixel rim of `colour` around it.

    This is what keeps a heap of overlapping heads from turning to mud: each one
    carries its own crevice with it.
    """
    w, h = img.size
    out = Image.new("RGBA", (w + 2, h + 2), CLEAR)
    src = img.load()
    dst = out.load()
    rim = colour + (255,)
    for y in range(h):
        for x in range(w):
            if src[x, y][3] < 128:
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                dst[x + 1 + dx, y + 1 + dy] = rim
    out.alpha_composite(img, (1, 1))
    return out


def turned(img, quarter_turns, flip):
    if flip:
        img = img.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    for _ in range(quarter_turns % 4):
        img = img.transpose(Image.Transpose.ROTATE_90)
    return img


def paste(canvas, img, x, y, wrap_x=True, wrap_y=True):
    """Composite `img` at (x, y), wrapping round the edges so the canvas tiles."""
    cw, ch = canvas.size
    xs = (x - cw, x, x + cw) if wrap_x else (x,)
    ys = (y - ch, y, y + ch) if wrap_y else (y,)
    for px in xs:
        for py in ys:
            x0, y0 = max(px, 0), max(py, 0)
            x1, y1 = min(px + img.width, cw), min(py + img.height, ch)
            if x0 >= x1 or y0 >= y1:
                continue
            part = img.crop((x0 - px, y0 - py, x1 - px, y1 - py))
            canvas.alpha_composite(part, (x0, y0))


def put(canvas, x, y, colour, wrap_x=True, wrap_y=True):
    cw, ch = canvas.size
    if wrap_x:
        x %= cw
    if wrap_y:
        y %= ch
    if 0 <= x < cw and 0 <= y < ch:
        canvas.putpixel((x, y), colour + (255,) if len(colour) == 3 else colour)


def rect(canvas, x, y, w, h, colour, wrap_x=True, wrap_y=True):
    for yy in range(y, y + h):
        for xx in range(x, x + w):
            put(canvas, xx, yy, colour, wrap_x, wrap_y)


def tile_noise(w, h, rng, waves=7, max_freq=4):
    """A smooth field over the canvas that wraps on both axes: a handful of
    cosines whose frequencies are whole numbers of the canvas size."""
    terms = []
    for _ in range(waves):
        fx = rng.randint(-max_freq, max_freq)
        fy = rng.randint(-max_freq, max_freq)
        if fx == 0 and fy == 0:
            fx = 1
        amp = 1.0 / (1.0 + math.hypot(fx, fy))
        terms.append((fx, fy, amp, rng.random() * math.tau))
    total = sum(t[2] for t in terms)

    def at(x, y):
        v = 0.0
        for fx, fy, amp, phase in terms:
            v += amp * math.cos(math.tau * (fx * x / w + fy * y / h) + phase)
        return v / total

    return at


def limit_palette(img, colours):
    """Collapse the canvas to `colours` flat colours and hard alpha."""
    alpha = img.getchannel("A").point(lambda a: 255 if a >= 128 else 0)
    flat = img.convert("RGB").quantize(
        colors=colours, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE
    ).convert("RGB")
    out = flat.convert("RGBA")
    out.putalpha(alpha)
    # A fully transparent pixel still has a colour, and a GPU filtering across the
    # edge would bleed it in. The game samples nearest, but keep them black anyway.
    px = out.load()
    for y in range(out.height):
        for x in range(out.width):
            if px[x, y][3] == 0:
                px[x, y] = CLEAR
    return out


def save(img, name):
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, name)
    img.save(path, optimize=True)
    print("  %-22s %4dx%-4d %6.1f KB" % (name, img.width, img.height, os.path.getsize(path) / 1024.0))


# -- the cast ------------------------------------------------------------------
def cast():
    """Everything the heaps are made of: the owner's sprites, cut where needed."""
    wall = sprite("wall_map.png")
    truss = sprite("platform_part.png")
    return {
        "golem_dead": sprite("golem_active.png"),      # the dome with nothing on it
        "golem_warn": sprite("golem_falling.png"),     # the dome with the triangle
        "slime": sprite("slime_falling.png"),
        "slime_flat": sprite("slime_active.png"),
        "bomb": sprite("bomb_falling_1.png"),
        "rock_a": wall.crop((0, 0, 24, 20)),
        "rock_b": wall.crop((30, 8, 56, 32)),
        "truss": truss,
    }


# -- far: a wall of heaped dead drones ------------------------------------------
FAR_SIZE = 1024
FAR_WEIGHTS = (
    ("golem_dead", 36), ("golem_warn", 7), ("slime", 15), ("slime_flat", 9),
    ("bomb", 7), ("rock_a", 10), ("rock_b", 10), ("truss", 6),
)


def build_far(parts):
    rng = random.Random(0xFA2)
    size = FAR_SIZE
    canvas = Image.new("RGBA", (size, size), CLEAR)
    density = tile_noise(size, size, rng, waves=9, max_freq=3)

    names = [n for n, _ in FAR_WEIGHTS]
    weights = [w for _, w in FAR_WEIGHTS]
    # Four depths of the same heap. The deepest is barely there; the nearest
    # carries the whole range. Toned once per (part, depth) rather than per stamp.
    bands = ((40, 82), (46, 104), (52, 126), (58, 150))
    crevice = (26, 26, 28)
    toned = {}
    for name in names:
        for depth, (lo, hi) in enumerate(bands):
            toned[(name, depth)] = tone(parts[name], lo, hi, keep=0.4)

    stamps = []
    cell = 12
    for gy in range(0, size, cell):
        for gx in range(0, size, cell):
            x = gx + rng.randrange(cell)
            y = gy + rng.randrange(cell)
            n = density(x, y)
            # Nothing at all where the field is low: those holes are the far side
            # of the shaft, and they are what makes this a heap and not wallpaper.
            edge = (n + 0.10) / 0.22
            if rng.random() > edge:
                continue
            name = rng.choices(names, weights)[0]
            depth = min(3, int(rng.random() * 2.2 + max(0.0, n) * 3.0))
            stamps.append((depth, rng.random(), x, y, name, rng.randrange(4), rng.random() < 0.5))

    stamps.sort()
    for depth, _, x, y, name, turns, flip in stamps:
        img = outlined(turned(toned[(name, depth)], turns, flip), crevice)
        paste(canvas, img, x - img.width // 2, y - img.height // 2)
    return limit_palette(canvas, 20)


# -- mid: the structure crossing the shaft -------------------------------------
MID_W, MID_H = 1024, 1024
STEEL = ((14, 14, 16), (38, 38, 42), (62, 62, 66), (88, 92, 96))


def truss_run(parts, length, lo, hi):
    """`length` pixels of the platform truss, end to end, in the given band."""
    piece = tone(parts["truss"], lo, hi, keep=0.55)
    out = Image.new("RGBA", (length, piece.height), CLEAR)
    for x in range(0, length, piece.width):
        out.alpha_composite(piece.crop((0, 0, min(piece.width, length - x), piece.height)), (x, 0))
    return out


def sheared(img, rise, run):
    """Lean a horizontal strip so it climbs `rise` pixels every `run`.

    Whole columns move, so every pixel stays a pixel - this is how a diagonal
    girder is drawn without a rotated, resampled mess.
    """
    extra = abs(rise) * img.width // run
    out = Image.new("RGBA", (img.width, img.height + extra), CLEAR)
    for x in range(img.width):
        dy = rise * x // run
        if rise < 0:
            dy += extra
        out.alpha_composite(img.crop((x, 0, x + 1, img.height)), (x, dy))
    return out


def pylon(parts, height, lo, hi):
    """A lattice tower: two upright trusses and a rung between them."""
    upright = truss_run(parts, height, lo, hi).transpose(Image.Transpose.ROTATE_90)
    rung = truss_run(parts, 32, lo, hi)
    out = Image.new("RGBA", (64, height), CLEAR)
    for y in range(40, height, 128):
        out.alpha_composite(rung, (16, y))
    out.alpha_composite(upright, (0, 0))
    out.alpha_composite(upright, (48, 0))
    return out


def pipe(canvas, x, y, length, thick, shades, flange_every=96, vertical=False, wrap=True):
    """A pipe: dark underside, lit top, a flange every so often."""
    dark, body, lit, glint = shades
    for i in range(length):
        for t in range(thick):
            if t == 0 or t == thick - 1:
                colour = dark
            elif t == 1:
                colour = lit
            elif t == 2 and i % 7 < 4:
                colour = glint
            else:
                colour = body
            if vertical:
                put(canvas, x + t, y + i, colour, wrap, wrap)
            else:
                put(canvas, x + i, y + t, colour, wrap, wrap)
        if i % flange_every in (0, 1, 2, 3):
            for t in range(-2, thick + 2):
                colour = dark if i % flange_every in (0, 3) or t in (-2, thick + 1) else lit
                if vertical:
                    put(canvas, x + t, y + i, colour, wrap, wrap)
                else:
                    put(canvas, x + i, y + t, colour, wrap, wrap)


def cable(canvas, x0, y0, x1, y1, sag, colours, thick=2):
    """A cable hanging between two points, drawn as a staircase of whole pixels.
    Returns the lowest point, so something can be hung from it."""
    dark, lit = colours
    lowest = (x0, y0)
    prev_y = None
    step = 1 if x1 >= x0 else -1
    for x in range(x0, x1 + step, step):
        t = (x - x0) / float(x1 - x0)
        y = int(round(y0 + (y1 - y0) * t + sag * 4.0 * t * (1.0 - t)))
        ys = [y] if prev_y is None else list(range(min(prev_y, y), max(prev_y, y) + 1))
        for yy in ys:
            put(canvas, x, yy, lit)
            for k in range(1, thick):
                put(canvas, x, yy + k, dark)
        if y > lowest[1]:
            lowest = (x, y)
        prev_y = y
    return lowest


def build_mid(parts):
    rng = random.Random(0x31D)
    canvas = Image.new("RGBA", (MID_W, MID_H), CLEAR)

    # Two towers, the full height of the tile, so they run the whole climb.
    towers = (176, 742)
    tower = pylon(parts, MID_H, 30, 92)

    # Braces from tower to tower at a clean 1:2, zig-zagging up the shaft. Laid
    # down first, and a few pixels long at both ends, so each one disappears
    # behind the tower it lands on instead of stopping in mid-air.
    inner = towers[1] - (towers[0] + 64)            # the gap between the two
    outer = MID_W - (towers[1] + 64) + towers[0]    # the gap that wraps the tile
    spans = (
        (towers[0] + 58, 96, inner + 12, 1), (towers[0] + 58, 560, inner + 12, -1),
        (towers[1] + 58, 330, outer + 12, -1), (towers[1] + 58, 790, outer + 12, 1),
    )
    for x, y, length, rise in spans:
        paste(canvas, sheared(truss_run(parts, length, 26, 80), rise, 2), x, y)

    # One fat pipe across the whole shaft and a thinner one dropping out of it.
    pipe(canvas, 0, 468, MID_W, 9, STEEL)
    pipe(canvas, 470, 477, 300, 6, STEEL, flange_every=75, vertical=True)
    pipe(canvas, 470, 777, 272, 6, STEEL, flange_every=68)

    for x in towers:
        paste(canvas, tower, x, 0)

    # Cables slung between the towers, and a dead drone on the end of two of them.
    hook_dark, hook_lit = (20, 20, 22), (58, 60, 64)
    hung = (
        (towers[0] + 60, 240, towers[1] + 4, 210, 90, "scrap"),
        (towers[0] + 60, 640, towers[1] + 4, 690, 120, None),
        (towers[1] + 60, 900, MID_W + towers[0] + 4, 860, 70, "scrap"),
        (towers[1] + 60, 420, MID_W + towers[0] + 4, 400, 60, None),
    )
    for x0, y0, x1, y1, sag, load in hung:
        low = cable(canvas, x0, y0, x1, y1, sag, (hook_dark, hook_lit))
        if load is None:
            continue
        # A short drop line and a length of broken girder on the end of it.
        #
        # NOT a drone head, here or on the near layer's chains, though the cast is
        # full of them and it was the first thing tried. A dim dome hanging in
        # mid-air is, at a glance, a petrified golem - and a petrified golem is
        # something the player stands on. The far heap can be made of heads
        # because nobody mistakes a wall for a foothold; a single one dangling
        # next to the platforms is a different matter.
        drop = rng.randint(14, 30)
        for k in range(drop):
            put(canvas, low[0], low[1] + k, hook_lit)
        scrap = outlined(turned(truss_run(parts, 32 + 16 * rng.randrange(3), 24, 84), 1, False), hook_dark)
        paste(canvas, scrap, low[0] - scrap.width // 2, low[1] + drop - 2)
    return limit_palette(canvas, 20)


# -- near: chains and conduit along the walls -----------------------------------
NEAR_W, NEAR_H = 1024, 1024
# The near layer does not drift sideways (scroll_scale.x is 1 in the scene) and
# is laid 24 world pixels - 12 of these - to the left of the shaft, so this is
# where the inner face of each wall falls on the texture.
NEAR_WALL_L, NEAR_WALL_R = 12, 1012

CHAIN = (
    ".XX.",
    "X..X",
    "X..X",
    "X..X",
    "X..X",
    ".XX.",
    ".HH.",
    ".HH.",
    ".HH.",
    ".HH.",
)
HOOK = (
    ".HH...",
    ".HH...",
    ".XX...",
    ".XX..X",
    ".XX..X",
    "..XXX.",
)


def stamp_rows(canvas, rows, x, y, colours):
    for dy, row in enumerate(rows):
        for dx, ch in enumerate(row):
            if ch in colours:
                put(canvas, x + dx, y + dy, colours[ch])


def chain(canvas, x, y, length, colours):
    """A chain hanging from (x, y). Returns the y it ends at."""
    link = len(CHAIN)
    for i in range(length // link):
        stamp_rows(canvas, CHAIN, x, y + i * link, colours)
        # One bright pixel on the shoulder of every other link: metal, not rope.
        if i % 2 == 0:
            put(canvas, x, y + i * link + 1, colours["G"])
    return y + (length // link) * link


def bracket(canvas, parts, wall_x, y, reach, to_right):
    """An arm off the wall with a strut under it - something to hang a chain on."""
    arm = truss_run(parts, reach, 18, 60)
    strut = sheared(truss_run(parts, min(reach, 64), 14, 48), 1 if to_right else -1, 1)
    if to_right:
        paste(canvas, strut.transpose(Image.Transpose.FLIP_LEFT_RIGHT), wall_x, y + 14)
        paste(canvas, arm, wall_x, y)
    else:
        paste(canvas, strut.transpose(Image.Transpose.FLIP_LEFT_RIGHT), wall_x - strut.width, y + 14)
        paste(canvas, arm, wall_x - reach, y)


def conduit(canvas, x, colours, rng, clamp_every=128):
    """Cables clipped to the wall, wandering a pixel or two, closing on themselves
    at the bottom of the tile so the join does not show."""
    dark, lit = colours
    lanes = 3
    offsets = [0] * lanes
    runs = [rng.randint(18, 50) for _ in range(lanes)]
    for y in range(NEAR_H):
        for lane in range(lanes):
            runs[lane] -= 1
            # Walk back to zero in the last stretch.
            if y > NEAR_H - 60:
                if offsets[lane] != 0 and runs[lane] <= 0:
                    offsets[lane] -= 1 if offsets[lane] > 0 else -1
                    runs[lane] = 10
            elif runs[lane] <= 0:
                offsets[lane] = max(-2, min(2, offsets[lane] + rng.choice((-1, 1))))
                runs[lane] = rng.randint(18, 50)
            cx = x + lane * 5 + offsets[lane]
            put(canvas, cx, y, lit)
            put(canvas, cx + 1, y, dark)
        if y % clamp_every in (0, 1, 2):
            for cx in range(x - 3, x + lanes * 5 + 2):
                put(canvas, cx, y, lit if y % clamp_every == 1 else dark)


def build_near(parts):
    rng = random.Random(0x4EA2)
    canvas = Image.new("RGBA", (NEAR_W, NEAR_H), CLEAR)
    # The two kinds of link are close in value on purpose. Further apart, the
    # darker one drops out against dark air and the chain reads as a dashed line.
    metal = {"X": (40, 40, 44), "H": (58, 58, 64), "G": (104, 110, 116)}
    wire = ((14, 14, 16), (44, 46, 50))

    conduit(canvas, NEAR_WALL_L + 8, wire, rng)
    conduit(canvas, NEAR_WALL_R - 22, wire, rng)

    # (side, y of the arm, how far it reaches, chain length, what hangs)
    rigs = (
        ("L", 70, 96, 190, "truss"),
        ("R", 250, 128, 260, "hook"),
        ("L", 470, 64, 130, "hook"),
        ("R", 610, 96, 170, "truss"),
        ("L", 790, 128, 150, "hook"),
        ("R", 900, 64, 90, "truss"),
    )
    for side, y, reach, length, load in rigs:
        to_right = side == "L"
        wall_x = NEAR_WALL_L if to_right else NEAR_WALL_R
        bracket(canvas, parts, wall_x, y, reach, to_right)
        cx = wall_x + reach - 10 if to_right else wall_x - reach + 6
        end = chain(canvas, cx, y + 16, length, metal)
        if load == "hook":
            stamp_rows(canvas, HOOK, cx, end, metal)
            continue
        stamp_rows(canvas, HOOK[:3], cx, end, metal)
        # A length of girder, never a drone head - see build_mid for why.
        body = turned(truss_run(parts, 64, 0, 255), 1, False)
        hung = outlined(tone(body, 18, 64, keep=0.5), wire[0])
        paste(canvas, hung, cx + 2 - hung.width // 2, end + 2)
    return limit_palette(canvas, 16)


# -- debris: what falls past in the distance ------------------------------------
def build_debris(parts):
    """Four frames in a row for CPUParticles2D to pick from.

    Drawn LIGHT, unlike the layers. Particles take a CanvasItemMaterial rather
    than the fog shader, so the only thing that can colour them is `modulate`,
    and a multiply can only take light away: a dim sheet could never be anything
    but a black blob against the air. Backdrop.debris_presence decides how much
    of this is left."""
    names = ("golem_dead", "slime", "golem_warn", "rock_a")
    cell = 34
    sheet = Image.new("RGBA", (cell * len(names), cell), CLEAR)
    for i, name in enumerate(names):
        img = outlined(tone(parts[name], 150, 255, keep=0.3), (100, 100, 106))
        sheet.alpha_composite(img, (i * cell + (cell - img.width) // 2, (cell - img.height) // 2))
    return limit_palette(sheet, 12)


# -- dressing ------------------------------------------------------------------
BAYER8 = (
    (0, 32, 8, 40, 2, 34, 10, 42),
    (48, 16, 56, 24, 50, 18, 58, 26),
    (12, 44, 4, 36, 14, 46, 6, 38),
    (60, 28, 52, 20, 62, 30, 54, 22),
    (3, 35, 11, 43, 1, 33, 9, 41),
    (51, 19, 59, 27, 49, 17, 57, 25),
    (15, 47, 7, 39, 13, 45, 5, 37),
    (63, 31, 55, 23, 61, 29, 53, 21),
)


def build_wall_shade():
    """Darkness clinging to a wall: opaque at the wall, gone 128 pixels out.

    Ordered dither between a few flat levels of alpha rather than a smooth ramp,
    so it has the same grain as everything else. One colour - the scene tints it.
    Tiles vertically; the wall is on the LEFT edge.
    """
    w, h = 128, 8
    levels = (0, 56, 112, 168, 224)
    img = Image.new("RGBA", (w, h), CLEAR)
    for y in range(h):
        for x in range(w):
            t = 1.0 - x / float(w - 1)
            want = (t ** 1.7) * (len(levels) - 1) * 0.92
            base = int(want)
            frac = want - base
            if frac * 64.0 > BAYER8[y % 8][x % 8]:
                base += 1
            base = min(base, len(levels) - 1)
            img.putpixel((x, y), (255, 255, 255, levels[base]))
    return img


def build_chain_link():
    """One link pair, to be tiled down a Sprite2D region: the chains that hang
    under a platform in the gameplay layer. Lit by the world like everything
    else there, so it is drawn in plain steel rather than pre-dimmed."""
    img = Image.new("RGBA", (len(CHAIN[0]), len(CHAIN)), CLEAR)
    steel = {"X": (58, 58, 64), "H": (104, 108, 116), "G": (168, 178, 188)}
    stamp_rows(img, CHAIN, 0, 0, steel)
    img.putpixel((0, 1), steel["G"] + (255,))
    return img


def build_chain_hook():
    img = Image.new("RGBA", (len(HOOK[0]), len(HOOK)), CLEAR)
    stamp_rows(img, HOOK, 0, 0, {"X": (58, 58, 64), "H": (104, 108, 116)})
    return img


# -- the surface ----------------------------------------------------------------
SKY_W, SKY_H = 1024, 320
SKY_RAMP = ((7, 9, 24), (11, 16, 40), (17, 27, 60), (27, 43, 86), (44, 66, 112), (70, 96, 138))


def build_sky():
    """Night over the pit: a dithered ramp, darkest at the top, and stars.
    Tiles sideways."""
    rng = random.Random(0x5CA)
    img = Image.new("RGBA", (SKY_W, SKY_H), CLEAR)
    steps = len(SKY_RAMP) - 1
    for y in range(SKY_H):
        want = ((y / float(SKY_H - 1)) ** 1.5) * steps
        base = int(want)
        frac = want - base
        for x in range(SKY_W):
            i = base + (1 if frac * 64.0 > BAYER8[y % 8][x % 8] else 0)
            img.putpixel((x, y), SKY_RAMP[min(i, steps)] + (255,))
    # Stars thin out towards the horizon, where the air is thick.
    for _ in range(420):
        x = rng.randrange(SKY_W)
        y = int((rng.random() ** 1.6) * (SKY_H - 60))
        kind = rng.random()
        if kind < 0.72:
            c = rng.choice(((96, 112, 150), (130, 146, 182), (150, 150, 170)))
            img.putpixel((x, y), c + (255,))
        elif kind < 0.95:
            img.putpixel((x, y), (214, 226, 246, 255))
        else:
            # A four-point twinkle.
            img.putpixel((x, y), (240, 246, 255, 255))
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                px, py = (x + dx) % SKY_W, y + dy
                if 0 <= py < SKY_H:
                    img.putpixel((px, py), (140, 160, 204, 255))
    return img


def build_moon():
    """A full moon, 112 pixels across, in four flat greys. No anti-aliasing: the
    engine's glow is what softens it, and only because it is drawn brighter than
    white."""
    size = 120
    r = 56.0
    cx = cy = size / 2.0 - 0.5
    lit, mid, dim, mare = (232, 238, 248), (204, 214, 232), (170, 184, 210), (148, 162, 194)
    img = Image.new("RGBA", (size, size), CLEAR)
    seas = (
        (-18, -14, 15, 11), (10, -22, 10, 8), (16, 6, 17, 13), (-10, 16, 12, 9),
        (-30, 6, 7, 9), (2, 30, 9, 6), (30, -8, 6, 8),
    )
    craters = ((-26, -30, 4), (24, 26, 5), (-2, -4, 3), (36, 10, 3), (-36, -8, 3), (8, 40, 3))
    for y in range(size):
        for x in range(size):
            dx, dy = x - cx, y - cy
            d = math.hypot(dx, dy)
            if d > r:
                continue
            # Lit from the upper left; the far limb falls off in two dithered steps.
            shade = (dx * 0.62 + dy * 0.52) / r + (d / r) ** 3 * 0.55
            level = shade * 2.4
            step = int(math.floor(level))
            if (level - step) * 64.0 > BAYER8[y % 8][x % 8]:
                step += 1
            colour = lit if step <= 0 else mid if step == 1 else dim
            for sx, sy, rx, ry in seas:
                if ((dx - sx) / rx) ** 2 + ((dy - sy) / ry) ** 2 <= 1.0:
                    colour = mare if colour != lit else dim
                    break
            for qx, qy, qr in craters:
                q = math.hypot(dx - qx, dy - qy)
                if q <= qr:
                    colour = mare
                elif q <= qr + 1 and (dx - qx) + (dy - qy) > 0:
                    colour = lit
            img.putpixel((x, y), colour + (255,))
    return img


RIM_W, RIM_H = 1024, 160


def build_rim(parts):
    """The lip of the pit against the sky: the same heap, seen from below with
    the moon behind it - near-black, with one pale pixel along everything that
    faces up. Tiles sideways. Solid at the bottom, so it can sit on top of the
    seam between the sky and the shaft."""
    rng = random.Random(0x21B)
    canvas = Image.new("RGBA", (RIM_W, RIM_H), CLEAR)
    profile = tile_noise(RIM_W, 1, rng, waves=6, max_freq=6)
    names = ("golem_dead", "golem_warn", "slime", "bomb", "rock_a", "rock_b", "truss")
    weights = (30, 5, 12, 6, 12, 12, 12)
    dark = {n: tone(parts[n], 10, 34, keep=0.2) for n in names}

    ground = RIM_H - 46
    stamps = []
    for x in range(0, RIM_W, 9):
        top = ground - int(30 + 34 * (profile(x, 0) * 0.5 + 0.5) ** 1.3)
        y = ground + 8
        while y > top:
            stamps.append((y, x + rng.randint(-5, 5), rng.choices(names, weights)[0],
                           rng.randrange(4), rng.random() < 0.5))
            y -= rng.randint(9, 15)
    # A few things standing clear of the pile: girders of different heights, one
    # of them fallen over against the heap.
    for x, tall in ((118, 96), (507, 64), (842, 128)):
        post = turned(truss_run(parts, tall, 8, 30), 1, False)
        paste(canvas, post, x, ground - tall - 14, wrap_y=False)
    paste(canvas, sheared(truss_run(parts, 128, 8, 30), -1, 2), 640, ground - 96, wrap_y=False)
    stamps.sort(reverse=True)
    for y, x, name, turns, flip in stamps:
        img = turned(dark[name], turns, flip)
        paste(canvas, img, x - img.width // 2, y - img.height // 2, wrap_y=False)
    # Everything under the pile is solid.
    solid = (12, 13, 18, 255)
    px = canvas.load()
    for y in range(ground, RIM_H):
        for x in range(RIM_W):
            if px[x, y][3] < 128:
                px[x, y] = solid
    canvas = limit_palette(canvas, 8)

    # Moonlight: one pixel of pale blue on every edge that faces the sky.
    px = canvas.load()
    glint = (118, 140, 184, 255)
    edges = []
    for x in range(RIM_W):
        for y in range(1, RIM_H):
            if px[x, y][3] and not px[x, y - 1][3]:
                edges.append((x, y))
                break
    for x, y in edges:
        px[x, y] = glint

    # The underside breaks up instead of ending in a ruled line.
    for y in range(RIM_H - 16, RIM_H):
        t = (y - (RIM_H - 16)) / 16.0
        for x in range(RIM_W):
            if t * 64.0 > BAYER8[y % 8][x % 8]:
                px[x, y] = CLEAR
    return canvas


# -- preview --------------------------------------------------------------------
def preview(layers, out_dir):
    """Mock frames: the layers stacked the way the scene stacks them, in four
    moods. Not the game - no light, no glow - just enough to judge the textures
    against each other without booting it."""
    os.makedirs(out_dir, exist_ok=True)
    moods = (
        ("1_red", (36, 5, 5), (255, 150, 128)),
        ("2_purple", (26, 8, 28), (214, 150, 240)),
        ("3_blue", (10, 13, 34), (140, 170, 255)),
        ("4_pale", (52, 66, 96), (200, 220, 255)),
    )
    plan = (("far", 2, 0.62), ("mid", 2, 0.40), ("near", 2, 0.16))

    def fogged(img, tint, fog, amount):
        out = img.copy()
        px = out.load()
        for y in range(out.height):
            for x in range(out.width):
                r, g, b, a = px[x, y]
                if not a:
                    continue
                px[x, y] = (
                    int(r * tint[0] / 255 * (1 - amount) + fog[0] * amount),
                    int(g * tint[1] / 255 * (1 - amount) + fog[1] * amount),
                    int(b * tint[2] / 255 * (1 - amount) + fog[2] * amount),
                    255,
                )
        return out

    for name, fog, tint in moods:
        frame = Image.new("RGBA", (1920, 1080), fog + (255,))
        for key, scale, amount in plan:
            layer = fogged(layers[key], tint, fog, amount)
            big = layer.resize((layer.width * scale, layer.height * scale), Image.Resampling.NEAREST)
            for ox in range(-24, 1920, big.width):
                for oy in range(0, 1080, big.height):
                    frame.alpha_composite(big, (ox, oy)) if ox >= 0 else frame.alpha_composite(
                        big.crop((-ox, 0, big.width, big.height)), (0, oy))
        frame.convert("RGB").save(os.path.join(out_dir, "mock_%s.png" % name))
    print("  mock frames in", out_dir)


def main(argv):
    parts = cast()
    print("build_backdrop: writing", OUT)
    layers = {
        "far": build_far(parts),
        "mid": build_mid(parts),
        "near": build_near(parts),
    }
    save(layers["far"], "far_heap.png")
    save(layers["mid"], "mid_structure.png")
    save(layers["near"], "near_chains.png")
    save(build_debris(parts), "debris_parts.png")
    save(build_wall_shade(), "wall_shade.png")
    save(build_chain_link(), "chain_link.png")
    save(build_chain_hook(), "chain_hook.png")
    save(build_sky(), "sky.png")
    save(build_moon(), "moon.png")
    save(build_rim(parts), "rim.png")
    if "--preview" in argv:
        preview(layers, argv[argv.index("--preview") + 1])
    print("build_backdrop: done. Re-import before believing any capture:")
    print("  godot --headless --path . --import")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
