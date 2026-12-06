# Networking

Plain ENet (UDP) over an open port. Two ways to play together:

- **Peer-to-peer** — one player hosts, the rest join by address. No accounts, no
  relays. The host forwards one UDP port (default **24565**).
- **A dedicated server** — a build of this project with its presentation turned
  off, hosting several rooms at once on one port, with accounts, moderation and
  administration. Operating it is [SERVER.md](SERVER.md); how it fits the model
  below is [the section at the end](#a-dedicated-server-several-rooms-one-socket).

Everything in this document applies to both unless it says otherwise. The
authority model is the same one in each: the machine steering an avatar
simulates it, and the **sim authority** — solo, the peer-to-peer host, or the
dedicated server — simulates the world.

**Single-player never opens a socket.** `Net.active` is false until the
lobby calls `Net.host()` or `Net.join()`; every networked code path in the
game is gated on it. With no session, the game is bit-for-bit the solo game
— which is why every solo probe and test runs with networking inert.

## Session flow

1. Host: **MULTIPLAYER → HOST** (opens the port, up to 8 players).
2. Clients: enter address + port → **JOIN**. The lobby lists everyone, and
   what each of them will be.
3. Everyone picks a **climber**, or **SPECTATOR** instead. Each peer speaks
   only for itself (`Net.announce_choice`), and everyone re-announces whenever
   somebody arrives, so a late joiner learns the whole picture without the host
   keeping a master copy.
4. Host picks **CO-OP** or **RACE** and starts. `Net.start_session()` locks
   the roster and broadcasts `(mode, seed, peers, picks)`; every machine sets
   its local peer id, starts a run for the peers that picked a climber, and
   enters the world through `Router.start_run(seed)`. The picks travel *with*
   the roster rather than being asked for afterwards, because every machine has
   to build the same avatars in the same order before the first frame.
5. The host can **restart** at any point — `R`, the pause menu, or the end
   screen. `Net.restart_session()` rolls a fresh seed and goes back through
   `start_session()`, so a restart is not a special case: the roster is
   re-locked from whoever is still connected and every machine enters the new
   run exactly the way it entered the first one. Clients cannot restart a
   shared run; their buttons say so.
6. There is **no join-in-progress** and no host migration. A client that
   drops is removed everywhere; if the host drops, clients return to the
   menu. Anyone can leave for the main menu at any time, from the pause
   overlay or the end screen.

The world itself never travels: every machine rebuilds identical geometry
from the shared seed (the same determinism the fingerprint harness
enforces). What travels is avatar state, spawn/despawn of host-simulated
entities, and events.

## Authority model — "one-peer mirror"

Each avatar is simulated by the machine of the player steering it and
mirrored to everyone else. Everything about the *world* is simulated by the
host and mirrored to clients. `Net.is_sim_authority()` answers "does the
world simulation run here" — true solo and on the host.

### Element by element: client-side vs server-side

| Element | Simulated on | Replicated by |
| :--- | :--- | :--- |
| Avatar movement, input, physics | **client** (owning machine) | `MultiplayerSynchronizer` on Player.tscn: position, velocity, facing, dash, flight, health, animation |
| Avatar health & damage | **client** (the victim's machine decides its own damage) | health synced; invincibility window absorbs duplicate resolutions |
| Avatar death, solo | **client** (owner) | one `@rpc` runs the death visuals on every machine |
| Avatar death, session | **client** (owner) | `_go_down` on every machine: the body drops off every collision layer, keeps WORLD in its mask so it falls to a floor, and stays. `is_downed` is replicated |
| The revive sign over a body | **local, always** | nothing crosses the wire — each machine asks whether ITS climber is close enough and can afford it |
| Whether a revive happened | **server** decides | the presser asks the host; the host judges from replicated state and asks the two owning machines. Health is never written by anyone else |
| Standing up, and the heart it cost | **client** (each owner) | `remote_revive` / `remote_pay_revive` from the host, then `call_local` from the owner so every machine sees it |
| Everybody down | **server** | `_end_session_wiped` — the run is over when nobody is left to pick anyone up |
| Which climber each peer is | **server** locks it | `session_characters`, broadcast in the same packet as the roster and the seed |
| Where a spectator is looking | **local, always** | never replicated; a spectator changes nothing about the run |
| Strike / Shockwave | **client** initiates | `@rpc("call_local")` spawns the scene on *every* machine — the host needs the hitbox, the rest the visual; strikes snap themselves to their owner |
| Enemy AI & movement | **server** (host) | per-enemy `MultiplayerSynchronizer` (position + minimal visual state) |
| Enemy spawning | **server** | `MultiplayerSpawner` on `World/Enemies` |
| Enemy kills (strike & stomp resolution) | **server** | one `@rpc` marks the death on every machine (so golems petrify into local platforms everywhere); the spawner mirrors frees |
| Stomp rebound on a client's avatar | **server** detects | `remote_stomp` RPC to the avatar's owner |
| Mistimed-stomp punishment | **server** detects | `remote_hurt` RPC to the avatar's owner |
| Projectiles | **server** (motion, lifetime, free) | spawner + synchronizer; each machine hurts only its own avatar on overlap |
| The air dash | **client** (owner) | it is movement, so it is in the position stream already; `air_dashing` rides the synchronizer only so a puppet leaves the same afterimages |
| Whether a kill leaves oil | **server** rolls | the room's `DropDirector`; a `MultiplayerSpawner` on `World/Pickups` mirrors the canister and its position |
| Who took a canister | **server** sees the touch | `_taken_everywhere` puffs it on every machine; the server frees it and the spawner mirrors that |
| What the canister was worth | **client** (the taker) | `remote_oil` to the avatar's owner, which adds the heart — or, at full health, asks the server for score like any other client score request |
| Trampolines (from slimes) | **server** spawns | `MultiplayerSpawner` on `World/Trampolines`; the bounce launch and its sound belong to the machine steering the player who landed — every machine still sees the pad flex |
| Bombs: fall, being thrown, flight | **server** | spawner + synchronizer (position, rotation, thrown flag) |
| Whether a bomb goes off | **server** decides (it is the machine that can see every avatar) | one `@rpc("call_local")` carrying the epicentre, the destroyed list and who is credited |
| What a blast destroys | **server** decides | the *names* of the pieces travel; every machine breaks exactly those. Never recomputed per peer — see below |
| Blast damage to an avatar | **client** (the victim) | nothing crosses the wire: the event says where it went off and each machine measures its own avatar |
| Being thrown by a blast | **client** (the victim) | same event, same rule — the shove is applied where the velocity lives |
| A bomb set off by a body | **server** names the peer in the event | that one machine takes two hearts, a much bigger shove, a flat deep boom and a screen-filling fireball. Everyone else plays the ordinary blast; the spectacle needs no packet of its own because the avatar's position is already replicated |
| Enemies caught in a blast | **server** | the blast's hitbox is in the `"strike"` group, so it resolves down the existing kill path |
| Score, kills, combo | **server** | kill events broadcast the resulting numbers; client score requests route through the host |
| Upgrade milestones, zone crossings | **server** detects | RPC to the earning peer opens *its* menu / notification |
| Upgrade choice & ability flags | **client** (owner machine) | abilities affect only the owner's simulation; attacks replicate as above |
| Victory / race outcome | **server** | `_end_session(winner)` RPC; +2000 surface bonus lands host-side first |
| Restarting a shared run | **server** decides | `Net.restart_session()` → `_begin_run(mode, new seed, roster)` on every machine |
| Which run an avatar is reporting from | **client** (owner) | `run_seed` on Player, replicated ALWAYS alongside `position`; the host awards nothing to an avatar whose seed is not this run's |
| Player-vs-player collision (race) | **client** (each machine's own physics) | nothing crosses the wire — rivals are already synced bodies, and each machine adds the PLAYER bit to its own avatar's mask |
| Player-vs-player damage (race) | **client** (the victim) | the victim's HurtBox sees the rival's already-replicated attack hitbox locally |
| A dash-stomp on a rival (race) | **client** (the attacker sees the landing; the victim takes the heart) | `remote_hurt` through `NetSession.to_owner`: straight to the victim peer-to-peer, through the server on a dedicated one, which checks it before passing it on |
| What a server tells a player | **server** chooses the code | `{code, args, text}`; the client words it in its own language — see [below](#what-a-server-says-is-a-code-not-a-sentence) |
| World geometry | deterministic everywhere | never transported — rebuilt from the seed |
| Moving platforms | deterministic everywhere | pure function of ticks-since-ready at 120 Hz |
| Cosmetics (shake, particles, popups, sounds) | **local, always** | fired from replicated events, never replicated as state |
| Pause | **local** | in a session the tree never pauses; the overlay shows and the local avatar stops listening |

### Rules this stands on

- **Determinism**: world generation draw order is a contract
  (`world_generator.gd`); physics is fixed at 120 Hz; shared timing reads
  the physics tick, never wall-clock.
- **Cosmetics are local** — a machine's juice is its own business; only
  events cross the wire.
- **Host owns consequences, victims own pain**: kills, score and endings
  are the host's call; damage to an avatar is applied only by the machine
  that steers it, so lag never makes someone else's overlap test hurt you.
- **A new run is a new run.** An avatar's node path is the same in every run,
  so after a restart the previous run's position packets still land on the
  fresh puppet. Every avatar therefore states which run it is reporting from,
  in the same packet as its position, and the host awards and ends nothing
  without checking (`World._reports_this_run()`). Putting the run id in the
  same packet rather than in a separate handshake is deliberate: a stale
  position then arrives *labelled* stale, and no ordering has to be assumed
  between the reliable and unreliable channels.
- **The host decides that a revive happened; the two machines involved do it.**
  Health belongs to the machine steering the avatar, so the host cannot simply
  write it — but two climbers reaching the same body on the same frame must not
  both be charged for one pick-up. So the presser asks the host, the host judges
  from replicated state (both alive-or-not, the reviver above one heart, the two
  within range plus slack for lag) and then asks each owner to do its own half.
  `is_downed` clears on the body's own machine and takes a few frames to come
  back, so the host also latches the decision until it sees that avatar standing
  — without it the window between deciding and hearing about it is wide enough
  for a second request to pay a second heart.
- **One predicate per mode difference.** `Net.is_versus()` — a live session
  in RACE mode — is the only thing that decides whether players are solid to
  each other and whether their attacks land. Nothing else in the game tests
  the mode, and it is false in co-op and false solo, so single-player physics
  is untouched.
- **Destruction is decided once and named, not recomputed.** Everything else
  about the world is a pure function of the seed, so it is tempting to let each
  peer work out for itself what a blast broke. It does not hold: a moving
  platform's live position is a function of how many physics ticks *that*
  machine has run, so a mover at the edge of a wave breaks on one screen and
  survives on another — and a platform that exists for one player and not
  another is a desync you climb into. The host therefore sends the *names* of
  the casualties. `WorldBuilder` names every piece after its place in the plan
  precisely so that a name means the same node on every machine, and
  `test/destruction_test.gd` pins that every name a blast emits resolves back to
  a `Destructible`.
- **A sound that belongs to one avatar plays on one machine.** Your jump, your
  landing, your punch, your stomp, your bounce. This is a real rule, not a
  detail: strike and shockwave sounds used to sit *inside* the `call_local` RPC
  that spawns the attack, so every punch anyone threw played in every lobby, and
  the stomp sound played wherever the contact was resolved, which meant the host
  heard every client's boots. Things that happen at a *place* in the pit — an
  enemy dying, a golem setting, a bomb, a platform coming apart — do play
  everywhere, positionally, and fade with distance.

## Race: players against each other

In a race the other climbers are obstacles and targets. In co-op they are
neither: teammates pass through each other and cannot do each other harm.

- **Solid.** Each machine turns on the PLAYER bit in its own avatar's
  collision mask. A remote avatar is a synced body, so standing on a rival's
  head needs no new replication at all.
- **Strike and Shockwave.** Attacks already spawn on every machine. Each
  avatar carries a `HurtBox` that monitors PLAYER_ATTACK hitboxes — but only
  on the machine that steers it, and only in a race. It ignores hitboxes
  whose `owner_peer` is its own. So the victim, and nobody else, decides that
  it was hit.
- **Dash-stomp.** Coming down on a rival while dashing reads the collision
  from `move_and_slide`, applies the rebound locally, and sends `remote_hurt`
  to the victim's machine through `NetSession.to_owner`. Peer-to-peer that is a
  plain `rpc_id` to the victim. On a dedicated server it cannot be — clients
  there are connected to the server and to nobody else, and
  `network/relay_between_clients` stays off — so the attacker addresses the
  server, and the server passes it on behind `NetSession.relay_to_owner`: the
  mirror image of `broadcast` + `from_owner`, with one addressee. The victim
  receives it from peer 1, takes the heart on its own machine and plays its own
  hurt. Until this existed the request went nowhere on a server: the attacker
  bounced and the rival lost nothing. `tools/run_roommate_probe.sh` runs a race
  on a real server and requires the heart to arrive over the wire on the
  victim's machine.
- **Trust.** `remote_hurt` accepts the host for world hazards, and in a race
  any peer, because a rival's stomp is resolved on the rival's machine. Peers
  in a session are trusted — the same assumption that already lets a client
  tell the host where it moved. This game is played with people you gave your
  address to.
  A dedicated server is the exception, because it relays for strangers and
  must not become a way to take hearts from anyone in any room. It forwards a
  stomp only from a client of the room, about another member of the same room,
  in a race, from a climber who is up onto one who is up, at most once per
  sender per half second (`NetSession.RELAY_MIN_GAP_TICKS`), and only when its
  own picture of the two avatars has the attacker roughly on top of the victim
  (`STOMP_RELAY_*` in `scripts/player.gd`: generous, because both pictures are a few packets
  old and a dash covers 30 px a tick). That last check is a tripwire in the
  spirit of the movement guard — it stops a client claiming hits across the pit,
  not a close call, which stays the attacker's to judge like every other race
  contact. A refusal is announced on `NetSession.relay_refused` for the server
  to log.

## Known limitations (accepted, documented)

- Remote stomp resolution reads synced position/velocity, so a laggy
  client's stomps land with the host's view of the world.
- Moving platforms count ticks from their own scene entry, so peers can be
  offset by the few ticks between their world builds (constant, no drift).
  Perfect alignment would need a session tick broadcast — the seam exists
  in `MovingPlatform` (a pure function of tick).
- A bomb going off is the host's call, so a client walking into one detonates it
  with the host's view of where that client was — the same trade as remote stomp
  resolution above.
- A race hit is judged on the victim's machine from the attacker's synced
  position, so on a bad connection the attacker can see a hit the victim
  never takes. The alternative — the attacker deciding — puts someone else's
  lag on your health bar, which is the trade this whole model refuses.
  The dash-stomp is the one exception, and knowingly: it is read off the
  attacker's own `move_and_slide` collision, which only the attacker's machine
  has, so the attacker decides and the victim's machine only applies it.
- On a dedicated server that stomp is passed on only if the server's picture
  has the attacker roughly on top of the victim. Both pictures are a few
  packets old, so the window is wide (`STOMP_RELAY_*`), but a stomp from a
  client whose position the server has not heard for a long while can still be
  refused — the attacker bounces, the rival keeps the heart, and the server
  logs why. A stomp that never arrives is a cheaper mistake than a server
  that passes on a hit from across the pit.
- Restarting a session logs one `ERR_UNAUTHORIZED … on_despawn_receive` on
  each client. Every machine drops the old world at once, and the host's
  spawners announce the enemies they lose on the way out; those packets land
  on a peer that has already discarded the same world. It is a report about a
  node nobody has any more — harmless, and not worth guessing frame counts to
  suppress. (Detaching or freeing the spawners first does not help: Godot
  tracks each spawned node individually, and freeing the spawner only trades
  this line for a null-spawner one.)

## A dedicated server: several rooms, one socket

The model above does not change. What changes is that there is more than one of
it at a time, and two things had to become explicit for that to work.

**`Net` is a machine; a `NetSession` is a room.** `Net` answers "am I connected,
am I the server, who am I talking to" — a fact about this process. A
`NetSession` answers "who is in this run, in which mode, at which room id". A
player's machine has one of each and they used to be one object; a server has one
socket and several runs. Nothing under `src/server/` may read `Net.mode`,
`Net.session_peers` or `Net.is_versus()`, because those describe whichever room
wrote last — a convention gate enforces it, and every one of them has a per-room
answer on the world's own session.

**Every message is addressed.** `node.rpc(...)` reaches every peer the socket
knows about, which on a server is three other rooms as well, on a node path they
do not have. Gameplay uses `NetSession.of(node).broadcast(...)`, which sends to
that room's members and nobody else. Also gated.

### How the rooms stay apart

Two halves, and both were measured before they were relied on.

1. **Node paths.** A room's world is `/root/World<id>` — on the server and on
   every client in that room, derived from the room id by a pure function so that
   both sides agree without a handshake. Room 0 is solo play and a peer-to-peer
   host: one unnamed room, and the plain `World` the game has always used, so
   nothing about the existing addressing moved.
2. **Visibility.** Every `MultiplayerSynchronizer` in a room gets
   `public_visibility = false` plus an explicit yes per member, applied **before**
   the node enters the tree — so the spawn packet itself is already addressed
   rather than being sent and retracted a frame later.

The second half rests on a property Godot's documentation states and does not
demonstrate: that synchronizer visibility gates the `MultiplayerSpawner`'s SPAWN
packet and not merely the sync stream. It was checked with three real processes
over a real socket before any of the server was written, and
`tools/run_server_probe.sh` re-checks it on every test run.

### The thing that bit, and will bite again

Every room's pit is built in the **same coordinate space**, starting at the same
origin. So a tree-wide group query — "the nearest player", "the destructibles
within the blast", "the trampoline container" — answers with things in other
rooms, standing at the same height in a pit these players cannot see. With one
room it is indistinguishable from correct.

`NetSession.avatars_of(node)` and `NetSession.in_world(node, group)` are the
scoped answers. Both fall back to the plain group when there is no world above,
which is solo play and every unit suite.

### What the server is authority for

Exactly what the peer-to-peer host was, per room, plus the things a host was
never responsible for: who may connect at all, who may do what, and which room
anybody is in. Avatar movement is still **client-authoritative** —
`protection/movement_guard` is a tripwire on it and deliberately not a wall, for
the reason set out in [SERVER.md](SERVER.md#what-the-movement-guard-is-not).

### What the server passes on between clients

Clients on a dedicated server are connected to the server and to nobody else,
and `network/relay_between_clients` stays off, so that nothing a stranger sends
reaches another player without this server having received and judged it.
Peer-to-peer none of this exists: every client is connected to the host and the
engine relays for it. Everything that has to go from one player's machine to
another's therefore goes through the server explicitly, in three shapes:

| From → to | How | Examples |
| :--- | :--- | :--- |
| owner → everyone else in the room | the avatar's second synchronizer, `Echo`, owned by peer 1 | position, animation, health |
| owner → everyone else in the room | `broadcast` from the owner; the RPC is `any_peer` behind `NetSession.from_owner`, which forwards it | strike, shot, shockwave, going down, standing up, paying for a revive |
| one client → another's owner | `NetSession.to_owner` from the sender; the RPC is guarded by `NetSession.relay_to_owner`, which forwards it | a dash-stomp on a rival (`remote_hurt`) |

The first two carry what an owner says about its own avatar, so the only check
they need is that it came from the owner. The third is different in kind: it is
somebody telling a climber they were hurt. So `relay_to_owner` refuses — and
`NetSession.relay_refusal` says why, as a pure function the suites can ask
without a socket — anything not from a client of the room, anything for
somebody outside it, anything from the owner about itself, and more than one
message of a kind per sender per `RELAY_MIN_GAP_TICKS`. The method adds what
only it knows through a `vet` callable; for the stomp that is
`Player._believe_rival_stomp` (a race, both climbers up, the attacker on top of
the victim in the server's own picture). A refusal is emitted on
`NetSession.relay_refused`; `RoomManager` writes it to the server log at debug
level and does nothing else, because the check is a tripwire and what to do
about a pattern is an operator's decision ([SERVER.md](SERVER.md#the-relay-line-in-the-log)).

`relays_here()` is what makes the server the relay: a machine with room id not
0, peer id 1, and not a member of its own room. A peer-to-peer host is a member
of its room, and a client relays for nobody — a client handed somebody else's
message has simply received something that was not for it, and says nothing.

### Finding a server in the first place

Two paths, neither of which is game traffic and neither of which any of the
above depends on.

**A directory** — an HTTP service (`--directory`, `src/directory/`) that servers
POST a description to and clients GET a list from. It is the only thing that can
say a server is *verified*: a key it issued signs the announce, the signature
covers the name and address, and a server's own claim to a badge is discarded
before it is ever stored. It speaks HTTP rather than ENet on purpose — the
readers are `HTTPRequest`, curl, and an nginx doing TLS in front.

**A shout on the local network** — the browser broadcasts one UDP packet to
24568–24570 and every `LanBeacon` that hears it answers with one packet. Request
and response, never a periodic broadcast: an idle server should be silent, and a
client not looking at the browser should not be listening. The address of a LAN
answer comes from the packet and never from its contents.

Both feed `ServerFinder`, which merges them with what the player has saved. Rows
are merged on the server's own instance id and not on its address, because a
machine answers a local probe down every interface it has — three answers about
one server, which without this is three rows.

None of it is in the content fingerprint below: a client that cannot find a
server has a worse day than one that can, not a different pit.

### The build fingerprint

A client and a server state their build in the first packet either sends, and a
mismatch is refused before it can become a desync. This is the single most
important operational rule the server adds and it has its own section in
[SERVER.md](SERVER.md#the-rule-the-server-moves-with-the-game).

## What a server says is a code, not a sentence

Protocol 5. Everything a dedicated server tells a player — why a connection was
refused, a notice, why they were kicked, a system line in chat — used to be a
finished English sentence the client printed. That cannot be translated: the
server does not know what language each player reads, and must not be the
place that decides. So the wire carries a message:

```
{"code": "room_full", "args": {}, "text": "THAT ROOM IS FULL"}
```

and the client words `code` + `args` with a template from its own catalogue,
through `NetText.words()` (`src/net/net_text.gd`). `text` is the server's
English: what the server logs, and the fallback for a code this build has never
heard of, which is what a newer server sends.

Where it travels:

| Message | Shape |
| :--- | :--- |
| a refusal in the handshake | `MSG_DENY` gained `code` and `args`, and kept `reason` as the English — under the name it always had, so a client one protocol older still reads why it was turned away, which for a protocol mismatch is the one sentence it most needs |
| a notice, a kick | `Hub.server_notice` / `Hub.server_kicked` take the message where they took a String. They are untyped on purpose: what arrives is checked by `NetText`, and a malformed one is shown as its fallback rather than being an engine error about a call nobody can see. The `notice` and `kicked` signals emit it already worded, so nothing listening has to know codes exist |
| a system line in chat | the entry carries `code` and `args` beside `text`, so a line is worded in each reader's language — including when the room's backlog replays it later |
| the client's own status line | never sent; `NetText.local()` words it with the same catalogue (`link_*`, `connection_failed`, `host_left`) |

Peer-to-peer there is nothing to send: a host never refuses anybody in words,
and the two things a client can be told — the host left, the connection failed
— are worded on the client by `NetText.local()`.

`NetProtocol.incompatibility()` returns a message, not a String. Its `args` are
always from the CLIENT's chair, whichever side made the check, because a client
is the only thing that words them; its English is from the checker's chair,
because that is what the checker's log should say. After a refusal,
`ServerLink.deny_code` and `deny_args` hold the code and its checked arguments
(`&""` for a code this build does not know), set before `state_changed` fires, so
that the updater can branch on `protocol_mismatch` and `client_older` — "would
updating THIS game fix it" — rather than on a sentence.

### Everything off the wire is hostile

A server is a machine the player chose to trust with a game and nothing else, so
`words()` assumes the message was built to hurt:

- a template is looked up only by a code this build knows, never taken off the
  wire, so a server cannot make a client format a string it chose. A key with a
  dot in it (`protocol_mismatch.client_older`) is a wording OF a code, chosen by
  `_template_key` from the code's own arguments; a server naming one directly
  gets the fallback;
- every argument must be exactly what `ARGS` declares for the code — every key
  present, nothing extra, each of its kind. Text is stripped of control
  characters and capped at `MAX_ARG_LENGTH`, numbers must be finite and sane, a
  role must be one of `Permissions.ROLES`, a date must be a plausible one. One
  wrong argument refuses the whole message, because a server sending arguments a
  code does not have is not one of ours;
- substitution is one pass (`_fill`), so an argument that spells `{server}`
  stays literally that instead of pulling another argument into itself.
  `String.format()` rescans what it inserted and was rejected for that;
- anything that fails is shown as the English `text`, cleaned and capped at
  `MAX_TEXT_LENGTH`, or as a fixed sentence when there is not even that. A plain
  String — what a protocol-4 server sends — is shown as one, not called
  unexpected.

### What is not translated

Text an operator wrote is somebody's words, not the game's, and travels as a
`TEXT` argument shown exactly as written: a kick, ban, warn or shutdown reason
typed on the console, a room's closing note, the server's name, `server/contact`.
The MOTD never was a message and is shown as it stands. The one exception is the
server's own stand-in for an empty reason (`NetText.NO_REASON`), which is filler
rather than anything a person typed and is worded in the reader's language.

The server's log and its console stay English. `NetText.english()` is how
server code gets a line out of a message.

### Adding a code

1. Add the English template to `NetText.TEMPLATES`. If the code takes
   arguments, declare each one and its kind in `NetText.ARGS`; a code missing
   from `ARGS` takes none. If it needs more than one wording, add a dotted
   variant key and teach `_template_key` how to choose it.
2. Add the template as a msgid to `assets/i18n/online.ru.po`, with its Russian
   and exactly the same `{placeholders}`.
3. Send it with `NetText.make(&"code", args)` on the server, or word it with
   `NetText.local(&"code", args)` for something the client says to itself.
   Never hand-build the dictionary: `make()` asserts the code exists.

`test/net_text_test.gd` holds you to all three: every code has a template and a
Russian translation with matching placeholders, and every
`NetText.make(&"…")` / `NetText.local(&"…")` in `src/` and `scripts/` names a code
in the catalogue — a typo there is an assert in a debug build and a silent
fallback in an exported one.

A new code needs no `NetProtocol.VERSION` bump — an older client shows its
English. Changing the arguments of an existing code is different: an older
client refuses them and silently falls back to English, so give it a new code
instead. Either way `net_text.gd` is in `src/net`, inside the content
fingerprint, so a new code means redeploying the server; a corrected
translation in the PO file does not.

## Verifying

```bash
bash tools/run_net_probe.sh        # part of tools/run_tests.sh
bash tools/run_server_probe.sh     # ditto
bash tools/run_roommate_probe.sh   # ditto
bash tools/run_directory_probe.sh  # ditto
```

The first of them boots a real headless host and client over a localhost socket and asserts:
identical world hash from the shared seed, both avatars present with the
right authorities on both machines, host-spawned enemies mirrored to the
client, a host-credited kill visible in the client's run mirror, and a host
restart landing both machines in the same *new* world with both avatars, in
`PLAYING` with nothing on offer — without anybody rejoining. The client climbs
past the first upgrade milestone *before* the restart on purpose: that is the
progress a restart must not carry over.

The two peers deliberately pick **different climbers** — the host is Cyn, the
client Tessa — and both machines have to end up with one of each, carrying that
character's hearts. If the picks ever stopped travelling with the roster, every
machine would fall back to the default and the probe would report two Cyns.

It then starts a **race** and checks the part a single instance can never
check, because one machine always agrees with itself: both machines report
`is_versus()`, each avatar is solid to rivals, each machine watches its own
hurt box and not the rival's, and the client walking up and striking the host
takes a heart off the host's avatar **on the host's machine**.

Then the client runs itself out of hearts. Its body has to still be there, on
both machines; the host walks over, pays, and the client has to stand back up on
one heart with exactly one heart gone from the host. Three machines' worth of
opinion about one event — the one that goes down, the one that decides, the one
that pays — which is precisely why it cannot be checked anywhere else.

Finally it blows something up. The host aims a real bomb at one named platform
and sets it off; the **client**, which decided nothing, has to lose exactly that
platform and keep a control platform three radii away. The bomb is held still
while the spawn packet travels — a live one falls 600 px a second, and the first
version of this stage moved the epicentre a quarter of a blast below its target
and reported that destruction does not replicate.

`tools/run_server_probe.sh` is the three-process one: a real dedicated server and
two clients that end up in DIFFERENT rooms of it. It is the only harness that can
check room isolation, because one process always agrees with itself. It asserts
registering and the first account becoming the owner, two rooms running at once
with each client holding exactly one world — its own, named after its own room,
carrying only its own avatar — two different pits, enemies mirrored into each
room separately, chat that does not carry between rooms, the admin path over the
game socket, the refusals an ordinary player gets, and no replication errors in
either client log.

`tools/run_roommate_probe.sh` is the other half: a dedicated server and two
clients in the SAME room — which the server probe avoids on purpose, and so
cannot see whether two players in one room see each other. It runs twice, each
pass with a fresh server. In the **co-op** pass each client walks and swings and
must see the other do it, and the server drops an oil canister on each, whose
heart has to arrive on that client's own machine. In the **race** pass the host
dash-stomps the mate, and the mate has to lose a heart on its own machine
through the server's relay. Any "cannot see this node" line in any of the three
logs fails either pass: a refused `rpc_id` is an error line and nothing on any
screen, which is how the server once lost the ability to tell an avatar's owner
anything without one check failing.

The race pass counts only a heart lost INSIDE an RPC — `take_damage` running
with a non-zero `get_remote_sender_id()`. Its first version counted any lost
heart, and passed with the relay turned off: an enemy at the bottom of the pit
wandered into the victim and took one locally. Neither the attacker's rebound
(local whether or not anything travelled) nor the victim's puppet on the
attacker's screen (health lives with the owner) can tell the fix from the bug.

`test/net_session_test.gd` pins the mode semantics (co-op = shared victory,
race = one winner, ending stops the simulation) and the relay's rules as a pure
function: only a dedicated server relays, never for strangers or from an owner
about itself, and at most once per sender per message per `RELAY_MIN_GAP_TICKS`.
`test/versus_test.gd` pins what race mode changes and, just as importantly,
what co-op and solo must not notice — and asks `_believe_rival_stomp` directly
what the server will and will not pass on.
`test/protocol_test.gd` pins the refusal messages, from both chairs, and that a
refusal survives the handshake encoding with its English still under `reason`;
`test/net_text_test.gd` pins everything in [the section
above](#what-a-server-says-is-a-code-not-a-sentence).

The probe's world hash folds moving platforms back to the position they were
authored at. Their live position is a function of how many physics ticks that
machine has run since building the world, and two peers never enter a world
on the same tick — hashing the live picture compares clocks, not layouts.
