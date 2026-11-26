"""One-shot generator for the things the pit hands back.

    python -I tools/art/build_pickups.py

Like every tools/build_* script this is NOT part of the build. It writes PNGs
into assets/sprites/ and re-running it overwrites what is there; it exists so
the pixels have a traceable origin. The drawing below IS the source — each
character is one pixel — so repainting it in Aseprite and keeping the PNG is
just as supported as editing the grid.

After running it, re-import (editor mode) before believing any probe:
    godot --headless --path . --import
"""

from pathlib import Path

from PIL import Image

OUT = Path(__file__).resolve().parents[2] / "assets" / "sprites"

# The palette is lifted from the sprites already in the game: the golem's
# visor steel, Cyn's yellow, and the near-black every outline uses.
PALETTE = {
    ".": (0, 0, 0, 0),
    "o": (16, 12, 20, 255),      # outline
    "l": (168, 178, 190, 255),   # steel, lit edge
    "m": (112, 122, 136, 255),   # steel
    "d": (66, 72, 86, 255),      # steel, shaded edge
    "y": (246, 198, 60, 255),    # hazard label
    "k": (22, 16, 24, 255),      # the drop on the label
    "c": (214, 72, 60, 255),     # cap
}

# 12 x 14. A jerrycan: red cap, carry handle, a hazard label with a drop of oil.
OIL_CAN = [
    "..oooo......",
    "..occo.ooo..",
    ".ooooooolo..",
    ".olllllllmo.",
    ".olmmmmmmdo.",
    ".olyyyyyydo.",
    ".olyykkyydo.",
    ".olykkkkydo.",
    ".olykkkkydo.",
    ".olyykkyydo.",
    ".olyyyyyydo.",
    ".olmmmmmmdo.",
    ".omddddddmo.",
    "..oooooooo..",
]


def paint(rows: list[str]) -> Image.Image:
    width = len(rows[0])
    assert all(len(r) == width for r in rows), "ragged sprite"
    img = Image.new("RGBA", (width, len(rows)))
    for y, row in enumerate(rows):
        for x, ch in enumerate(row):
            img.putpixel((x, y), PALETTE[ch])
    return img


if __name__ == "__main__":
    paint(OIL_CAN).save(OUT / "oil_can.png")
    print("build_pickups: wrote", OUT / "oil_can.png")
