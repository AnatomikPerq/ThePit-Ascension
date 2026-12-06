# Testing

Nothing here needs a running editor. One command runs every gate:

```bash
bash tools/run_tests.sh
```

On a clone, run `bash tools/setup_claude.sh` once first — it installs gdtoolkit
and imports the project. Without that import there is no
`.godot/global_script_class_cache.cfg`, no `class_name` resolves, and the gates
below fail on parse errors instead of on anything real. `run_tests.sh` checks
for it and says so rather than grinding.

After adding a script with a new `class_name`, run
`bash tools/lib/refresh_classes.sh` rather than `godot --import`. Only editor
mode writes the class cache, and an editor-mode run of this project loads the
godot_mcp plugin, which rewrites `project.godot` from the copy it read at
startup — invisible with one person in the tree, and with several writers it
silently throws away whatever anybody else wrote to that file during the run.
`tools/lib/refresh_class_cache.gd` scans the scripts for their declarations and
merges the missing entries into the existing cache: it adds, moves or drops one
entry at a time and never rebuilds the list, so the worst a mistake can do is
leave one class unresolved until the next real import. Runs are serialised with
a lock directory, because two rewriting the cache at once would each drop the
other's addition.

`GODOT` (or `GODOT_CLI`) pins the binary. Left unset, `tools/lib/find_godot.sh`
discovers one and the run prints which it picked; it prefers the standalone
*console* build, because the Steam exe writes nothing unless its output is
redirected.

The four network probe scripts — `tools/run_net_probe.sh`,
`run_server_probe.sh`, `run_roommate_probe.sh` and `run_directory_probe.sh` —
find Godot the same way when run by hand: a binary passed as the first argument
wins, then `GODOT`, then `find_godot`. They used to fall back to a bare `godot`,
which `run_tests.sh` never hit because it passes its own binary, and which on a
machine without one on its `PATH` failed before the probe had started. With nothing found they say so and
point at `tools/setup_claude.sh`.

## The gates

