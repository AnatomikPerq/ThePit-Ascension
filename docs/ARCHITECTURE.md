# Architecture

How the game is put together, and — more importantly — where a change goes.
The measure of this codebase is that the owner's planned features (new
worlds, bosses, abilities, characters, mouse control) would slot in without
restructuring anything. Every section below ends with the seam a future
feature would use.

## The one-screen map

```
autoloads   Boot      FIRST: installs a downloaded build, or rolls one back
            Fx        cosmetics: shake, pooled bursts, popups, ghosts
            Audio     SoundBank playback over AudioStreamPolyphonic
            Game      this MACHINE: roster, the climber it picked, records
            Router    the only place scenes swap; runs start seeded here
            Net       this machine's CONNECTION; inert until host()/join()
            Hub       the one door between a client and a dedicated server;
                      what a server says arrives as a code (NetText)
            Settings  what the player chose: volumes, language, updates, window
            InputDevice  keyboard or pad: which device the hints should name
            Telemetry LAST: sends a finished run's report, for a player who said yes

scene flow  MainMenu ──► MultiplayerMenu ──► Lobby ──► World  (peer-to-peer)
                │              └► ServerConnect ─► ServerLobby ─► World
                └──────────────────────► World      (solo, fresh seed)

server      PitServer ─► RoomManager ─► Room ─► World  (one per room,
            (--server)   AuthService    NetSession      simulation_only)

directory   PitDirectory ─► HttpListener ─► DirectoryStore ─► VerifyKeyStore
            (--directory)   lists servers; the only thing that grants a badge

update      UpdatePanel ─► UpdateClient ─► UpdateStore    (the menu: ask, fetch,
            (main menu,     (check, verify  (user://update) verify, keep)
             connect screen) then parse)        │
                                           Boot ─► UpdateInstaller  (next start:
                                                   swap the .pck, probation)

run         RunRecorder ─► RunReport ─► Telemetry ══HTTPS══► PitDirectory ─► RunStore
reports     (in World:      (the schema, (three gates,         (/v1/runs)      (one line
             one per run)    both ends)   no queue)                             per run)

world       WorldProfile ─► WorldGenerator ─► WorldPlan ─► WorldBuilder
pipeline    (.tres numbers)  (seeded draws)    (records)    (nodes)

entities    Player (one per peer,   enemies = movement script + EnemyCombat
            a CharacterDef each)    component + stats .tres + Sync
            Strike/SwordStrike      breakables = Destructible component
            Shockwave / Bomb        spectators = SpectatorCam, no avatar

            OilCan                  pickups = DropDirector, one per room

events      Blast     the one explosion: decide once, replay everywhere
```

## Autoloads

- **`Boot`** (`src/update/update_boot.gd`, class `UpdateBoot`) — first in the
  list on purpose, and the only autoload that does its work in `_init`. Before
  any other script, scene or sound has been asked for, it decides whether the
  build that just started is the one that should be running: a newer verified
  build waiting means put it in place and start again; a freshly installed
  build that keeps failing to start means put the old one back. In a checkout,
  a test, a probe or a console program it returns before reading anything. See
  [The updater](#the-updater).
- **`Fx`** (`scripts/fx.gd`) — screen shake (trauma model), particle bursts,
  score popups, dash ghosts, debris, damage flashes, screen flash. Everything
  world-space spawns under `Fx.effects_root`, which the active scene registers
  (World does) — there is no fallback to `current_scene`, and effects die with
  their scene. Bursts are pooled per root and returned on the particles'
  `finished` signal. The look of each burst is a `BurstPreset` resource in
  `data/fx/`. `Fx.listener_position` is where this machine's eyes are (World
  keeps it on the local avatar): `loudness_at` and `shake_from` read it, so
  feedback from an event across the pit fades instead of jumping every player's
  camera for everybody else's fights.
- **`Audio`** (`src/audio/audio_manager.gd`) — loads
  `data/audio/sound_bank.tres` (a `SoundBank` of `SoundDef`s) and plays ids
  through one `AudioStreamPolyphonic` player per bus. No synthesis, no
  hand-rolled voice pool. `play_at(id, pos)` adds a positional voice
  (`WorldSound.tscn`, an `AudioStreamPlayer2D`) under `Audio.world_root` —
  whether distance actually applies is a flag on the `SoundDef`, so which
  sounds attenuate is an inspector decision. The 2D listener is the active
  `Camera2D`, i.e. each machine's own avatar, which is the whole of the
  multiplayer story for audio distance.
- **`Game`** (`scripts/game_state.gd`) — what belongs to this MACHINE rather
  than to a run: the `CharacterRoster`, the climber this machine picked, the best
  score it has ever set, and which peer it is. It answers the old run questions
  (`Game.local_run()`, `Game.add_score()`) by forwarding to whichever `RunLedger`
  the active world registered, the same "the active scene registers itself"
  arrangement `Fx.effects_root` uses.
  It also keeps the machine's **records** — one book per climber (best score,
  highest ascent, runs, wins) beside the single best score — and writes them
  through `save_path`, a variable rather than the constant so that a suite can
  point it somewhere else and never touch the real save.
- **`RunSummary`** (`src/core/run_summary.gd`) — what a finished run came to, as
  named fields. World fills one in and hands it to the end screen; it replaced a
  preformatted string, which was all the screen ever knew and all it could show.
- **`RunLedger`** (`src/core/run_ledger.gd`) — the score, kills and combo of ONE
  run, authored into `World.tscn` as `Run`. It moved out of `Game` for two
  reasons and the second is the one that forced it: `new_run()` clears the table,
  so a fourth room starting a climb wiped three others; and the score and kill
  events are `@rpc`s, addressed by node path, and the autoload's path is one path
  shared by every room. Inside the world it is `World3/Run` — a path that exists
  only for that room's peers.
