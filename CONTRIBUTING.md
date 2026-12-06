# Contributing to The PIT: Ascension

Thank you for looking. This is an open-source, non-commercial fan game made in
Godot 4.7 with GDScript. It has one owner, who decides what goes into it, and a
set of working rules written down in [CLAUDE.md](CLAUDE.md). That file is long
because every rule in it was paid for once; please read §1–§4 before your first
change. This page is how to get started and where people usually trip.

- Found a bug? The game has a **FEEDBACK** panel that opens a prefilled issue
  with your build and system (and nothing about you), and opens the folder the
  log is in. Or open an issue by hand at
  <https://github.com/AnatomikPerq/ThePit-Ascension/issues/new>.
- Want to draw? Skip to [Contributing art](#contributing-art).

## Getting a working checkout

You need **Godot 4.7.1** (the standalone *console* build on Windows, for
headless runs), **Python 3**, **Node.js** and **git**. Aseprite is optional and
only matters for art.

```bash
git clone https://github.com/AnatomikPerq/ThePit-Ascension.git
cd ThePit-Ascension
bash tools/setup_claude.sh
```

On Windows run it from Git Bash. The script is idempotent; run it again
whenever something seems missing. It:

- **checks** for Python, Node and git;
- **installs** a Python venv at `.venv/` with gdtoolkit (`gdlint`, `gdformat`);
- **installs** the godot-mcp Node server outside the repo (only used by AI
  tooling attached to a running editor — you can ignore it);
- **checks** for Godot and Aseprite without installing them, and prints the
  exact fix if one is missing. `GODOT=<path>` pins the binary if it is
  somewhere unusual (see `tools/lib/find_godot.sh`);
- **imports the project once.** This step is not optional. `.godot/` is not in
  git, and without the class cache it builds, no `class_name` resolves and every
  test drowns in "Could not find type" errors. Only Godot's *editor* mode can
  build it, so do this before you open the editor, not while it is open. The
  first import pass is known to crash; the script runs it twice on purpose.

Everything else the project needs — the addons (gdUnit4, AsepriteWizard,
godot_mcp) — is committed.

Then open the project in the Godot editor and press F5.

## Running the tests

One command runs everything that gates a change:

```bash
bash tools/run_tests.sh
```

It runs the GdUnit4 suites in `test/`, a smoke test of every scene, the state
and world-fingerprint probes, real networked probes over localhost (host and
client, a dedicated server with two rooms, a directory server), and the grep
gates in `tools/check_conventions.sh`. It also regenerates the network content
fingerprint and tells you if it moved — if it did, commit
`data/net/protocol_stamp.tres` with your change (CLAUDE.md §8 says why).

One suite on its own:

```bash
godot --headless --path . -s res://addons/gdUnit4/bin/GdUnitCmdTool.gd \
      --ignoreHeadlessMode --add res://test/movement_test.gd
```

The full list of probes and visual harnesses is in CLAUDE.md §5. Two habits
that matter when you write a test: count physics frames, never milliseconds,
and free whatever a test spawns before the next case runs.

## The two rules people trip on first

**1. No game content as a side effect.** A refactor does not get to add an
enemy, an ability, a level or a mechanic, however natural the room it left.
Content goes in when somebody answerable decides it, out loud, and it is
written into the inventory in CLAUDE.md §1 with the reason it earned its place.
A previous refactor was thrown away whole for exactly this. If you want to add
something, open an issue and ask first. Removing dead code and fixing bugs is
the opposite, and welcome. → [CLAUDE.md §1](CLAUDE.md#1-the-one-rule-that-gets-changes-reverted)

**2. Idiomatic Godot, not hand-rolled equivalents.** Widgets go in `.tscn`
scenes styled by the one shared Theme, not `Label.new()` in a function.
Animation is `AnimatedSprite2D` and `AnimationPlayer`, not frame arrays and
timers. Tuning numbers live in `@export` fields on a `.tres`, not literals in a
script. No textures drawn with `Image.set_pixel`, no audio synthesised at
runtime, and `Engine.time_scale` is never written. The table of what was
removed and what replaces it is in →
[CLAUDE.md §2](CLAUDE.md#2-idiomatic-godot-not-hand-rolled-equivalents)

And three smaller ones that cost real time when missed:

- **Committed text is LF.** A CRLF `.tscn` silently double-spaces every
  multi-line label. `.gitattributes` handles git; check your editor.
- **Never run Godot in editor mode (`--import`, `--editor`) while the editor is
  open.** It rewrites `project.godot` and breaks the editor's plugin bridge.
- **Every change to the game is a change to the dedicated server**, because the
  server runs the same simulation. CLAUDE.md §8 has a short checklist.

## Contributing art

The open slots are a task board: **[docs/ART_TASKS.md](docs/ART_TASKS.md)**.
Each one lists the exact file names, canvas size, baseline, palette and what
happens when the file lands. Every slot is already wired, so a drawing needs no
code from you.

- **Pixel art at 1:1**, transparent PNG, no anti-aliasing against the
  background, no scaling up. The game filters with nearest-neighbour.
- **Keep the file name and canvas size exactly.** The game finds the file by
  name, and a different canvas moves the character relative to her hitbox.
- **Draw facing right.** The game mirrors for left.
- **Use the existing palette** listed for the slot. The pit is dark and lit on
  purpose, and anything dangerous must stay readable 600 px from the climber's
  lamp.
- **Aseprite sources** for editable sprites live in `assets/sprites/src/`. If
  you work in Aseprite, include your `.aseprite` file in the pull request too.
- **Uzi's frames:** the current files are generated stand-ins. Overwrite them
  and never run `tools/art/build_uzi_frames.py` afterwards — it would put the
  stand-ins back over your work.
- **No generated or traced art from other sources.** This is a fan work; its
  art is drawn for it. Do not submit images taken from the show or anywhere
  else you do not hold the rights to.

You do not need to set up the toolchain to contribute a drawing. Attach the
PNG to an issue that names the slot, or open a pull request that only adds the
file; a maintainer will import it and run whatever the slot's entry says to run.

## Sending a change

- Keep a pull request to one thing, and say what it changes and why.
- Run `bash tools/run_tests.sh` first and say what it printed.
- Comments in code are English and say *why*, not what.
- User-facing text is English in ALL CAPS, wrapped in `tr()` when built in code;
  Russian translations live in `assets/i18n/*.ru.po`.

## The project and the show

The PIT: Ascension is an unofficial fan work inspired by *Murder Drones*. It is
not affiliated with, endorsed by or connected to Glitch Productions, and it is
not sold. By contributing you agree that your contribution is shared under the
same terms as the rest of this repository.
