# Art tasks

The open art slots in the game, as a task board. Every slot here is already
wired: the scene plays it, the resource lists it, and the game runs today with a
stand-in. Drawing the file and putting it in place is the whole job — no code.

This is the "Sprites still to draw" table in [CONTENT.md](CONTENT.md) turned
into something you can pick up. If the two ever disagree, CONTENT.md is right
and this file is stale.

Before you start, read [CONTRIBUTING.md](../CONTRIBUTING.md#contributing-art).
The short version: pixel art at 1:1, nearest-neighbour, transparent PNG, keep
the file name and the canvas size exactly as listed, and say in your pull
request which slot you filled.

All sizes below were measured from the files in the repository on
7 December 2026, not copied from a spec. Coordinates are in pixels from the
top-left corner of the canvas.

---

## 1. Uzi's animation — 11 frames

**Status: open.** Uzi has one drawing by the owner, `uzi_standing_1.png`. The
other eleven files exist, but they are generated stand-ins — her standing pose
nudged a pixel, legs and arms repainted, eyes changed — made by
`tools/art/build_uzi_frames.py` so that she moves at all.

| File (in `assets/sprites/uzi/`) | Pose | Plays at |
| :--- | :--- | :--- |
| `uzi_standing_2.png` | the second half of her idle breath (pairs with `uzi_standing_1`) | 3.3 fps, loops |
| `uzi_running_1.png`, `_2`, `_3` | run cycle | 6.7 fps, loops |
| `uzi_jumping_1.png` | going up | held |
| `uzi_falling_1.png` | coming down | held |
| `uzi_attacking_1.png` | reserved for her left button, which is empty on purpose — draw it as a neutral "ready" pose | held, does not loop |
| `uzi_aiming_1.png` | railgun out, held in both hands. The gun is a **separate sprite** that rotates on top of her, so draw her arms and hands, not the gun | held |
| `uzi_shooting_1.png`, `_2` | the recoil — the beam kicks her backwards | 14 fps, does not loop |
| `uzi_died.png` | down, waiting for a teammate | held |

- **Canvas:** 33×40. Every frame, no exceptions — the sprite is centred on the
  body, so a different canvas shifts her on screen.
- **Baseline:** her feet are on row **39**, the last row of the canvas. Keep
  them there in every grounded pose; `uzi_jumping_1` sits one row higher (38).
- **Footprint:** the standing body spans x 5–27 and rows 3–39. Stay roughly
  inside that in the poses she stands in: the hitbox is not redrawn with you.
- **Faces right.** The game mirrors her for left.
- **Palette** (from `uzi_standing_1.png`, about 20 colours): outline `#010101`;
  purples `#2e1242`, `#422c6c`, `#7243a7` with the highlight `#dd99fd`; dark
  greys and blue-greys `#161a21`, `#262d37`, `#29263a`, `#3d3955`, `#534c6d`;
  skin and pale `#e8d5b3`, `#d9c9ed`. Reuse these rather than near-misses.
- **For comparison:** Cyn and Tessa are 32×38 with their feet on row 37.
- **Source file:** `assets/sprites/src/uzi_standing.aseprite` holds the
  owner's drawing; start from it.

**When the file is dropped in:** overwrite the PNG with the same name, let
Godot re-import it (opening the project in the editor does that), and she is
drawn with it. `data/animations/uzi_frames.tres` already points at every one of
these files, so nothing else changes.

> **Never run `tools/art/build_uzi_frames.py` after a real drawing is in.**
> It regenerates all eleven files from `uzi_standing_1.png` and would overwrite
> your drawing with the stand-in again, silently.

---

## 2. The bomb's explosion — 3 frames

**Status: open.** The bomb falls through the level and can be thrown into
things; when it goes off, the blast is carried today by particles and by shards
of its own shell. `scenes/fx/Explosion.tscn` has a sprite for a drawn explosion
and keeps it hidden until frames exist.

| File (in `assets/sprites/`) | What |
| :--- | :--- |
| `bomb_explode_1.png` | the flash |
| `bomb_explode_2.png` | the fireball at its widest |
| `bomb_explode_3.png` | smoke breaking up |

- **Plays at:** 12 fps, once (a quarter of a second for all three).
- **Canvas:** square, all three the same size. 64×64 is a good start. The size
  you draw at does not decide the size on screen: `src/fx/explosion.gd` scales
  the sprite so its **width equals the blast's diameter**, so the art does not
  need redrawing when the radius is tuned. Draw the blast filling the canvas
  edge to edge horizontally.
- **Centred:** the bomb is at the centre of the canvas.
- **Palette** (from `bomb_falling_1..3.png`, 39×36): shell `#232323`; light
  metal `#e7e0e0`, `#c4bbbb`; the core's reds `#510000`, `#660000`, `#d33d2a`,
  `#ff3d2a`; near-white highlights around `#fefafa`. The explosion should read
  as the same object coming apart.
- **Readability:** the pit is dark and lit on purpose, and a threat has to be
  visible from 600 px away from the climber's lamp (CLAUDE.md §4). Keep the
  first frame bright.

**When the files are dropped in:** run the sprite-frames generator once, which
fills the `explode` animation of `data/animations/bomb_frames.tres`:

```bash
godot --headless --path . -s tools/build_sprite_frames.gd
```

That script rebuilds every `SpriteFrames` it knows about, not just the bomb's,
so check `git diff data/animations/` afterwards: the only change should be the
three new frames. The explosion sprite then appears on its own, scaled to the
blast.

---

## 3. The railgun gauge: a drawn "empty" state — 1 drawing

**Status: open.** The charge indicator on Uzi's HUD is one drawing,
`assets/ui/rail_indicator.png`, lit through a shader. An unlit energy cell is
today the same pixel darkened to a dead green. A drawing of what an empty slot
really looks like — hollow, unlit, whatever the gun is made of under the glow —
replaces that.

- **File:** a new PNG beside the gun, for example
  `assets/ui/rail_indicator_drained.png`.
- **Canvas:** **158×42**, exactly the size of `rail_indicator.png`, pixel for
  pixel aligned with it. The shader reads it at the same coordinates and only
  where the order mask marks an energy cell, so only those cells matter;
  everything else can be a copy of the lit gun.
- **Palette** (from `rail_indicator.png`): body `#000400`, `#111018`,
  `#2b2a30`, `#43414e`, `#55545a`, `#676773`; the energy greens it replaces
  `#c3ff3e`, `#98fa28`, `#46a936`, `#3d9527`, `#327222`. An empty cell should
  still read as a slot that *could* hold energy.
- **Source file:** `assets/sprites/src/rail_indicator.aseprite`.

**When the file is dropped in:** in `scenes/ui/RailGauge.tscn`, give the
material's `drained_tex` the new texture and set `use_drained_tex = true`. That
is a scene edit, not code — a maintainer can do it if you only send the PNG.

---

## 4. The railgun gauge: a hand-painted fill order — 1 drawing

**Status: open, with a condition.** Which energy cell lights at which charge is
not in code: it is a greyscale picture, `assets/ui/rail_indicator_mask.png`
(158×42), where a pixel's value is its place in the fill order. It is generated
today by `tools/aseprite/build_rail_mask.lua`, evenly left to right.

- **Canvas:** 158×42, aligned with `rail_indicator.png`.
- **Values:** greyscale only. **Black (0) means "not energy"** — that pixel is
  drawn exactly as painted, which is the whole body of the gun. Anything above
  0 is an energy cell: value 1 lights first, 255 lights last. Read the comment
  at the top of `assets/ui/rail_fill.gdshader` and in the generator before
  repainting.
- **Source file:** `assets/sprites/src/rail_indicator_mask.aseprite`.
- **The condition:** on 11 August 2026 the owner asked for the whole indicator
  to fill as **one even strip along the length of the gun** — a sixth of the
  bar per charge. A repaint that groups cells differently (the receiver before
  the barrel, six blocks that light as one) changes that, and is his decision,
  not the artist's. Ask in the issue first.
- **The check:** `godot --path . --fixed-fps 60 tools/gauge_probe.tscn` measures
  the rendered gauge and fails when a sixth of the scale is not a sixth of the
  gun. It needs a GPU and a re-import after the PNG changes — without the
  re-import it renders the previous file and agrees with itself.

**When the file is dropped in:** overwrite the PNG, re-import, run
`gauge_probe`. The tick marks above the gauge are measured from the mask, so
they follow on their own.

---

## Coming later — not open yet

The [roadmap](ROADMAP.md) (§9, "Бюджет арта") estimates how many drawings each
stage will need. **None of these are open tasks.** A stage's art is only drawn
once that stage is started with the owner and its content is decided; until
then there is nothing to draw against, and work done ahead of it may not fit.

| Stage | Drawings, roughly |
| :--- | ---: |
| 0 — Delivery | 0 (the slots above are optional here) |
| 1 — Depth of the run | 20 |
| 2 — A world bigger than the pit | 60 |
| 3 — Meta and the hub | 55 |
| 4 — Online as a place | 50 |
| 5 — Community tools | 25 |
| 6 — 1.0 | 50 |
| **Total** | **about 260** |

"A drawing" is one frame or one detail up to 64×64. Icons, frames, the font,
palettes and the backdrop are not in it — those are made by the generators in
`tools/art/`. It is an estimate, not a promise. When a stage opens, its slots
are added to this file the same way as the ones above: file names, canvas,
baseline, palette, and what happens when the file lands.