- **`Settings`** (`src/ui/settings.gd`) — what this machine's player chose
  about presentation. Every value is a property; assigning one applies it and
  saves, so a settings screen is controls bound to names and there is no Apply
  button to forget. Volumes sit ON TOP of the bus layout (the layout authors
  Music at −18 dB and a player's 100% must still mean that mix); shake and
  flashes are pushed into `Fx` as two scale factors, so Fx depends on nobody.
  It lives under `src/ui` on purpose — outside the build fingerprint, because a
  volume slider has not changed the game a server is running.
  Two of its values are not about the picture or the mix. `language` (`auto`,
  `en`, `ru`) goes to `TranslationServer` — see [Translation](#translation) —
  and is left alone under a harness, so the developer's own choice of Russian
  never decides whether a suite passes. `check_updates` is the switch on the one
  request a solo game ever makes: the main menu of a released build asking,
  once per launch, whether a newer build exists. It was the one thing a solo game
  did over the network, so it got a switch; the second thing, a finished run's
  report, got one too. `share_runs` is that switch, and it is a word rather than
  a bool — `unasked`, `yes` or `no` — because "nobody has asked yet" is the state
  that decides whether the main menu asks. Anything read from the file that is
  not exactly `yes` or `no` comes back `unasked`, never `yes`, and RESET TO
  DEFAULTS turns an answered `yes` into `no` rather than back into a question:
  a reset may move consent towards off, and only that way. Nothing is applied
  when it changes; the `Telemetry` autoload reads it at the moment it would
  send. See [Run reports](#run-reports).
- **`InputDevice`** (`src/core/device_tracker.gd`, class `DeviceTracker`) — which
  hands are on the game, keyboard and mouse or a pad, so that every hint names a
  binding that is true for the player reading it. See [Input](#input).
- **`Telemetry`** (`src/telemetry/telemetry.gd`, class `RunTelemetry`) — the
  last autoload in `project.godot`. It takes a finished run's report and sends
  it, if the build, the player and the report all allow it, and otherwise drops
  it; nothing else in the game makes that decision. Its `HTTPRequest` is built
  the first time something is actually sent, so the servers, probes and dev runs
  that load the autoload and never send carry no node for it. See
  [Run reports](#run-reports).
- **`Harness`** (`src/core/harness.gd`) — not an autoload, one static question:
  is this process the game being played, or something exercising it? The save
  and the settings write themselves the moment they change, which is right for
  a player and wrong for a probe, so a process started with `-s` or with a
  scene under `tools/` keeps its own `*.harness.cfg` files. Before this, one
  afternoon of verification left the real save saying Cyn had won five times
  and the real settings saying the music was off.
- **`Hub`** (`src/net/hub.gd`) — every message between a client and a dedicated
  server, in one node at one path. Not tidiness: it is where the sender is
  resolved, rate-limited and checked, and a server with twenty doors to guard
  will eventually leave one unguarded. In-run traffic does not come through it —
  once a room starts, the room's own world replicates.
  What a server tells a player through it — a refusal, a notice, a kick, a
  system line in chat — is a `{code, args, text}` message, not a sentence, and
  the client words it in its own language with **`NetText`**
  (`src/net/net_text.gd`): the server cannot know what language each player
  reads and must not be the one deciding. The arguments come from a machine the
  player trusted with a game and nothing more, so they are checked by type and
  length and only ever formatted into a template this build ships.
  [NETWORKING.md](NETWORKING.md#what-a-server-says-is-a-code-not-a-sentence) has
  the whole of it.
- **`Router`** (`src/core/router.gd`) — the only place scenes swap.
  `start_run(seed)` instantiates World and sets `world_seed` **before**
  `_ready()` generates the level — the same seam used by the fingerprint
  harness and the multiplayer host. Every transition lands unpaused.
- **`Net`** (`src/net/net.gd`) — see [NETWORKING.md](NETWORKING.md).
  `Net.active` is false until the lobby opens a session; with no session,
  every networked code path is skipped and the game is the solo game. It
  describes this MACHINE's connection; **which room a thing is in** is a
  `NetSession`, one per run, held by the world — a distinction that did not
  matter until one process hosted several runs.
  A `NetSession` is also how one player's machine tells ANOTHER player's
  avatar something: `to_owner` from the sender, guarded on the receiving end by
  `relay_to_owner`. Peer-to-peer that is a plain `rpc_id`. On a dedicated server
  clients are connected to nobody but the server, so the server is the relay —
  and since what it relays (a rival's dash-stomp) costs somebody a heart, it
  checks the room, the sender and its own picture of the two avatars before it
  forwards. [NETWORKING.md](NETWORKING.md#what-the-server-passes-on-between-clients).

## The dedicated server

`src/server/`, and it is a build of this project rather than a separate program:
it runs the same `WorldGenerator` and the same entities, with presentation turned
off (`World.simulation_only`). A server written separately would diverge from the
game on the first patch, and the divergence would show as players falling through
platforms rather than as a compile error.

```
PitServer          boot, the socket, the gatekeeper, who is connected, the tick
  AuthService      the handshake, on Godot's own auth hook
  RoomManager      rooms; each running one holds a World at /root/World<id>
  ChatService      chat, and the reason mute exists
  Moderation       kick / ban / mute / warn / move — the verbs, in one place
  MovementGuard    a tripwire on client-authoritative movement, not a wall
  RconService      the same commands over TCP
  StatusEndpoint   one line of JSON for a monitor
  CommandRegistry  one command set; the console, rcon and the in-game panel
                   all dispatch through it, permission check included
  ServerSettings   the schema; server.cfg, `set`/`get` and the panel's editor
                   are all generated from it
```

*Seam:* a new setting is one line in `ServerSettings._declare()`. A new command
is one `ServerCommand.make(...)` and it appears in all three front-ends with its
right enforced. A new moderation verb goes in `Moderation` and gets a command.
Operating it is [SERVER.md](SERVER.md); the rule that it must be rebuilt with the
game is [CLAUDE.md §8](../CLAUDE.md).

## The updater

`src/update/`. A released build finds out that a newer one exists, asks the
player, fetches it, and comes up as that build on the next start. It is here
because every change to the simulation moves the content fingerprint, and a
server refuses every build that is not its own: without it, each update would
cut off every player who did not go and download the game again by hand.

```
BuildInfo          which build this is: version() for people, build() for the
                   updater — an integer that only goes up; 0 is "a checkout"
UpdateChannel      data/update/channel.tres: where to ask, and the public key
UpdateClient       check(), download(), restart() — and nothing about when
UpdateVerifier     RSA over SHA-256, and SHA-256 of a file, on the engine's Crypto
UpdateManifest     one published build: version, build, engine, a pack per platform
UpdateStore        user://update: the waiting build, and notes about the last install
UpdateInstaller    swaps the pack beside the program; keeps the old one as .old
UpdateBoot         the Boot autoload: installs at the first line of game code
UpdatePanel        the one line on the main menu and the connect screen
```

**Two halves, and only one of them installs.** The *menu* half
(`UpdateClient`, driven by `UpdatePanel`) downloads a build into the user
directory and verifies it; it can take as long as it likes and fail without
consequence, and it never starts a download because a check found something —
finding a build makes a button, and the player presses it. The *install* half
is `Boot`, the first autoload, from its `_init`: the one moment nothing has been
loaded that a swap could pull out from under. The engine opens the pack per
resource and closes it again, so at that line nothing holds it; `Boot` puts the
new pack in place, starts the program again with the same arguments, and the
old process leaves without loading another byte. Installing from the menu would
mean replacing the file the running game is still reading resources out of.

**The order of trust.** `check()` fetches the manifest, fetches its detached
signature, verifies the one against the other with the key shipped inside
this build — and only then parses. Nothing that came off the network is
interpreted before the key has vouched for it. `UpdateManifest` still checks
every field by type and size afterwards, so that a manifest written by a script
on a bad day fails as "not a manifest" rather than as a download of nothing from
nowhere. The pack download is capped at the signed size (`body_size_limit` — a
server that keeps sending past it is cut off) and held to the signed SHA-256
before it is moved into place, and the manifest is written last, because its
presence is what says "there is an update here". Being on disk is not being
trusted: `UpdateStore.staged()` verifies the signature and the pack again every
time a waiting build is looked at, and `UpdateInstaller.install()` hashes the
copy again after making it, in the folder it will run from. Only a HIGHER build
number is accepted, a build already waiting counts as much as the one running
(a replayed older release is not offered in place of a newer one already
downloaded), and a build that was rolled back is not offered again.

**Why it is a swap.** The game ships as `ThePitAscension.exe` and
`ThePitAscension.pck` beside it, and the engine loads the pack with the
program's name from the program's folder. The first design left the install
alone and restarted the game pointed at a pack in the user directory with
`--main-pack`. It passed every test that did not export a build and failed the
one that did: official release templates are compiled without path overrides
and refuse the flag. So an update replaces the pack beside the program — copy
in as `.new`, the current one renamed to `.old`, `.new` renamed into place, and
the old one put straight back if the last rename fails. A game with no pack
beside it, or unpacked into a folder it may not write, cannot install
(`UpdateInstaller.possible()`) and is sent to the download page instead of
being left holding a build it can never use. So is a release on another engine
(`UpdateManifest.engine`): a pack is resources for one engine build, and a new
Godot is a full download.

**Probation, rollback, and the rejected build.** A build that has just been
put in place is on probation (`installed.txt`: which build, how many starts).
Every start is counted; once it has lived `CONFIRM_FRAMES` frames it is trusted
and the `.old` pack is deleted. A start that finds the count already at
`MAX_ATTEMPTS` means the build never got that far, so `Boot` puts the previous
pack back, remembers the build as rejected and leaves the menu a one-word note
to say so once. A count that cannot be written down rolls back at once — the
count is the only thing that makes a broken build's restarts finite — and notes
about a build that is not the one running are dropped rather than acted on,
because acting on them is how a restart loop would begin. `UpdateBoot.decide()`
is a pure function of a `Facts` object for exactly this reason:
`test/update_test.gd` drives it through every case without a disk or a process.

**What the signature protects.** The network: nobody who can answer for the
download address can get a build accepted, so the key is the whole of the
trust, and a channel with no key is not a channel that trusts everybody — it is
switched off (`UpdateChannel.configured()`). It does not protect against
somebody who can already write the user directory as the player; they can do
anything the player can. Addresses are checked as well (`UpdateChannel.allows`:
HTTPS only, no credentials in a URL, plain HTTP to loopback only for the probe),
because the manifest's own address is not signed by anything. The private key
belongs to the owner and lives outside the repository; `tools/update/make_keys.sh`
makes the pair once, writes the public half into the channel and refuses to
replace one that is already there without `--replace`, because every installed
copy trusts exactly the key it shipped with. **The shipped channel has no key
yet, so the updater is off until the owner runs it.**

**Where it does nothing.** A checkout, a test, a probe, a dedicated server and
a directory: `UpdateBoot.decide()` says RUN before it looks at anything else
unless the process is an exported template stamped by the release script
(`BuildInfo.is_release()`), not under `Harness`, and not `--server` or
`--directory` — an operator updates those on purpose. The menu half asks
`UpdateClient.wanted_here()`, which adds that the channel must be configured,
and `test/update_test.gd` pins that it says no under a harness. That is how
"single-player never opens a socket" stays true where it is tested; CLAUDE.md
§4 has the rule as it now reads. On the main menu the panel asks once per
launch, unless `Settings.check_updates` is off, and says nothing unless there
is something to do — a failed check is the log's business, not the player's.
On the connect screen it is asked when a server refused this build as out of
step (`protocol_mismatch` or `content_mismatch`), and there it says everything,
including "you have the newest build", because then it is the server that is
behind.

**Polled, never threaded.** A threaded `HTTPRequest` reads in blocking mode and
`cancel_request()` waits for its thread, so cancelling against a server that has
gone quiet froze the game for as long as the server stayed quiet; the update
probe found it by hanging. The download is `use_threads = false` with a
megabyte `download_chunk_size`, and a stall timer cancels one that stops
arriving.

`src/update` and `data/update` are outside the content fingerprint, for the
reason `src/ui` is: the updater changing has not changed the pit a server is
running, and must not oblige every server to redeploy.

Verifying it is three things at three distances: `test/update_test.gd` for the
judgement, `tools/run_update_probe.sh` for the network (a signed release served
off loopback, and every way a release can be wrong staging nothing), and
`tools/update/install_test.sh`, which exports two real builds and is the only
thing that proves an installed game really comes up as a downloaded one — the
check that caught `--main-pack`. Cutting a release, and `make_manifest`, which
signs one and then verifies it the way a player's game will, are
[RELEASE.md](RELEASE.md).

*Seam:* a fork that ships its own builds changes one `.tres` —
`data/update/channel.tres`, its address and its public key — and nothing else.
A new platform is one more pack entry in the manifest, keyed by
`UpdateManifest.platform()`; the game takes each pack's address from the signed
manifest, so no code learns where it lives.

## Run reports

`src/telemetry/`, and the receiving end in `src/directory/`. When a run ends, a
released build can tell the server directory how it went — for a player who was
asked and said yes, and for nobody else. It is here for stage 1 of the roadmap,
which is gated on "no upgrade taken in more than 60% or fewer than 5% of
offers": a developer cannot measure that by playing his own game, because he is
the one player who already knows it. Operating the receiving end — the file,
the settings, the `runs` command — is [SERVER.md](SERVER.md#run-reports).

```
HurtCause       the vocabulary of "what took a heart": one short id per source
RunRecorder     one per World: begin, took, finish — turns this machine's run
                into one RunReport
RunReport       the schema: what is sent, and what the directory will accept
RunTelemetry    the Telemetry autoload: three gates, then one POST or nothing
ConsentPanel    the question, asked once, from the main menu
RunStore        the directory's side: one line of JSON per run, appended
RunStats        what a pile of reports says; behind tools/telemetry_report.gd
                and the directory's `runs` command
```

**One class is both the wire format and the answer to "what do you collect".**
`RunReport` (`src/telemetry/run_report.gd`) is filled in by the game, written
with `to_dict()`, and read back by the directory with `parse()` — the same code
at both ends. So a field cannot be collected on one side without appearing in
that file for anybody to read, and the list of its variables is the whole of
what a player agreed to. What it leaves out it leaves out by construction rather
than by policy: there is no name, account, address or machine anywhere in it,
and no free text — every string is checked against a short fixed alphabet and a
length (`_made_of`), so there is nowhere for anything else to ride along. The
client asks `check()` before it sends, which is `parse(to_bytes())`: a bug in
what the game collected is caught on the machine that made it, not as a silent
refusal at the other end.

**The path of a report, and who owns each step.**

1. *The avatar's own machine counts what hurt it.* `Player.take_damage(amount,
   cause)` and the crush path both go through `_note_hurt`, which keeps
   `hurt_by` (cause → hits) and `last_hurt`. Only a heart that actually came off
   is counted — a hit absorbed by invincibility was not one — and since health
   is only ever changed on the machine steering the avatar, so is the tally.
   The cause is a `HurtCause` id: an enemy names itself from its `EnemyStats`
   file name (`HurtCause.of`), so a sixth enemy needs no new id. **Nothing on
   the wire changed for it.** `remote_hurt` still carries no argument; the
   receiving machine works out a cause in `_remote_hurt_cause()` — in a race,
   a sender that is not the host is a rival, and so is one standing over our
   head inside the box the relay trusts; otherwise it is the enemy nearest
   underfoot (`HurtCause.nearest_enemy`). A cause is a label on a hit that was
   going to happen anyway, and no rule in the game reads it.
2. *The World's `RunRecorder` turns the run into a report.* `begin` when the
   avatars exist, `took(def, menu)` from `World._apply_upgrade` — before the pick
   leaves the pool, so what is still in it is exactly what the menu showed — and
   `finish(outcome)` when the run is over for this machine. Death, the win and
   the end of a session each call `finish`; abandoning a run in any way —
   RESTART, MAIN MENU, a host's restart, a dropped connection — ends with the
   World leaving the tree, so `World._exit_tree` is the one place that says
   `left`. The first `finish` wins and every later one is ignored, so a death
   followed by RESTART is one death. A `left` from a climber already out of
   hearts — RESTART pressed during the death animation — is recorded as
   `died`; in a session, a climber lying down when somebody reaches the surface
   `died`, and a racer on her feet `lost`. A machine with no avatar of its own,
   a spectator or a dedicated server, never begins and never reports.
3. *`Telemetry.submit` decides, and sends or drops.* See the gates below.
4. *The directory parses, stores, and answers.* `PitDirectory._serve_run`
   rate-limits by address, in memory, then `RunReport.parse`, then
   `RunStore.append`. Every refusal gets the same `400` — over the rate,
   malformed, full or a disk error — because the difference is no use to a
   client that drops what it cannot deliver and of some use to anybody probing;
   the operator gets the reason in `run_refusals` and the log. With `runs/accept`
   off the path answers exactly as a path that never existed.

**Three gates, each a function a test can call.** `RunTelemetry.available()`
— this build could ever report: an exported release (`BuildInfo.is_release()`),
not under `Harness`, not `--server` or `--directory`, not a headless display,
and with an `https://` directory to report to; the build facts are arguments,
so a suite can say "even a released build with somewhere to report to" and
still be told no. Consent — `RunTelemetry.consent()` reads `Settings.share_runs`
at the moment of sending and answers `yes` only for exactly `yes`. A valid
report — `RunReport.check()`. `RunTelemetry.would_send(report, consent,
can_report)` is the decision with all three passed in, and `submit()` is that
decision applied. It reports to the directory the game already knows
(`DirectoryDef`) on one more path, `/v1/runs`, so no new address is baked into
the build, and a build shipped with the directory off reports nothing.

**Consent is three states, not a bool.** `unasked`, `yes`, `no` — because the
question is shown only while nobody has answered, and a bool cannot tell
"never asked" from "said no". `ConsentPanel.should_ask(available, answer,
other_panel_open)` is the whole rule for when the main menu puts it up, and is
pure for the same reason the gates are. Closing the panel without choosing is
recorded as `no`: an answer nobody gave is not consent, and a question that
comes back every launch until it gets the answer it wants is not a question.

**No queue and no retry.** A report that cannot be delivered is dropped. A pile
of unsent reports on disk is exactly the record of a person's play this is
built not to keep, and a report is about a moment that is already over. While
one request is in flight at most `MAX_WAITING` more wait in memory; past that
the next is dropped too, because more than that means the network is gone. The
request is not threaded, like every `HTTPRequest` here — a thread is a second
clock in a game that keeps one, and a threaded request's cancel blocks (see
[The updater](#the-updater)) — and it runs with `PROCESS_MODE_ALWAYS`, so a
report sent as the upgrade menu pauses the tree is not held by it. A refusal is
logged once as a warning, because a refused report is almost always this build
collecting something the schema does not allow.

**The directory stores the canonical form, and the day.** What goes on disk is
`to_dict()` of what was *parsed*, never the bytes that arrived: a field this
build does not know never reaches the file, and nothing a sender put in the
body survives except what the schema read out of it. Beside it goes `day`, the
UTC date, and nothing finer — the address is used for the rate limit and never
reaches `RunStore` at all, so it cannot write down what it is never given. A
time of day would be the one field that could tie a report to a session
somebody remembers; a day is enough to split the data across an update.

**Appending, not rewriting.** Every other file on the operator's side is small
and rewritten whole through `JsonFile`, which is right for them. This one only
grows, one file per month (`runs/runs-YYYY-MM.jsonl`), and rewriting a month to
add a line would make every report cost the whole file and widen what a crash
can damage from one line to all of them. So a report is one write at the end;
a torn last line is fenced off by the next append starting on a fresh line, and
skipped and counted by `RunStats` when read. Nothing repairs it in place,
because repairing is rewriting.

`src/telemetry` is not among the folders the content fingerprint walks, for the
reason `src/ui` is not: what a client reports about a run is not part of the pit
a server runs. The hooks are — `player.gd` and `world.gd` are simulation files —
so adding them moved the fingerprint once, and a change to `RunReport` alone
does not.

*Seam:* a new field in the report is three changes made together — the variable
and its check in `RunReport`, the `FIELDS` list in `test/run_report_test.gd`,
and the sentence on `ConsentPanel.tscn` that tells the player what is sent — or
the game is collecting something it did not tell anybody about. A new source of
damage passes a cause: `take_damage(amount, cause)` with a `HurtCause` id, or
`HurtCause.of(stats)` for anything with a stats file; a hit with no cause is
not counted at all.

## World pipeline

One source of truth, four stages:

1. **`WorldProfile`** (`src/world/world_profile.gd`, instance:
   `data/worlds/pit.tres`) — every number the pit is built and paced from:
   shaft dimensions, platform-row ramps, mover odds and speeds, the list of
   set pieces, spawn table, camera limits, milestone fractions. References a **`WorldTheme`**
   (`pit_theme.tres`): textures and the background gradient.
2. **`WorldGenerator.generate(profile, seed)`** — deterministic; draws from
   the global RNG after `seed()` (measured: a `RandomNumberGenerator`
   instance produces a *different* stream for the same seed, and the global
   stream is what all existing worlds were built from). **The draw order is
   a contract** — reordering it silently changes every world and desyncs
   every session. New draws go at the end of a block, never between
   existing ones.
   **Set pieces come first.** Before any row is rolled, three draws per level
   pick a `StructureDef` from the profile's list, where in the level it stands
   and which way round — made whether or not the piece ends up fitting, so the
   stream has the same shape for every seed. Its ledges go into the plan as
   ordinary static platforms and its band is recorded; the row loop then skips
   that band exactly the way it skips a divider, before the chance draw.
   The list is twelve drawings for seven levels, and no level gets the piece
   the level below it got. The pick is an index into that list, so adding a
   drawing changes which piece many seeds get — same stream, different pit —
   and moves the fingerprint like any other change to the world.
3. **`WorldPlan`** — pure placement records (statics, movers, set-piece bands,
   free zones).
   Never travels over the network; every peer rebuilds it from the seed.
4. **`WorldBuilder.build(plan, theme, parent)`** — turns records into
   bodies. Static platforms instantiate the authored `Platform.tscn`;
   walls/floor/dividers are assembled from the theme's textures the way a
   TileMap emits colliders.

The oracle: `tools/world_fingerprint.tscn` hashes the generated collision
rects per seed. It proved the stage-4 refactor byte-identical, and it is the
same property multiplayer stands on.

Every piece the builder makes is **named after its place in the plan**
(`Plat17`, `Mover3`, `Wall8`). That is load-bearing, not tidiness: the world
never travels, so a platform destroyed mid-run can only be identified to the
other peers by name, and a name derived from the plan means the same node
everywhere. Left to Godot's duplicate-name handling they would be
`@Platform@7`-style names off a per-instance counter, which agree between peers
only by luck.

**A set piece is fair because a test flies it.** Fairness used to be a
paragraph in `src/defs/structure_def.gd` that a person had to keep. It is still
written there, and `test/world_generation_test.gd` now enforces it: every
drawing in the profile's list, both ways round if it may be mirrored, flown by
each distinct way of jumping on the roster with nothing unlocked — jump speeds,
gravity, run speed and body size read from the climbers and from `Player.tscn`,
never copied — at the physics rate, with platforms solid from below as
`player.gd` makes them. It asks whether every ledge of the bottom row has a way
to the top row (a bottom ledge under a lid is a trap, not an entrance), and
whether a climber arriving from a random two-block foothold one row below,
anywhere across the width, has a bottom ledge to get onto. A second case feeds
it deliberately unfair drawings, because a model that cannot say no proves
nothing. If an old piece starts failing, the model is the first suspect.
`tools/world_balance.gd` still measures what the pieces did to the pit as a
whole; [CONTENT.md](CONTENT.md#set-pieces) has the numbers.

*Seam:* a *new world* is a new `WorldProfile` + `WorldTheme` pair — two
`.tres` files, zero scripts. A *new set piece* is a `StructureDef` `.tres` —
the drawing is a string, one character per block — and a row in the profile's
`structures`; the generator does not change, and the fairness test picks it up
from the list by itself, so a drawing that cannot be climbed does not go in. A structure made of something
other than platforms would extend the generator with a new record type and the
builder with its constructor, gated behind profile fields — and if it should be
breakable, a `Destructible` node with a strength on its scene, nothing more.

## Characters

One `Player` scene, one `player.gd`, and a **`CharacterDef`** resource
(`src/defs/character_def.gd`, instances in `data/characters/`) for everything
that differs between climbers: hearts, jump strength, how many jumps come free,
which attack scene, which `SpriteFrames`, and the upgrade pool. `player.gd`
reads it once in `_ready()` and nothing in the game asks *who* it is steering —
if a difference cannot be expressed as a field there, the field is what is
missing, not an `if`.

**`UpgradeDef`** (`data/upgrades/`) is one thing a climb can hand you: a title
and one of five effects (extra jump, attack, shockwave, +1 max HP, ranged).
A character's `upgrades` array is a **single-use pool** — an upgrade leaves it
when taken, so the menu only ever offers what is missing, one left is granted
without asking, and a milestone with nothing left pays score instead.

**`CharacterRoster`** (`data/characters/roster.tres`) is the ordered list the
select screen shows, a resource rather than a folder scan because the order is
a design decision. `Game.roster` loads it; `Game.selected_character` is this
machine's pick, saved between runs and resolved through the roster so an
unknown id falls back instead of failing.

In a session the picks are locked into the roster **with the seed**
(`Net.session_characters`), so every machine builds the same avatars in the
same order before the first frame, with no handshake. A peer may also pick
nothing at all, which is what a spectator is.

An upgrade also carries its own presentation — `icon` and `action` — which is
how the upgrade card and the HUD chip draw it without knowing what it is, and
`Player.cooldown_left(effect)` is the one question the HUD asks to sweep a
cooldown over that chip. A passive upgrade has no action and answers 0.
`action` names an InputMap action (`attack`, `air_dash`), not a key: it used to
be `key_hint`, a string like "LMB" typed into the `.tres`, which was only ever
true for one device and was a lie on the card of somebody holding a pad.
`key_hint` is still there to read, derived through `KeyNames.hint(action)` every
time it is asked, so it is never stored and never stale.

*Seam:* a *new character* is a `SpriteFrames`, a `CharacterDef` `.tres`, its
upgrade `.tres` files and a row in the roster — no scene and no script. A *new
kind of upgrade* is one more `Effect`, one more branch in
`World._apply_upgrade`, and — if it has a cooldown — one more line in
`Player.cooldown_left`.

## Entities

- **Player** (`scenes/Player.tscn`, `scripts/player.gd`) — physics, input,
  damage, crush handling, and the downed state. Carries `peer_id` and a
  `CharacterDef`; input runs only on the owning machine, remote copies run a
  puppet branch fed by a `MultiplayerSynchronizer`. Animations are
  `SpriteFrames` clips picked by a tiny state function; the invincibility blink
  is an `AnimationPlayer` clip.
  The art is authored on a 32×38 canvas against a 48×64 collision box, so the
  `AnimatedSprite2D` is offset 6 px up to stand the feet on the bottom of the
  box — `tools/visual_check.tscn` puts every climber on one baseline for exactly
  this reason.
  `DashBox` is a second `Area2D`, the body grown two art pixels on every side
  and live only while a dive is: a dash that clips a shoulder still lands. It is
  on its own `player_stomp` layer rather than `player_attack`, because a race
  rival's `HurtBox` watches that layer and diving past somebody is not a punch.
  `rebound(speed)` is the one answer to "what does coming down on something
  give back": the bounce, the end of the dive, and the air dash in hand again.
  A stomp, a rival's head and a trampoline all go through it.
  The jump button is two timers and a flag — `JumpBufferTimer` remembers a press
  made just before landing, and `_jump_cut_armed` lets releasing the button cut
  a rise that the button started. It is armed by the input path alone, which is
  why a suite that calls `_try_jump()` still measures the full height.
  `shove(from, strength)` is the one entry point for "something moved this avatar
  that was not its input" — a blast, a rival's hit, whatever comes next. It is a
  decaying impulse *added* to velocity rather than a write to it, because
  `_handle_input()` assigns `velocity.x` outright every frame and a knock written
  straight into velocity is erased on the next tick.
- **Enemies** — each is a movement script plus two authored `Area2D`s
  (`StompArea`, `DamageArea`) plus the shared **`EnemyCombat`** component
  (`src/entities/enemy_combat.gd`): the whole contact matrix (strike beats
  stomp beats contact damage), despawning, kill credit, and the
  nearest-living-avatar retargeting. Per-enemy numbers (score, rebound,
  dash requirement, sounds) are `EnemyStats` resources in `data/enemies/`.
  Death *reactions* stay in the owner script, hooked to the `killed` signal
  — golem petrifies into a platform, slime leaves a trampoline.
- **Bullet** (`scenes/Bullet.tscn`, `scripts/bullet.gd`) — Tessa's shot, and the
  only ranged thing in the game. Spawned by the same kind of `call_local` RPC a
  Strike is, then flat and straight at a fixed speed from a muzzle position every
  machine agrees on, through geometry every machine rebuilt from the same seed —
  so it needs no replication of its own. It dies on the first surface, and one
  physics frame after touching an enemy rather than inside the overlap callback,
  because an enemy resolves its own kills in `_physics_process` and would
  otherwise sometimes find the hitbox already gone.
- **Attacks** — `Strike`, `SwordStrike` and `Shockwave` put their hitbox in the
  `"strike"` group and stamp `owner_peer` metadata on it; enemies react to the
  group and credit the metadata, so neither side knows the other's scenes. The
  first two are the *same script* with different exports: dwell, how far out it
  sits, reach, shape and frames are all authored per scene, and which one a
  climber swings is a field on their `CharacterDef`. Cyn's is one drawing spun
  and scaled by an `AnimationPlayer` clip rather than a frame sequence, which is
  the same rule as everywhere else: a transform that moves over time is a clip,
  never a `sin()` in `_physics_process`. They also
  stamp `hit_reach`, how far the hitbox extends from its own centre, so anything
  that cares *how squarely* it was hit can ask — the bomb throws roughly twice as
  far for a dead-centre catch. A Shockwave updates it as the ring grows; a blast's
  own hitbox reports the blast radius.
- **Oil canister** (`scenes/OilCan.tscn`, `scripts/oil_can.gd`) — the first
  thing in the game that is neither an enemy nor a hazard. A `CharacterBody2D`
  on NO layer with only `WORLD` in its mask: it lands, and nothing else knows it
  exists. The authority moves it and sees who touched it; the heart is a request
  to the taker's own machine (`Player.take_oil` / `remote_oil`), because health
  is never written by anybody else.
  Whether a kill leaves one is not the enemy's call. **`DropDirector`**
  (`src/core/drop_director.gd`, authored into `World.tscn` as `Pickups` with its
  own `MultiplayerSpawner`) is asked by `EnemyCombat` on every kill and holds
  the two numbers that bound the pit's generosity — a minimum gap and a cap on
  how many lie around. It is found through `NetSession.in_world`, never a
  tree-wide group, and with no director above — every unit suite — nothing
  drops, which is what keeps those suites deterministic.
- **Bomb** (`scenes/Bomb.tscn`, `scripts/bomb.gd`) — a falling hazard rather
  than an enemy: no `EnemyCombat`, no stomp, no kill. It has three states
  (falling, thrown, spent) and its whole job is deciding *when* to go off.
  Falling, it passes through the level entirely — no `move_and_collide` in that
  branch. Thrown by a Strike or Shockwave, it becomes a real body on an arc and
  the next thing it touches ends it. All its numbers are a `BombStats` `.tres`.

## Blasts and destruction

An explosion is the one event that changes the world after it is built, so it
gets its own seam: **`Blast`** (`src/core/blast.gd`), two static functions.

- `Blast.targets(from, epicentre, def)` — sim authority only. Walks the
  `"destructible"` group and answers in absolute node paths.
- `Blast.detonate(from, epicentre, def, credited_peer, doomed, point_blank_peer)`
  — runs on every machine off one replicated event: fireball, rubble, positional
  sound, distance-scaled shake and flash, the named pieces broken, this machine's
  own avatar hurt and shoved if it was inside, and the score credited by the
  authority. `point_blank_peer` names the one player who set it off with their
  own body; that machine, and only that machine, gets the harsher version — two
  hearts, a much bigger shove, a flat deep boom and a screen-filling fireball.
  Nothing about the spectacle travels, because the avatar's position already
  does: everyone else watches them leave at speed.

Why two steps rather than "every peer recomputes it from the seed": a moving
platform's live position is a function of how many physics ticks *that* machine
has run, so a mover at the edge of a wave breaks on one screen and survives on
another. The host decides once and names the casualties.

Enemies die through the hitbox on `Explosion.tscn`, which joins the `"strike"`
group and carries `owner_peer` — the same contract a punch uses. No enemy scene
knows bombs exist, and the spitter's acid blobs fizzle for free.

**`Destructible`** (`src/entities/destructible.gd`) is the other half: a
component, like `EnemyCombat`, because the things that break share no root type
(`StaticBody2D`, `AnimatableBody2D`, `Area2D`, `Node2D`). It carries one number
— `strength`, in the same units as `BlastDef.peak_force` — plus how its removal
replicates (locally-built geometry is freed by everyone; a spawner-owned
trampoline or petrified golem only by the authority) and how it comes apart.
Distance is measured to the object's nearest edge, not its centre, so a platform
eight blocks wide is not treated as a dot.

Coming apart is two mechanics, because objects are two kinds of thing.
`Fx.debris` throws copies of the object's texture around — right for something
visibly built from one repeating block, like a platform. `Fx.shards` cuts the
sprite into a grid (from a target piece size, so it adapts to any sprite) and
throws the pieces — right for a single drawing, like a trampoline or a petrified
golem, where copies read as the thing multiplying instead of breaking. Neither
draws or builds a texture: a shard is a `Sprite2D` looking at one `region_rect`
of the texture the object already had.

*Seam:* a *new enemy* = scene (movement script + areas + `Combat` +
`Sync`) + an `EnemyStats` `.tres` + a `SpawnEntry` row in the profile's
spawn table. A *boss* would be the same shape with its own controller; the
host-authoritative simulation and spawner replication already cover it — and
`Blast` is already the way for it to blow anything up. A *new ability* follows
the Strike pattern: cooldown on the player, an `@rpc("call_local")` spawn so the
host gets the hitbox, `"strike"` group + `owner_peer` meta for free enemy
interaction. A *new breakable structure* is a `Destructible` node and a
strength. A *new character* is a different avatar scene with the same
synchronizer contract.

## Input

Three layers, deliberately separate:

- **Gameplay** actions (`move_*`, `jump`, `dash_down`, `air_dash`, `attack`,
  `attack_alt`, `shockwave`, `toggle_flight`) — bound to *physical* keycodes: WASD is
  where your fingers are on any layout.
- **UI** actions (`pause`, `restart`, `music_toggle`, `debug_toggle`,
  `upgrade_1..5`) — bound to *logical* keycodes: a key advertised on screen
  as "R" must be the key that types R.
- **Spectating** (`spectate_toggle`, `spectate_zoom_in/out`) and `revive` —
  physical, like the gameplay actions they sit next to. `revive` and
  `spectate_zoom_in` share E on purpose: you can only be doing one of the two,
  because reviving needs an avatar and spectating means not having one.
- **`UIInputHandler`** (`scripts/ui_input.gd`) — a node in World.tscn with
  `process_mode = ALWAYS`, so R and ESC keep working while the tree is
  paused. It consumes the event *before* dispatch, because `restart` frees
  the handler mid-call. It drives World's public API only.

**Every player-facing action has a pad binding beside its keys** — added to the
same actions, never as a second set of them, so nothing in the game asks which
device an input came from. `test/gamepad_test.gd` fails on an action somebody
needs that a pad cannot do, and on a keyboard binding that went missing on the
way. Keyboard-only are the debug and operator keys (`toggle_flight`,
`debug_toggle`, `admin_panel`), `music_toggle`, which has a settings row, and
`upgrade_4`/`upgrade_5`, whose cards a pad reaches by focus and A. The layout
itself is in [CONTENT.md](CONTENT.md#the-gamepad); `project.godot` `[input]` is
where it lives. Stick dead zones are per action there and are the only
thresholds anywhere: walking is 0.3, the dive is 0.7 — it shares the stick's
down direction with `move_down`, so a stick drifting down while she runs must
not throw her into a dive — and aiming is 0.4.

- **Walking is whole steps.** `player.gd` takes the sign of the move axis, so
  a half-tilted stick is full speed and not half. Every gap in the pit is
  measured against the full run-up (`tools/world_balance.gd` says so level by
  level), and keys only ever gave ±1 or 0 anyway.
- **The railgun aims from the right stick**, through four `aim_*` actions so
  the dead zone is `project.godot`'s. `Railgun.aim_input()` is the only thing
  that changed: the cursor with a mouse, the stick with a pad, and a stick at
  rest is "nowhere new" rather than "straight right", because letting go must
  not swing the barrel round. What crosses the wire is unchanged — `aiming` and
  `aim_angle`, the same float either way — so the protocol did not move for it.
  Drawn on a pad with the stick at rest, the gun points the way she faces
  rather than the way it last pointed, or it would spin her round on the spot.
- **The `ui_*` actions are written out in `project.godot`**, pad buttons
  included: the d-pad for the four directions, A to accept, B to back out. Once
  an action is in the file, the file is the whole of it, and `gamepad_test`
  requires accept and cancel to be on the pad. The left stick is not on them:
  menus are walked with the d-pad.

**`InputDevice`** (`DeviceTracker`) answers one question — is the pad the device
in use? — from the last MEANINGFUL input: a stick counts only past the dead zone
of some action in the InputMap (the same zones the game plays by, so there is
no second threshold to disagree with), a mouse only past a few pixels of
movement, so a drifting stick on the desk or a nudged mouse does not flip every
key cap in the game. Pulling the pad out while it is in charge hands back to the
keyboard. While the pad is in charge it hides the pointer, because a cursor —
or Uzi's crosshair — parked mid-screen is noise to somebody aiming with a
stick. It is an autoload because it has to hear input in every scene and while
the tree is paused; callers go through its statics (`pad_active()`, `watch()`),
so a `-s` script, which has no autoloads, still compiles and simply hears
"keyboard".

**`KeyNames`** (`src/ui/key_names.gd`) answers for that device. `of_action`,
`first` and `hint` take a `Device` (`ACTIVE` by default), so an action bound to
both a key and a pad button names the button while the pad is in use, and an
action with no pad binding names its key anyway — a debug key is still true and
a blank cap is not. On the keyboard `hint` prefers a mouse button to a key
(the strike is "LMB", not the "Z" listed first), and `together` folds four
directions of one stick into "LS". Pad buttons are named by position in the
Xbox spelling, because SDL maps every pad onto that layout. Anything that prints
a binding — a controls row, an upgrade card, a HUD chip, the spectator's line,
the main menu's help — reads it here and redraws on `InputDevice.changed`; a
hint typed into a scene is wrong the day a pad is plugged in.

*Seam:* a new action is one entry in `[input]` with its key AND its pad binding,
and every hint that names it follows the device for free. A new kind of aiming
input is one more branch in `Railgun.aim_input()`. Rebinding by the player
would write the same InputMap these all read.

## Spectating

**`SpectatorCam`** (`src/core/spectator_cam.gd`, a node in World.tscn) drives
World's existing `Camera2D` rather than owning one, so screen shake, the 2D
audio listener and `Fx.listener_position` still come from the same node they
always did — a spectator hears the pit from where they are looking. Two modes,
one key apart: follow a chosen climber, or fly free. Both zoom out, which is the
point once the pit is eight levels deep.

Two ways in, and neither is a mode the game is in: a peer that picked nothing in
the lobby simply never gets an avatar, and a peer whose avatar is down has one
lying on a platform. Both are the same code path — `World.player` is null or
`is_downed`, so the camera has nothing to sit on.

Nothing about it replicates. Where somebody's camera is pointing is their own
business, and a spectator changes nothing about the run.

## Atmosphere

Everything about the pit that is there to be looked at and not stood on is one
node in `World.tscn`: **`Atmosphere`** (`scenes/fx/Atmosphere.tscn`,
`src/fx/atmosphere.gd`). World tells it two things — "here is the world I built,
dress it" and "the eye is this far up" — and a dedicated server calls `strip()`
and never thinks about it again. Nothing in the simulation reads any of it.

- **`Backdrop`** — three `Parallax2D` layers over tileable textures from
  `assets/backdrop/`, so there is no scrolling arithmetic anywhere: the engine
  does it. Standalone by design; the main menu instances the same scene behind
  its buttons with an `auto_scroll`.
- **Darkness and lamps** — a `CanvasModulate` whose colour is a `WorldTheme`
  gradient sampled by ascent, and a `PointLight2D` on every avatar and on the
  few things that are lit from inside (bomb, trampoline, acid, oil).
- **Glow** — `rendering/viewport/hdr_2d` plus a `WorldEnvironment`, tuned so
  only pixels drawn past white bloom. `assets/shaders/emissive.gdshader` pushes
  the pixels near a key colour past white — a visor, a pair of eyes — and
  leaves the rest of the sprite alone; one shared material per key colour.
- **`Surface`** — the sky, the moon and the rim over the mouth of the shaft.
- **Dressing** — shade along the walls, chains under some platforms. Its
  randomness is its own `RandomNumberGenerator`; the global stream belongs to
  `WorldGenerator` and the spawner, and the geometry fingerprint did not move.

HDR has one consequence for tooling: a viewport image is LINEAR light, so a
capture saved as it comes is a dark, crushed version of the frame.
`tools/lib/capture.gd` converts it the way the final blit does, and every
capture tool goes through it.

The camera's look-ahead lives in `World._update_camera`: falling fast, and
above all diving, it leads downward so the landing is on screen, and it returns
to exactly `CAMERA_BASE_OFFSET` — `tools/look_check.tscn fall` measures both.

*Seam:* a *second world* brings its own moods by bringing its own `WorldTheme`.
A new thing that should glow gets one of the `glow_*.tres` materials, or a
modulate above 1.

## UI

All layout is authored: `scenes/ui/`, `scenes/MainMenu.tscn`,
`scenes/Lobby.tscn`, with one shared `Theme` (`assets/ui/pit_theme.tres`), which
is also the project-wide theme so world-space text gets it too. Scripts only
feed data in (`src/ui/*.gd`). `tools/ui_check.tscn` screenshots every surface
for eyeballing.

**The kit is drawn, and its generators are the source.** The font
(`tools/art/build_pixel_font.py` → a BMFont), the nine-patch frames and the
icons (`build_ui_kit.py`) are ASCII bitmaps in those scripts. The font's native
size is 8 and it scales by whole numbers only, so every font size in a scene is
a multiple of 8. Label variations (`Title`, `Heading`, `Hint`, `Danger`,
`KeyLabel`) and panel variations (`Plaque`, `KeyCap`, `HazardFrame`, …) carry
the roles, rather than per-node overrides.

**The HUD** (`HUD.tscn`, `hud.gd`) is four corners and nothing that asks which
climber is being played. A chip (`AbilityChip.tscn`) is built per upgrade taken
from that upgrade's own `icon` and `key_hint`, and asks the avatar
`cooldown_left(effect)` every frame — the avatar's own answer, not a second
clock. Hearts are `Heart.tscn`, the banner is `LevelBanner.tscn`; how long
anything stays on screen is a clip in a scene.

**Panels that open over a screen** — settings, controls — extend `MenuPanel`
and are instanced into both the main menu and the pause overlay, for the reason
`CharacterSelect` is: the same question in both places. A settings row
(`OptionRow`) is a window onto one `Settings` property, both ways, and one
script serves three scenes: `OptionSlider`, `OptionToggle`, and `OptionChoice`
— an `OptionButton` over a few named values, which is what the language row
needed. Which kind a row is, is which scene it was instanced from. A focused row
lights its title (the theme's `FocusTitle` variation), because a slider's only
focus cue in Godot is a brighter grabber, too little to find on a screen full of
them. A controls row (`ControlRow`) reads its bindings off the InputMap through
`KeyNames`, for the device in use, so the list is a report of the bindings and
not a second copy of them.

**`FeedbackPanel`** (`scenes/ui/FeedbackPanel.tscn`, main menu only) is which
build this is and the three things a player needs to report that it broke: a
prefilled issue, the folder the log is in, and the build facts on the
clipboard. The report is built by static functions that only format what they
are given, so `test/feedback_test.gd` checks exactly what would be sent without
sending it, and nothing opens a browser or a file manager under a harness. It
carries what a developer needs to reproduce a rendering or platform bug —
build, OS, adapter, driver, renderer, language — and nothing about the person:
never a path (a home directory has the account name in it), never a user or
machine name, and `scrub()` takes them out again if a driver string ever held
one. Every address the game points a player at is a constant in
**`ProjectLinks`** (`src/ui/project_links.gd`), so a repository that moves is one
edit. **`UpdatePanel`** (`scenes/ui/UpdatePanel.tscn`) is the updater's one line
on the main menu and the connect screen; it turns `UpdateClient`'s states into
words and holds no judgement of its own — see [The updater](#the-updater).

**`ConsentPanel`** (`scenes/ui/ConsentPanel.tscn`, `src/ui/consent_panel.gd`,
main menu only) asks once whether finished runs may be reported, and opens by
itself only in a build that could ever send one, while the answer is still
`unasked` and no other panel is open (`should_ask`). What it says is written
from `RunReport` field by field and has to stay true of it. The two answers are
the same size and the same style, and `first_focus` is DON'T SHARE, so a player
mashing accept through a screen they did not read has sent nothing. Leaving it
any other way — back, escape, the pad's B — goes through `close()`, which
writes `no` before the panel goes. A change of mind is the SHARE RUN REPORTS row
in settings: an `OptionToggle` whose `on_value`/`off_value` (`yes`/`no`) let a
switch drive a setting that is a word, and which shows `unasked` as off,
because an unanswered question has to look like the no it means. See
[Run reports](#run-reports).

**The end screen** is filled from a `RunSummary` — named fields rather than a
paragraph — and still serves both outcomes from one scene. `World.tscn`
overrides its `Title` and `SubTitle` by path, so those two stay where they are.

**Between scenes** the Router plays a fade IN from black (`scenes/ui/Fade.tscn`)
after the new scene is in the tree. Never a fade out: that would have to hold
the swap back, and the swap is what every probe times itself against.

Two surfaces build their children rather than authoring a fixed set, because the
count is not fixed: the upgrade menu instances one `UpgradeButton.tscn` per
remaining upgrade, and the character select one `CharacterStand.tscn` per roster
entry. That is still "author it in a scene" — what the rule forbids is
`Button.new()` plus a hand-built `StyleBoxFlat`, not instancing a scene.

`CharacterSelect.tscn` is a panel, not a scene of its own, instanced into both
the main menu and the lobby: it is the same question in both places and the
answer goes to the same place.

`MultiplayerMenu.tscn` is the one door out of the main menu, and it instances one
`ServerRow.tscn` per server found. Each row carries three verification badges
authored into the scene, one visible at a time — three pills a designer can open
and restyle, rather than a colour computed in GDScript and a `StyleBoxFlat` built
in a function, which is what §2 of CLAUDE.md is about.

### Focus: every menu without a mouse

Somebody holding only a pad has exactly one way of knowing where they are on a
screen — the focus frame — so the rules are about never losing it, and they are
written once, in **`UIFocus`** (`src/ui/ui_focus.gd`), as static answers about a
tree rather than a node every screen would have to carry:

- **A direction pressed while nothing holds the focus puts it somewhere**
  (`recover`) instead of doing nothing. A mouse click on empty space releases
  the focus, and that used to be a dead end for the pad.
- **A list rebuilt under the focus puts it back** on the same row, or the
  nearest one left (`remember` / `restore`). The server browser and the admin
  panel redraw themselves on a timer, and every redraw used to throw the frame
  away. The `ScrollContainer`s those lists live in have `follow_focus` on, so a
  row the pad walks onto below the fold scrolls into view.
- **An open panel confines the focus** (`confine`), and closing it hands the
  focus back to whatever opened it (`hand_back`). Navigation searches the whole
  viewport by geometry, so one press too many used to walk out of the settings
  and onto the main menu behind the dim, where the frame cannot be seen.
  `confine` uses the engine's own switch, `focus_behavior_recursive`, on every
  branch beside the panel and its ancestors, with a count on each so two
  overlapping panels each give back only what they took.

**`MenuPanel` owns this for every panel that extends it**: `open()` gives the
focus to `initial_focus()` (the `first_focus` export, or an override when the
answer is only known at runtime, as in the character select), the screen
beneath is confined while the panel is visible, and `close()` hands back. A
screen that grabs the focus itself on `closed` still wins — the hand-back only
fills a vacuum — but none has to, so a panel opened from somewhere new cannot
leave a pad pointing at nothing.

**Accept is a shortcut only while nothing holds the focus.** The main menu
treats accept as START and the connect screen as CONNECT, and a `Button`
reacts to accept *without consuming it*, so the same press also reaches the
screen's `_unhandled_input`. With the focus on SETTINGS that started a run
under the panel opening. Each screen with such a shortcut checks
`UIFocus.owner_of(self) == null` first. Back on the main menu goes to QUIT the
first time and leaves only from there, because B is the button a thumb rests
on.

**Geometry picks the neighbour, and sometimes picks wrong.** The engine's
directional search goes by position and size, so a control that spans much of
the screen — the seed field under the main menu's buttons, the chat line under
the server lobby — can win a search it should not, or leave a small control in
a corner unreachable. Where that happens the scene authors the neighbour
(`focus_neighbor_*`): the seed field and the FEEDBACK button point at each
other, and so do the lobby's DISCONNECT and its chat line.

`test/focus_test.gd` is the gate: on every surface the focus starts on
something visible, every control can be reached from there with the four
directions alone — walked with `find_valid_focus_neighbor`, the search the
viewport itself runs, so a control the walk cannot reach is one a pad cannot
reach — and closing a panel hands the focus back.

### Translation

The game is in English and Russian, with gettext: `assets/i18n/*.ru.po`, one
file per area (`ui`, `online`, `input`, `extras`, `update`) so translators do
not edit the same file, with the glossary at the top of `ui.ru.po` that the
others follow. **The msgid is the English exactly as shown**, which is why
there is no English file: the source is the English, and a missing translation
falls back to readable text rather than to a key. `Settings.language` is `auto`,
`en` or `ru`; `auto` is Russian on a Russian OS and English everywhere else
(`Settings.locale_for`), because English is the one answer never missing a
string. Changing it is `TranslationServer.set_locale` and nothing more: Godot
sends every node `NOTIFICATION_TRANSLATION_CHANGED`, and the three rules below
are what make that enough.

1. **Plain text translates itself.** A label, button or `.tres` string authored
   in English is looked up by the engine, and looked up again when the language
   changes. Nothing calls `tr()` on it.
2. **Formatted text is `tr()`, and built again.** A string with a value in it
   is `tr("BEST SCORE  %d") % n`; it was put together in the old language, so
   the screen that formats it rebuilds it on `NOTIFICATION_TRANSLATION_CHANGED`.
3. **A node that shows DATA has auto-translation off** (`auto_translate_mode`
   disabled in the scene): a climber's name, a seed, a record, a chat line, a
   room title. Otherwise a player called BACK gets translated.

`locale/test.editor="en"` in `project.godot` makes every run of the dev binary
English, whatever the OS says; this machine's OS is Russian and the suites
assert English text, so a test that wants Russian sets the locale itself and
puts it back. An exported build starts in the OS language and then follows the
setting. **`test/i18n_test.gd` is the gate**: every PO file parses, no
translation is empty, every printf placeholder survives in order (a dropped
`%d` is a runtime error the moment it is formatted), no msgid is translated two
ways by two files (Godot answers with whichever it asks first), a language
change reaches code-formatted text, and every piece of text authored into an
offline scene or the data those screens show either has a translation or is
marked not to have one — which is what stops the next new button shipping in
English only. Whether a translation *fits* is a question for eyes:
`tools/i18n_check.tscn` is `ui_check`'s tour in another language.

What a server says is translated on the client, from codes (`NetText`, above).
What an operator wrote — a MOTD, a ban reason, a server's name — is somebody's
words and is shown as written. Logs, the console and the bug report's labels
stay English, because their reader is whoever triages them.

*Seam:* a new screen is authored in English and gets its Russian in the PO file
of its area; `i18n_test` names every string it forgot. A third language is one
more set of `.po` files in `locale/translations` and one more value in
`Settings.LANGUAGES` and on the language row. A new menu that rebuilds a list
calls `UIFocus.remember` before and `restore` after; a new panel extends
`MenuPanel` and gets focus, confinement and hand-back for nothing.

## Presentation rules

- Cosmetics are local. Shake, particles, popups, ghosts and sound never
  replicate as state; networked machines fire them from replicated events.
- **Feedback from an event fades with distance from the local avatar.** Kills,
  blasts and shockwaves all fire on every machine, so their shake and flash go
  through `Fx.shake_from` / `Fx.loudness_at`; their sound goes through
  `Audio.play_at`. Without that, a session is every player's camera jumping for
  everybody else's fights on the far side of the pit.
- **A sound that belongs to one avatar plays on one machine.** Jump, land,
  hurt, crush, strike, shockwave, stomp and bounce are fired by the owning
  machine only — not inside the `call_local` RPC that spawns the attack, and not
  by whichever machine happened to resolve the contact.
- `Engine.time_scale` is never written (enforced by a convention gate).
- Shared timing reads the physics tick (fixed 120 Hz), never a wall-clock
  or float accumulator. `MovingPlatform` is a pure function of
  ticks-since-ready.
- Pause is owned in two principled places only: World's run state machine
  (during a run, solo) and the Router (every transition lands unpaused).
  In a session the tree never pauses.