| Step | What it proves |
| :--- | :--- |
| **GdUnit4 suites** (`test/`) | sound bank integrity, and that every sound is classified as an avatar's or the world's; the enemy contact matrix (stomp/strike/damage for all five, and whose corpse stays); the bomb's contact matrix (falls through the level, goes off against a body for two hearts, is *thrown* by an ability along both axes and harder for a centred hit, blows up on whatever it lands on), what its blast reaches, and how it throws the player (both axes, further than it hurts, nothing beyond the push radius, and far harder point blank); the destruction rule (strength vs. falloff force, nearest-edge distance, no accumulation, the strength ladder, blocks vs. shards, and that the shaft is indestructible in a real generated world); world generation is a pure function of the seed; Fx pooling, the effects-root contract, the shake amplitude and its distance falloff; per-player run state; session ending semantics (co-op vs race); what race mode changes and what co-op/solo must not notice; the crush penalty; what a restart must not carry over; the three climbers and that nothing branches on which one it is; that the dash-down box reaches further than the body and is armed only while diving; going down, the body that is left, and the arithmetic of a pick-up; the jump button (a tap is a hop, a hold is the whole jump, a jump nobody pressed for is never cut, a press just before landing is honoured and a stale one forgotten) and the air dash (needs the upgrade, holds its height, once per time off the ground, handed back by a rebound); oil (a heart when one is missing, score when none is, never a heart for Tessa, never for a body on the floor, and the gap and the cap that bound how often the pit pays whatever an enemy's chance says); set pieces (every drawing fits the shaft and has more than one way in, one per level clear of the dividers, nothing in its band but its own ledges, never the same one twice running, and mirrored means reversed in place); what a machine remembers about each climber, with the save redirected so no test can touch the real one; the settings (a slider sits on top of the bus layout, zero mutes, shake and flashes reach `Fx`, the `M` key and the setting are one switch, the file round-trips and an older one still loads); the HUD's wiring (the heart row is the health it was given, a chip per upgrade that has something to show and none for a heart, a chip's shade is the avatar's own cooldown, the bar is marked at every level and every upgrade, and every upgrade on a button says which button); the screens (a settings row writes and follows its setting, every setting has exactly one row, a controls row shows the key that is bound and follows a re-bind, the end screen is filled from a `RunSummary` including a record and a watcher, the seed box, and that a test run does not keep the player's files); every menu without a mouse (`focus_test`: each surface opens with the focus on something visible, every control is reachable with the four directions alone — walked with `find_valid_focus_neighbor`, the search the viewport runs on an arrow key — and closing a panel hands the focus back to what opened it); the whole game from a pad (`gamepad_test`: every player-facing action has a pad binding and the keyboard ones survived, every hint names the device in use and switches back, the railgun aims with the right stick and ignores drift, the spectator's stick switches once per lean); two languages (`i18n_test`: every PO file is registered, parses, translates everything it lists and keeps every placeholder in order, no msgid is translated two ways by two files, real surfaces follow the locale including text formatted in code, the language setting saves and never touches the locale under a harness, and every text authored into an offline scene or its data is translated or marked as not to be); the feedback panel (`feedback_test`: the issue URL carries the build and the system, percent-encoded and under its cap, and never anything about the person — checked against this machine's real account name and paths); the updater's judgement (`update_test`: a manifest wrong in any one field is refused, a signature verifies only the bytes it was made over, a staged build that changed on disk, was truncated, or was signed by another key is not an update, and the launcher's decision table — a checkout, a test and a server never hand over, a waiting build that is not newer or is for another engine is dropped, and one that never reported back is dropped on its third start); **for the server**: password hashing against a published PBKDF2 vector, a login proof bound to its nonce, the decoy salt that stops account names being probed, the permission ladder and its wildcards, bans and their expiry, token-bucket rate limits, every setting's default surviving its own validation, the `server.cfg` round trip, permission being checked before syntax, two-word commands, room addressing and password hashing, a roster locked with the seed, the build fingerprint's refusal messages from both chairs and their survival through the handshake encoding, what the relay passes on (only a dedicated server, only between members, never from an owner about itself, rate-limited per sender) and which rival stomps it believes; and what a server says (`net_text_test`: every code has a template and a Russian translation with the same placeholders, every code the source sends is in the catalogue, an operator's words are shown as written, and every way a hostile message can be malformed — unknown code, wrong or extra or missing arguments, non-finite numbers, control characters, an argument spelling another placeholder, a variant key named directly — ends in the capped English fallback; and after a refused connection `ServerLink.deny_code` is set before `state_changed` fires); **and the run reports**, in four suites. `run_report_test`: the canonical form has exactly the keys in its `FIELDS` list — so a new field cannot go in without somebody editing the list that says what is collected — a report survives the wire unchanged, an unknown field is dropped, each field is refused when it is the wrong type or out of range, no string field and no list can carry a sentence, every list has a ceiling, a 64-bit seed is kept exactly, a report only ever goes to an `https://` address, and `RunTelemetry.available(true, true)` is still no under a harness. `telemetry_test`: a real run turns into a report with every field filled and one the directory would take; a chosen upgrade records the menu it was chosen from and an automatic grant is a menu of one; every way of losing a heart names its cause on the avatar's own machine — each enemy's body, landing on a spitter, an acid blob, a bomb's wave, a bomb against the body, a blast that cannot name itself, a squeeze, a rival's hit and stomp, harm from the host blamed on the enemy underfoot, your own beam — and a hit absorbed by invincibility is not counted; one report per run whatever the ending (a death then RESTART is one death, leaving while dying is a death, a race lost on your feet is `lost`, everybody down is a death); and the decision needs all three gates, with nothing handed to the network from a test even with consent. `consent_test`: the answer starts `unasked`, a junk value in the file is `unasked` and never `yes`, an answer survives a restart, RESET TO DEFAULTS turns sharing off without asking again, the question is asked only unanswered in a build that could send (and this process could not, so the real main menu does not), each answer is saved and ends the asking, leaving without one is `no`, the focus opens on DON'T SHARE and both buttons weigh the same, the panel fits its frame in both languages, and the settings row flips it both ways. `telemetry_store_test`: a real `PitDirectory` driven through `_handle`, with no port — a valid report is stored as exactly the canonical form plus the day, in a file named for the month, with the sender's address in neither the file nor the log; an unknown field is not stored; malformed, over the rate and past the disk ceiling are all refused with the same answer, the ceiling counts what was already on disk and is logged once; switched off, the endpoint looks like no endpoint; a torn last line breaks neither the next append nor the reader; `runs` and `runs delete all` answer; and `RunStats` on a fixture — the stage 1 share judged on offers rather than on hand-overs, the filters, an empty month, the median) |
| **smoke test** (`tools/smoke_test.gd`) | every autoload configured and loadable, every audio bus present, every sound id resolves to a real stream on a real bus, every scene instantiates |
| **state probe** (`tools/state_probe.tscn`) | real `InputEventKey`s through `Input.parse_input_event()`: pause, input reachability while paused, restart-while-paused actually reloads, shake reaching the camera, and leaving a run for the main menu through the pause button |
| **world fingerprint** (`tools/world_fingerprint.tscn`) | same seed ⇒ same geometry SHA256, no stacked duplicate colliders. The oracle for generator refactors and the property multiplayer stands on |
| **net probe** (`tools/run_net_probe.sh`) | a real host + client over a localhost socket: identical world hash from the shared seed, both avatars with correct authorities, enemies mirrored, score replicated, a host restart landing both machines in the same new world, both machines building the two DIFFERENT climbers the two peers picked, a race in which the client's strike costs the host a heart on the host's own machine, the client running out of hearts and the host paying one of its own to stand it back up, two oil canisters — one a heart on the host's machine, one score that the CLIENT's machine decided on and the host then holds — and a bomb the host sets off taking the same named platform out of the **client's** world while a control platform survives |
| **server probe** (`tools/run_server_probe.sh`) | THREE processes on one real socket: a dedicated server and two clients that end up in **different rooms** of it. Registering, and the first account becoming the owner; two rooms running at once with each client holding exactly one world — its own, named after its own room, carrying only its own avatar; two different pits; enemies mirrored into each room separately; chat addressed to a room and not overheard from the next; the admin path (the owner reads the player list and the whole settings schema over the game socket) and the refusals (an ordinary player denied `stop` and `kick`); and both client logs grepped for the replication errors a packet arriving for the wrong room would produce. The only harness that can check room isolation — one process always agrees with itself |
| **roommate probe** (`tools/run_roommate_probe.sh`) | three processes again, but both clients in the **same** room — and two passes, co-op then race, each with a fresh server. Co-op: each client sees the other walk and swing, and an oil canister the server drops on each arrives as a heart on that client's own machine. Race: the host dash-stomps the mate and the mate loses a heart **on its own machine, inside an RPC** — the stomp goes attacker → server → victim. Any "cannot see this node" line in any of the three logs fails the pass |
| **directory probe** (`tools/run_directory_probe.sh`) | a directory, a server announcing to it with a key issued on the directory's own console, and a real client's browser: the badge decided by the directory, the same server also found on the LAN, and every answer about it merged into one row. Then the browser POSTs one valid run report and one malformed one to `/v1/runs` over real HTTP: the directory must answer 200 and 400, its `runs/` folder must hold exactly one line — the probe's, carrying a `day` — the file may hold neither the sender's address nor a time of day, and no `runs` line in the directory's log may name the address |
| **update probe** (`tools/run_update_probe.sh`) | ONE process: `tools/update_probe.gd` serves a signed release off a loopback socket and drives the real `UpdateClient` at it. A good release is found, fetched and staged, and found again already staged; nothing newer and nothing published stage nothing; and every way a release can be wrong — another pack, a body longer than was signed for, a download that stops half way, another key, a manifest altered after signing, another engine, no pack for this platform, a pack somewhere it may not fetch, nobody answering — ends with **nothing** staged. The longer body and the stalled one exist only on a wire, which is why this is a probe and not a suite. What it cannot check is the install: that an exported game replaces the pack beside it and comes up as the new build. That needs an export, and it is `tools/update/install_test.sh` — see below |
| **install test** (`tools/update/install_test.sh`) — NOT in `run_tests.sh` | Exports a copy of the working tree twice — the game as build 1001, a bare pack as build 1002, signed with a key made for the run — and starts the real exported game in a private user directory. Four cases: the waiting pack is installed and the new build comes up and goes off probation; a pack with one byte changed is never installed; a new build that has used up its starts is rolled back and remembered as rejected; notes about an install that did not take do not start a second one. It takes minutes and needs the export templates. It exists because the first launcher passed every suite and the network probe and could not have worked in any released build: it restarted the game with `--main-pack`, which official release templates refuse, and only a run of an EXPORT could say so. Run it before a release that touched `src/update` or the export presets |
| **conventions** (`tools/check_conventions.sh`) | grep gates for CLAUDE.md rules: no `Engine.time_scale` writes, no runtime texture drawing, no runtime audio synthesis, no `set_script()`, no raw collision bitmask literals, no object decoding over the wire, no server code reading the local machine's session, no unaddressed gameplay broadcast, no bare `print()` in the server, and LF line endings in code, scenes, resources, shell scripts and docs, searched binary-safe (rule 18) — a stray carriage return inside a `.tscn` string double-spaces the label with no error anywhere |
| **protocol fingerprint** (`tools/build_protocol_stamp.gd`) | not a gate, a **notice**. Regenerated on every run; when it moves, the run says loudly that the dedicated server must be rebuilt and restarted from this commit or it will refuse every client built from it. Regenerating it here is what makes the stamp get committed *with* the change that moved it |

Individual invocations are listed in CLAUDE.md §5.

## Advisory (not gates)

- **`tools/visual_check.tscn`** — deterministic sprite gallery. Every entity
  is frozen to `PROCESS_MODE_DISABLED` after `_ready()` and captured at a
  fixed frame rate; two runs of the same commit are byte-identical. Pixel
  identity is a **detector, not a gate**: bugs get fixed even when the fix
  is visible. When a capture changes, say what changed and why, and
  re-baseline deliberately.
  ```bash
  godot --path . --fixed-fps 60 tools/visual_check.tscn -- out.png
  ```
- **`tools/build_readme_shots.tscn`** — one-shot generator for the images in
  README.md, into `docs/images/`. Not a check: it exists so the README's
  pictures have a traceable origin — the project's own scenes rendered by its
  own renderer at a fixed seed. Re-running overwrites them.
  ```bash
  godot --path . tools/build_readme_shots.tscn
  ```
- **`tools/look_check.tscn`** — how the pit LOOKS, depth by depth. Stages:
  `backdrop` (the backdrop alone, as the menu uses it), `live` (a real run
  parked at nine depths), `lineup` (one of every threat placed by hand 600 px
  from the lamp — the readability check: if a golem is hard to find, the pit is
  too dark), `fx` (what glows, caught in the act), `spectator`, `fall` (the
  camera's look-ahead, measured, and that it returns to exactly its base),
  `cost` (milliseconds per frame with the atmosphere on and hidden), `ui` (HDR
  on against off), and `server` — the one headless stage, which builds a
  `simulation_only` world and exits non-zero if the atmosphere was freed or the
  simulation stopped.
- **`tools/ui_check.tscn`** — screenshots every UI surface (menu, settings,
  controls, character select, lobby, HUD, pause, the upgrade menu both full and
  part-spent, the spectator view with a revive sign, the end screens — a death,
  the longest race headline, a watcher's, a record) plus the three attacks
  caught mid-swing, which is the only way to look at them: Cyn's fist is one
  drawing spun by an `AnimationPlayer`, so a single still of it says nothing.
  Not deterministic (embers drift); use it to see that a change did what you
  meant.
- **`tools/i18n_check.tscn`** — `ui_check`'s tour, unchanged, in another
  language (`ru` unless told otherwise). It sets the locale by hand because
  nothing else will: under a harness the language setting leaves the locale
  alone so that every suite reads English. `test/i18n_test.gd` is the gate for
  whether a string is translated; this is for whether the translation FITS —
  Russian runs longer — which only looking can answer. Needs a GPU.
  ```bash
  godot --path . tools/i18n_check.tscn -- out_dir [locale]
  ```
- **`tools/world_balance.gd`** — the pit level by level: rows, platforms, the
  mean and worst climb between two things you can stand on, and the enemy mix,
  against what each character can actually jump. Every ramp in `WorldProfile` is
  a lerp over ascent *progress*, so changing `level_count` restretches all of
  them at once and this is the only honest way to see what that did.
  ```bash
  godot --headless --path . -s tools/world_balance.gd [seeds]
  ```
- **`tools/telemetry_report.gd`** — what the run reports a directory received
  say about the pit: outcomes, where runs end and what ends them, per climber,
  the stage 1 upgrade table (flagged outside 5–60% of offers, unjudged under 20
  offers), what hurts most, keys against pad. It reads `runs-*.jsonl` files and
  talks to no directory, so the files can be copied anywhere first; filter by
  `--build` or `--content` before comparing, because two contents are two pits.
  The arithmetic is `RunStats`, which `telemetry_store_test` checks on a
  fixture; this is only the printing. What its output means is
  [SERVER.md](SERVER.md#reading-them). **Script it under `timeout`:** if
  `src/telemetry/run_stats.gd` fails to compile, the tool hangs rather than
  exits, and a pipeline waiting on it waits for ever.
  ```bash
  godot --headless --path . -s tools/telemetry_report.gd -- <folder> [--build N] [--content <12 hex>] [--mode solo|coop|race]
  ```
- **`tests_e2e/`** — PlayGodot end-to-end suite driving the whole running
  application. Runs under WSL on a Godot 4.6 automation fork, so a failure
  there can be a version difference; the gate is `run_tests.sh` on stock
  4.7. Its input injection does not reach the game — see
  `tests_e2e/README.md` for the whole story.
  ```bash
  bash tools/setup_e2e.sh   # once
  bash tools/run_e2e.sh
  ```

## Hard-won rules

These were each learned from a harness that lied. Full stories for the older
ones in CLAUDE.md §5.

1. **Count physics frames, never wall-clock.** `await await_millis(50)`
   failed at random when scene loading ate the budget.
   `for i in N: await get_tree().physics_frame`.
2. **Free what a test spawns, immediately.** A golem petrified in one case
   became a platform under the next case's player.
3. **Freeze what you screenshot.** Unfrozen entities made two captures of
   the same commit differ by 8.6% — a harness that reports noise as
   regression is worse than none.
4. **Refactor against an oracle.** The generator rework was provable only
   because the fingerprint hashes existed *before* the first line changed.
5. **Probes must survive scene swaps.** The Router frees `current_scene`;
   a probe that *is* the current scene dies mid-await. Hand it a
   placeholder (see `net_probe.gd`, `server_probe.gd`, `state_probe.gd`). The
   server probe hit it too, and the symptom is a hang rather than a failure:
   the freed probe stops printing and the shell waits out its whole deadline.
6. **Want the answer you asked for.** The server probe listens for admin data on
   a signal that every admin request answers — including the ones the panel
   instanced into the running world makes for itself. Unfiltered, it caught
   whichever reply landed first and reported the one it wanted as missing. Match
   on the kind.
7. **Do not hash a clock.** The net probe's world hash folds moving
   platforms back to their authored position. Their live position depends
   on how many ticks that machine has run, so hashing the live picture
   compares when the two peers entered the world, not what they built.
8. **Sample a random effect more than once.** Screen shake is a fresh random
   offset each frame inside a decaying envelope: a single read lands near
   zero often enough to fail one run in twenty. Assert the peak over a
   handful of frames.
9. **A probe with no exit is a hung test run.** A parse error in
   `net_probe.gd` leaves Godot spinning on an empty scene, and
   `run_net_probe.sh` waited on it forever. Both halves run under `timeout`
   now; exit 124 is reported as "never reached `_finish`".
10. **Barriers between probe steps, not sleeps.** The host asserting the
   client's score while the client was already climbing turned an expected
   100 into 850. The two sides checkpoint each other by RPC. The same trap bit
   the destruction stage from the other end: the host finished first and quit,
   which closed the socket and sent the client to the main menu, and the client
   then reported "no world to blow anything up in".
11. **`physics_frame` fires at the START of the frame.** Awaiting it once
    returns *before* any `_physics_process` has run, so "wait one frame and read
    the result" reads the state you already had. Two frames is the minimum for
    anything a node does to itself.
12. **An RPC is queued, not sent.** The client signalled the host and called
    `get_tree().quit()` on the next line; the process ended before the socket was
    flushed, so about one run in three the host failed with "the client never
    reported on the blast" while the client's own log said PASSED. Spend a few
    frames after the last packet before quitting.
13. **Position a body BEFORE add_child.** Setting `global_position` afterwards
    leaves the physics server holding the overlap the body had at the origin for
    one step, so a player parked 44 px clear of a bomb still set it off. World
    spawns everything this way already; tests have to as well.
14. **Global state on an autoload leaks between suites.** `Fx.listener_position`
    is set by every World that is built, and a suite that builds one leaves it
    7700 px down the pit — which silently zeroed every distance-scaled
    assertion in whatever suite ran next. Reset it in `before_test`, like
    `effects_root`.
15. **An `Area2D` others must see needs `monitoring` too, set LAST.** Godot does
    not report an area with monitoring off from another area's
    `get_overlapping_areas()`, whatever `monitorable` says — and setting the two
    the other way round does not pair them either. The dash-down box was
    silently inert: measured against a golem it reached 53 px (the body's own
    width) instead of 57 (the box). Nothing failed until a test asked for the
    number.
16. **An enemy despawns below the avatar it tracks.** Parking a test's player
    3000 px above the enemies made all five leave on their own, and the case
    asserting that a blast kills them passed for the wrong reason. Keep the
    bystander level with them and put it out of range sideways instead.
17. **Every dev-binary run is in English.** This machine's OS locale is
    Russian and the suites assert English text, so a run that followed the OS
    would fail on every label it read. `project.godot` sets
    `locale/test.editor="en"`: the `.editor` suffix applies it only when the
    binary carries the editor feature tag, which is every run from the dev
    build — suites, probes and harnesses — and never an exported game. The
    language setting also leaves the locale alone under a harness. So a test
    that wants Russian sets it itself with `TranslationServer.set_locale("ru")`
    and puts the old one back in `after_test`, as `net_text_test` and
    `i18n_test` do — and a suite that forgets to put it back hands every suite
    after it Russian.
18. **A carriage return is only found by a binary-safe search.** On Windows a
    plain `grep -l $'\r'` reports zero files even when there are some. That is
    how a CRLF got past a check that had "verified" it. Use `grep -U` (as
    `check_conventions.sh` does: `grep -rlU`), or read the bytes — the PO-file
    case in `net_text_test` checks for byte 13 directly.
19. **A probe that can pass for the wrong reason is worse than none.** The
    roommate probe's first race version asserted that the victim lost a heart,
    and passed with the relay turned off: an enemy at the bottom of the pit
    wandered into the victim and took one locally. It now counts only a heart
    lost inside an RPC — `get_remote_sender_id()` non-zero while `take_damage`
    runs. The server probe's first attack check had the same flaw from the
    other side (CLAUDE.md §7). Before trusting a new check, break the thing it
    guards and watch it fail.
