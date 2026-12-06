# Content

What is in the game, what it means, and where its numbers live. Nothing gets
added to the inventory below without somebody being answerable for it: either
the owner asked, or it went in under the authority he handed over on
9 November 2026 and is listed as such (see CLAUDE.md §1, and
[The November update](#the-november-update) and
[Stage 0 of the roadmap](#stage-0-of-the-roadmap--delivery-december-2026) at
the bottom of this file). Fixing and removing is always in scope.

## Theme

The game is a fan work inspired by ***Murder Drones*** (GLITCH), episode 5.
Open source, non-commercial, unaffiliated.

- **The Pit** is a trash pit where broken worker drones are dumped.
- **The player is Cyn** — her mansion-era look — climbing out after
  activating the **Absolute Solver**. Depth 16000 is the bottom; 0 is the
  surface. The victory line ("It's solver time") is hers.
- **Tessa** is the second climber: one heart, a shorter jump than Cyn's, and
  the second jump already hers. She fights with a blade rather than a fist.
- **Uzi** is the third: three hearts, nothing in her hands, and a railgun on
  her back that she has to earn. She is in every build — the first server build
  was made without her because she was a single drawing, and she is not any
  more.
- **Falling golems are broken drone heads** tumbling into the pit as you
  climb past them.
- **Bombs are heads that were still live when they were dumped** — a cracked
  shell with the core showing through. The pit throws away things that were
  never switched off.
- The other enemies are drones or pit-creatures of looser canon; their
  long-term place in the project is undecided.

Sprite sources live in `assets/sprites/src/*.aseprite`; exported PNGs in
`assets/sprites/`.

## Inventory

| Kind | Entries |
| :--- | :--- |
| Characters | Cyn, Tessa, Uzi |
| Enemies | Golem, Slime, Pursuer, Bat, Spitter |
| Cyn's upgrades | Double Jump, Sideways Strike, Shockwave, +1 Max HP, Air Dash |
| Tessa's upgrades | Sword Slash, Pistol, Triple Jump, Air Dash |
| Uzi's upgrades | Railgun, Double Jump, +1 Max HP, Air Dash |
| Built-in ability | Dash down |
| Objects | Trampoline (left by a killed slime), Bomb (falls past you), Oil canister (sometimes left by a kill) |
| Platforms | Static, Moving (horizontal / vertical) — both breakable |
| Set pieces | Diamond, Bridge, Lattice, Chimney, Stair, Stones, Hourglass, Switchback, Eaves, Ladders, Chasm, Gallery — twelve, one per level from level 2 |
| Worlds | 1 (the pit), 8 levels × 2000 depth, each with a name |
| Bosses | none |
| Modes | Solo, Co-op, Race — plus watching, in a session |

### The eight levels

The pit doubled in depth without the difficulty curve changing shape. Every ramp
in `WorldProfile` is a lerp over *ascent progress*, not over depth, so eight
levels sample the same curve the four-level pit had, at twice the resolution —
the endpoints deliberately did **not** move. `tools/world_balance.gd` measures
it: over 40 seeds the mean climb between two things you can stand on runs 81 px
at the floor to 359 px at the surface, against a standing jump of 281 px for Cyn
and 431 px for Tessa on her second. The pit has always expected you to make
some of the staircase yourself out of golems and slimes; that has not changed
either.

Two numbers did move, and both for the same reason — they are counted in
*spawns* rather than in depth, so leaving them alone would have put the whole
back half of a twice-as-long climb at the maximum rate:

- `spawn_interval_step` halved to 0.025, so the spawn rate ramps over twice as
  many enemies.
- Pursuers, bats and spitters now carry a small non-zero weight at the very
  bottom. Their weights ramp with progress, so without it the first *two* levels
  would have been nothing but golems and slimes. With it, level 1 of the eight
  has the same mix level 1 of the four did.

### The climbers

| | Cyn | Tessa | Uzi |
| :--- | :--- | :--- | :--- |
| Hearts | 5 | **1** | 3 |
| Jump | 100% | 92% of Cyn's | 100% |
| Jumps to start | 1 | 2 | 1 |
| Attack | fist, 0.35 s, 96×96 | blade, 0.23 s, 80×96, top to bottom | **none** — reserved |
| Second button | — | **pistol**: a bullet straight out to the side, 2 s cooldown | **railgun**: taken out and put away, aimed by mouse or right stick |
| Unlocks | Double Jump · Sideways Strike · Shockwave · +1 Max HP | Sword Slash · Pistol · Triple Jump | Railgun · Double Jump · +1 Max HP |

Everything in that table is a field on a `CharacterDef` in `data/characters/`.
Nothing in the game branches on *which* character it is steering, which is the
whole point: a third climber is a `SpriteFrames`, a `.tres` and a row in
`data/characters/roster.tres`.

Tessa is deliberately the harsher read of the same pit: one mistake ends her
run, and she has no heal to buy her way out of it. What she gets for it is
reach — the second jump from the first metre, a third one later, and a swing
that is over in two thirds the time Cyn's takes.

Cyn's fist is one drawing that **spins** while it grows out of nothing and
shrinks back into it — an `AnimationPlayer` clip on `Strike.tscn`, not a frame
sequence — and its hitbox is deliberately larger than the drawing. Tessa's blade
is five drawn crescents sweeping from above her head down past her feet.

**The pistol** is her only ranged thing and the only reason a second attack
button exists. The bullet is spawned on every machine by the same kind of
`call_local` RPC a Strike uses, then flies in a straight line at a fixed speed
from a muzzle position every machine agrees on — so it is in the same place
everywhere without a packet of its own. It joins the `"strike"` group like
everything else that can hurt an enemy, so no enemy scene knows guns exist.

**Uzi** starts with nothing on either button and an ordinary jump — the owner's
answer, on 10 August 2026, to what makes her different: three hearts, standard
jump height, no abilities at all until a milestone. Her left button is
deliberately empty rather than merely unwired, and `attack_scene` on her
`CharacterDef` is reserved for whatever is given to it later.

#### Uzi's railgun

The third climber's one unlock that is a mechanic rather than a number, and the
first weapon in the game that is a **thing she carries** rather than a shot she
throws. `CharacterDef` gained one field for it — `weapon_scene` — and the avatar
asks whatever is in it four questions and never what kind it is:
`wants_attack()`, `locks_facing()`, `pose()` and `setup()`.

- **Out and away.** Right mouse takes it off her back and puts it back, instantly
  and as often as you like. Nothing gates the toggle. While it is out it turns
  about its grip like a pin, following the cursor, and she faces where she is
  aiming rather than where she is running.
- **The shot** is on the left button, once every 3.3 s, and it costs one charge.
  The `enabled` art — the one with the energy visibly loose in the gun — is shown
  for a fifth of a second when it fires and at no other time.
- **The beam bounces five times.** It reflects off walls, platforms and golems in
  either state; it passes through slimes in any state, through every other enemy,
  through bombs and through climbers. Enemies it passes through die, and bombs it
  passes through go off where they stand.
- **It hits Uzi herself, in every mode**, which the owner asked for on purpose:
  firing down a corridor you are standing in is meant to be a decision. In a race
  it hits every other climber too.
- **Her own beam aims at a smaller Uzi.** She carries a second hurt box, half the
  size of the one every other attack in the game aims at and centred on her body,
  and only her own beam is resolved against it — so a shot that goes past her
  shoulder is a miss and a shot through the middle of her is not. It is live for
  `self_harm_seconds` from the trigger and no longer; everything else the beam
  can reach stays in danger for as long as the hitbox is up. Both halves are one
  idea: your own beam costs you a heart at the moment you decide to fire, not for
  as long as it is on the screen.
- **It kicks.** The recoil goes through `Player.shove()`, the same one entry point
  a blast and a rival's hit use, so firing downwards carries a jump further than
  it would go on its own.

Almost none of that is written down as rules. The rule is decided by LAYER:
**anything on `WORLD` is a mirror, anything else is transparent.** Walls, floors
and both platform kinds are on it; slimes, bats, pursuers, spitters and bombs are
on none of it, so they are passed through for free. The killing is done
separately, by a hitbox laid along the beam in the `"strike"` group — which is
why it kills a bat the ray cannot even see.

The **golem** is the one exception, and it needed two fixes that are worth
naming because both were invisible in the code. Its solid `CrushBody` is 54×38
and sits low while the drawing is 64×64, so the top third of a golem had no
collider and a beam aimed at its head went through one that was plainly in the
way — `golem.gd` now claims its own hurt boxes as mirrors with `beam_response()`,
the single override in the game. And a hitbox that stopped exactly at the surface
it bounced off touched none of the areas that set the golem off, so it reflected
and nothing happened; every segment now carries `hit_overshoot` px past its
corner. `src/entities/rail_beam.gd`
is the whole solver and it is a pure function: a held beam whose reflections move
with the cursor is that function called again, which is what it was built for.

**The charge meter is the gun, drawn once.** Six charges, 600 score each — score
*earned*, never spent, so carrying a railgun never costs a place on the board,
and a full gun banks nothing. The widget is one drawing plus a greyscale **order
mask** in which every energy cell's brightness is its place in the fill order,
and one shader uniform from 0 to 1. Six frames would have been the obvious build
and it was rejected for a specific reason: the ult that is planned drains the
meter continuously, and no number of frames is a continuous value. Repainting
`assets/ui/rail_indicator_mask.png` changes the fill order with no code change;
`tools/aseprite/build_rail_mask.lua` generates the first draft.

The order runs **evenly along the length of the gun**, and that is the owner's
call rather than an implementation detail: the whole drawing is one strip, from
the butt of the stock to the muzzle, so a sixth of the scale is a sixth of the
gun wherever it falls. The generator's first draft weighted it by how many energy
pixels each stretch of drawing carried, which is defensible and was wrong in
play — the thin bar on the stock is 26 pixels of 539, so it filled inside the
first five per cent of the scale and then never moved again, and the gauge was
in effect the barrel with an ornament on the end of it.
Above the gun there are **five marks**, one for each boundary between the six
charges, so that how much of the bar one shot is worth can be read off instead of
estimated. They went in as a debugging aid and stayed; `show_ticks` on
`RailGauge` turns them off without touching code, and the scene authors eleven of
them so that a gun of any capacity `RailgunStats` allows is divided correctly.
Their positions are *measured* from the order mask rather than authored, because
repainting that mask is the supported way to change the fill order and a scale
drawn anywhere else would immediately disagree with it.

`tools/gauge_probe.tscn` renders the widget alone at each of the six steps,
counts how much of the strip lit, checks each mark against the lit pixels, and
fails when any of it stops being true.

**Upgrades are a single-use pool.** The menu offers only what that climber has
not taken yet; when one thing is left it is granted without asking, and once
there is nothing left the milestone pays score instead. Cyn has four offers and
four upgrades, so a clean run ends with all of them; Tessa and Uzi have three.

Milestones sit at the top of levels 1, 3, 5 and 7 —
`upgrade_fractions` on the profile.

**Cyn now has five upgrades and four offers**, and that is the point of the
fifth: until the Air Dash went in, a clean run ended with everything, so the
menu was an order of operations rather than a choice. Now one thing is always
left behind. Tessa and Uzi have four for four — their last offer is granted
without asking, exactly as the rule above says.

### Enemies

| Enemy | Behaviour | Killed by | Leaves behind | Score |
| :--- | :--- | :--- | :--- | :--- |
| Golem | falls straight down | any stomp, strike | petrified platform | 100 |
| Slime | falls, drifts sideways | any stomp, strike | trampoline | 100 |
| Pursuer | ground chase, jumps walls/gaps | any stomp, strike | — | 250 |
| Bat | flying homing with sine wobble | any stomp, strike | — | 150 |
| Spitter | stationary, lobs acid | **dash** stomp, strike | — | 150 |

A plain jump on the head kills everything except the **spitter**, which still
demands a dash and punishes a landing without one. That is one field per enemy
(`requires_dash_to_stomp` on its `EnemyStats`) and the full contact matrix is
enforced by `test/enemy_contact_test.gd`. Rivals in a race are the other
exception: standing on a head is legal, and only a dash-stomp hurts them.

A dead enemy leaves the screen. The two exceptions are the point of those
enemies: the golem's corpse *is* the platform, and the slime is replaced by
its trampoline. That is one flag, `frees_on_death` on the Combat component,
turned off in those two scenes.

### The bomb

Not an enemy — there is nothing to kill and no score for surviving it. It is a
hazard you can turn into a tool.

| | Behaviour |
| :--- | :--- |
| Falling | straight down, a shade quicker than the golem and the slime. It falls **through** the level: platforms, walls and floor are not there as far as it is concerned |
| Spawns | rarer than golems or slimes, at most three alive at once |
| Touch it | it goes off **against you** — the worst case in the game, see below |
| Strike / Shockwave | it is **thrown**, spinning, on the line away from where the swing came from, and from then on the first thing it touches sets it off. Aim it |
| A spitter's acid blob | sets it off, from either side of the above |
| The blast | 1 heart off every avatar inside it, every enemy in it dead, and every breakable thing whose strength the wave beats — see below. 50 points to whoever caused it; a bomb that goes off by itself pays nobody |
| The shove | every avatar inside the *push* radius is thrown away from the epicentre along both axes, harder the closer they were. The push reaches further than the damage does on purpose: a bomb going off nearby moves you even when it never got close enough to hurt you |

**How far it is thrown depends on how squarely you caught it.** Every hitbox
states its own reach, so "dead centre" means the same thing for a punch, for a
Shockwave that has grown to 300 px, and for another explosion. A bomb caught
right against you goes roughly twice as far as one clipped by the outer edge of
the same ring — which is the thing worth aiming for. And because the throw
follows the line away from the swing rather than a flat sideways push, where you
hit it decides where it goes: from below it sails up, from above it is driven
into the floor.

### Walking into one

Setting a bomb off with your own body is deliberately the harshest thing that
can happen to you, and it happens only to **you**:

- **two** hearts instead of one,
- thrown roughly two and a half times as far,
- a deeper, louder detonation — a different sound file, played flat, because it
  did not happen somewhere in the pit that you overheard,
- the screen filled by a fireball growing out of the middle of it, and the camera
  at full trauma.

Everyone else in the lobby gets the ordinary blast and watches that player leave
at speed. Nothing about the spectacle travels: the one machine that was hit
knows it was, and an avatar's position is already replicated.

Falling *through* the level is load-bearing, not an oversight. A bomb that
detonated on the first platform it met would quietly demolish the climb above
you before you ever got there; as it is, every hole in the pit is one somebody
made on purpose.

One consequence worth knowing: a blast is thrown by the same hitbox a punch is,
so an explosion **punts** any other falling bomb it engulfs rather than setting
it off. It sails out of the fireball and goes off on whatever it lands on,
credited to whoever started the chain.

### Breaking the pit

Anything with a `Destructible` component can be blown up. The rule is one
comparison: a blast's force falls off with distance from the epicentre, and an
object breaks when that force beats its own **strength**. Damage never
accumulates — a wave too weak to break something leaves no mark, so two near
misses are still two near misses.

| What | Strength | Breaks within |
| :--- | ---: | ---: |
| Static platform | 68 | ~166 px |
| Moving platform | 60 | ~208 px |
| Petrified golem (an activated golem) | 45 | ~286 px |
| Trampoline (an activated slime) | 30 | ~364 px |
| Walls, floor, level dividers | — | never |

The reach column is derived, not configured: it is where the pit's blast
(radius 520, peak force 100, linear falloff) drops to that strength. Tune the
strengths, not the distances.

The shaft is indestructible by *absence* rather than by a number — walls, the
floor and the dividers are assembled by `WorldBuilder` from the theme's
textures and never carry the component. Platforms and movers come from scenes
that do.

**Two ways to come apart**, and which is right depends on what the thing looks
like:

| Look | For | What it does |
| :--- | :--- | :--- |
| `debris` (`BurstPreset`) | objects visibly built from one repeating part — platforms, movers | throws copies of that block around, which is what a row of identical blocks should leave |
| `shards` (`ShardPreset`) | single drawings — trampolines, petrified golems, the bomb itself | cuts the sprite into a grid and throws the pieces |

The split matters: copies of a *drawing* read as the thing multiplying rather
than breaking, which is exactly what a slime looked like doing before. The shard
grid comes from a target piece size rather than fixed rows and columns, so one
preset gives sensible pieces for a 32×16 trampoline and a 39×36 bomb alike, with
a cap so nothing explodes into a hundred nodes.

The bomb uses shards on itself as a stand-in until there are explosion frames to
play — at least the shell is seen to come apart instead of simply vanishing.

### Dashing down

The dive is the one ability nobody has to unlock, and it is the only way to kill
a spitter. While it lasts the avatar carries a second hitbox two art pixels
wider than its body on every side, so a dive that clips a shoulder still counts
— measured, it reaches 57 px from an enemy's centre where the body alone reaches
53. It is on its own collision layer, not the one attacks use, because in a race
a rival's hurt box watches that layer and diving *past* somebody is not a hit on
them.

### The jump button

Two leniencies, both on the avatar's own machine and both invisible until they
are missing:

- **A tap is a hop and a hold is the whole jump.** Letting go on the way up cuts
  what is left of the rise to `JUMP_CUT` of itself. Full height is unchanged —
  281 px for Cyn — so nothing about what the level asks for moved; what is new
  is everything under it, down to about a quarter. Only a jump that came from
  the button is ever cut: a trampoline, a stomp rebound and a knockback go
  exactly as high as they always did.
- **A jump pressed just before landing still happens.** The press is remembered
  for `JumpBufferTimer` (0.12 s) and spent on the frame the feet touch down. In
  the air with a jump still in hand it is honoured at once, as before.

### The burst sideways

The **Air Dash** is the one upgrade all three climbers share, on `SHIFT`.

| | |
| :--- | :--- |
| What it is | a burst the way she is steering — or the way she is facing, when she is not — at 1700 px/s for `AirDashTimer` (0.15 s): about 255 px, four blocks |
| Height | held for as long as it lasts. That is what makes it a way across a gap rather than a faster run |
| How often | **once per time off the ground**, and not again for `AirDashCooldownTimer` (0.7 s). Landing hands it back; so does coming down on an enemy's head, a rival's, or a trampoline — a stomp into a burst into another stomp is a chain, hovering across the pit on bursts alone is not |
| What stops it | a wall, a hit, a blast, a dive (`S` cancels it into the dash-down), a jump |
| What it is not | an attack or a dodge. No hitbox, no invincibility, and a rival in a race is not hurt by it |

It leaves the same afterimages a dive does, in a different colour — warm for the
burst, cold for the dive — because from across the pit one of them is somebody
coming down on you.

### Oil

A destroyed drone sometimes leaves an **oil canister**. It pops out of the
wreck, falls, comes to rest on whatever is under it, and waits twelve seconds —
the last three of them blinking.

| Taker | Gets |
| :--- | :--- |
| a climber with a heart missing | one heart, never past the maximum |
| a climber at full health | 150 score instead |
| Tessa | score, always. She has one heart and no way to buy another — the owner turned a heal down for her by name, and oil does not go round that: she is never missing one |
| a body waiting to be picked up | nothing. It is on no collision layer, so it is not a taker at all |

**How often the pit pays is not the enemy's decision.** `oil_chance` on an
`EnemyStats` says how likely one kill is to be the one that pays — 5% for a
golem or a slime, which mostly become scenery, 20–30% for the three that have to
be fought. But the top of the pit spawns two and a half enemies a second, and a
per-kill chance alone turns a good combo into a stream of hearts. So the room
has a **`DropDirector`** (`Pickups` in `World.tscn`) with the two numbers that
actually bound it: at least `GapTimer.wait_time` (30 s) between canisters, and
never more than `max_alive` (2) lying around. Raise the chance and a kill is
more likely to be the one that pays; the pit is no more generous.

Not an enemy, and nothing knows it is there: it is on no collision layer, so
beams, bombs and blasts ignore it, and it has no `EnemyCombat`.

### Set pieces

Everything the generator makes is rows of random ledges, and sixteen thousand
pixels of that reads as one texture. So each level from the second up now holds
one **set piece** — an arrangement that was drawn rather than rolled. There are
twelve; a climb has seven levels that get one, never the same piece twice
running, so no two runs need show the same seven.

| | Shape | The way up |
| :--- | :--- | :--- |
| Diamond | out to the walls and back in to a single ledge at the top | widen, then funnel |
| Bridge | a floor right across the shaft with one hole in it, and a stone under the hole | the stone, then up through the hole |
| Lattice | a quincunx of three-block ledges | many ways, none of them straight |
| Chimney | two wide shelves a side and a column of stones between them | it weaves |
| Stair | a long staircase from one wall to the other, mirrored half the time | step by step across the shaft |
| Stones | the lattice with two-block stones and wider gaps | as the lattice, with less to land on |
| Hourglass | everything funnels onto one three-block stone in the middle, then fans back out — the opposite of Diamond | in to the middle, out to the sides |
| Switchback | long shelves alternating sides, each with a shelf over it | run the length of each and jump up at the far end |
| Eaves | a fifteen-block roof over the middle | the obvious way up the middle ends under the roof: go out to the lips beyond its edges and climb over |
| Ladders | two narrow columns of stones joined by a bridge halfway up | above the bridge only one of them carries on to the top |
| Chasm | shelves that stop at a four-block void | every way up is a running jump across |
| Gallery | a floor with a trapdoor, under a roof too low to jump in | up through the trapdoor, walk out to either end, climb onto the roof |

The last six are Stage 0's content; the first six are November's.

A set piece is **data**. `StructureDef.layout` is the drawing itself — one
character per block, `#` solid, top row first — so a thirteenth is a `.tres` in
`data/worlds/structures/` and a row in the profile's list, and repainting one is
editing a string in the inspector. Which one a level gets, how high in the level
it stands and which way round it is are three draws per level, made before the
rows are; rows keep out of its band.

Fairness is a property of the drawing, written down where the drawing is
(`src/defs/structure_def.gd`): the bottom row is reached from random ledges that
could be anywhere, so it is spread across the width; rows are 120–125 px apart,
inside Tessa's first jump; no ledge sits directly over the one you would jump
from, because platforms are solid from below; every bottom ledge has a way to
the top row; and no bottom ledge is much wider than five blocks, because a
climber who comes up under one has to get round its end. **It is no longer a
paragraph somebody has to keep.** `test/world_generation_test.gd` flies every
drawing in the list, both ways round, with every distinct way of jumping on the
roster and nothing unlocked, and fails on any of it — so a piece that cannot be
climbed by all three cannot go in.

What the first six did to the climb, over 40 seeds (`tools/world_balance.gd`):
the mean step between two things you can stand on went from 314 → 252 px on
level 7 and 359 → 263 px on level 8, and from 74 → 110 px on level 2. The pit
became a little sparser where it was dense and got somewhere to stand where it
was nearly empty.

What the second six did, the same way — mean step between footholds, per level:

| Level | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| six pieces | 79 | 109 | 134 | 166 | 181 | 205 | 251 | 263 |
| twelve pieces | 79 | 110 | 134 | 168 | 181 | 193 | 254 | 257 |

Within noise on the low levels and on level 7, and better on levels 6 and 8
(12 and 6 px): the new pieces' rows are 120 px apart, a smaller step than the
random rows they replace that high up.

### What a machine remembers

`Game.records` keeps one book per climber on this machine — best score, the
highest she ever got as a fraction of the climb, runs finished and runs won —
beside the single best score the main menu has always shown. They are separate
on purpose: one is "the best this machine has done", the other is "the best SHE
has done", which is the number worth beating when you pick somebody else. A
save from before records existed still loads.

### Going down, and being picked up

In a **session**, running out of hearts is not the end of you.

| | |
| :--- | :--- |
| The body | falls onto its back — the `died` drawing, laid flat — and lies there. It is off every collision layer — no enemy, trampoline or rival can touch it — and keeps only the world in its mask, so it falls to the nearest floor instead of hanging where the last heart went |
| The sign | appears **over the body**, on the screen of any climber close enough to pick it up and able to afford it. It is local and cosmetic; nothing about it crosses the wire |
| The cost | one heart off the reviver. **You cannot revive on your last heart** — the pick-up would kill you |
| Coming back | one heart, where you fell, with a hop and a moment of invincibility so being revived under an enemy is not instantly being downed again |
| Meanwhile | that machine watches the pit instead (see below) until somebody spends a heart, or until everybody is down and the run ends |

All of that is multiplayer only. **Solo death is unchanged** — it ends the run,
with the same fall, fade and end screen it always had.

### Watching

Available two ways: pick **SPECTATOR** in the lobby instead of a climber and
never get an avatar at all, or be down and waiting for a pick-up.

`TAB` swaps between following a climber and a free camera, `A`/`D` cycle who
you are following, and the mouse wheel or `Q`/`E` zoom out — which is the point,
in a pit eight levels deep. A spectator changes nothing about the run and
nothing about their camera is replicated.

### Other players

In **race** mode the other climbers are solid — you can stand on a head — and
your Strike, Shockwave and dash-stomp all land on them for one heart. In
**co-op** they are neither solid nor hittable: teammates pass through each
other. Solo is unaffected in every respect. Reviving works in every mode,
including a race — spending one of your own hearts on a rival is a decision the
mode does not need to have an opinion about. See
[NETWORKING.md](NETWORKING.md#race-players-against-each-other).

### Getting crushed

Squeezed between two pieces of level geometry costs one heart, pops you clear
and lets you fall through the level for half a second before you become solid
again — and not while you are still inside the squeeze, because that is just
another heart. Rivals are not part of it: a race is fought with attacks, not
by standing on somebody until the ceiling logic notices.

## The gamepad

The whole game plays from a pad, beside the keyboard and mouse rather than
instead of them: the pad buttons are extra bindings on the same actions, in
`project.godot` `[input]`, which is the authority if this table and it ever
disagree. Buttons are named the Xbox way because SDL maps every pad onto that
layout — on a PlayStation pad, A is the cross.

| | Pad | Keyboard and mouse |
| :--- | :--- | :--- |
| Move | left stick, or d-pad | WASD, arrows |
| Jump | A | SPACE, W |
| Dash down | left stick pushed well down, or d-pad down | S, ↓ |
| Attack | X or RT | LMB, Z |
| Second attack — Tessa's pistol, Uzi's railgun out and away | Y or LT | RMB, X |
| Aim the railgun | right stick | the mouse |
| Shockwave | B | C |
| Air dash | RB | SHIFT |
| Pick somebody up | LB | E |
| Pause | START | ESC |
| Restart | BACK | R |
| Upgrade menu | A takes the focused card; X, Y, B take the first three | Z, X, C, V, B, or the focused card |
| Watching | Y swaps follow and free camera; left stick or d-pad switches climber — the stick once per lean, not once per frame; RB / LB zoom | TAB; A / D; E / Q or the wheel |
| Menus | d-pad moves, A chooses, B backs out | arrows, ENTER, ESC |

Y, RB and LB each mean one thing while you climb and another while you watch,
for the reason E always has: you can only be doing one of the two, because
watching means having no avatar to act with.

**Walking on a pad is always full speed.** A half-tilted stick does not walk her
at half pace (`scripts/player.gd` takes the sign of the stick, not its size),
because every gap in the pit is measured against the full run-up: a gentle
thumb would quietly shorten every running jump and make gaps the level was
built to be crossable uncrossable.

**The aim stays where you left it.** Letting go of the right stick does not
swing the railgun round; drawn with the stick at rest, it points the way she is
facing. What goes over the network is the same angle the mouse produces, so
nobody in a session can tell which you are using.

**Every hint follows the device in your hands.** Pick up the pad and the upgrade
cards, the HUD chips, the controls list, the spectator's line and the main
menu's help all name its buttons; touch the mouse or a key and they name those
again. A pad lying on the desk with a drifting stick does not flip them, and
while the pad is in charge the mouse pointer is hidden.

**What only a person holding a real pad can still check.** Nobody has. The
bindings, the device switching, the stick aiming and every menu walked without
a mouse are covered by `test/gamepad_test.gd` and `test/focus_test.gd`, but
whether the layout feels right, whether the dead zones are right on a worn
stick, and whether aiming a bouncing beam with a thumb is any fun are questions
for a hand, not a suite.

## Languages

The game is in **Russian and English**. The LANGUAGE row in settings offers
AUTO, ENGLISH and РУССКИЙ, and changes every screen at once with no restart;
AUTO follows the operating system — Russian on a Russian one, English on
anything else, because English is the one language never missing a string.

The English is in the scenes and resources themselves; the Russian is in
`assets/i18n/*.ru.po`, one file per area (`ui`, `online`, `input`, `extras`,
`update`), each keyed by the English exactly as the game shows it. Level names,
upgrade titles and their one-line descriptions are translated like everything
else. What a dedicated server tells a player arrives as a code and is worded by
the player's own game in the player's language.

**Text an operator wrote is never translated**: a server's message of the day,
its name, a kick or ban reason typed on the console, a room's closing note. It
is somebody's words, not the game's, and is shown exactly as written. Names,
seeds and chat lines are not translated either, and the server's own log and
console stay in English.

## Run reports

The game can send a short report of each run you finish, so the developer can
see where the pit is unfair — which level ends most climbs, what does the
ending, which upgrades get picked and which get passed over. **It sends nothing
unless you said yes.**

**When you are asked.** Once, on the main menu, the first time a released build
starts — never in the middle of a run. SHARE and DON'T SHARE are the same size,
and the highlight starts on DON'T SHARE. Closing the question any other way
(ESC, B, back) counts as no and is remembered; it does not come back. A copy of
the game run from source, a test, a probe and a dedicated server never send
anything and never ask.

**What one report says** — this is the whole of `src/telemetry/run_report.gd`,
which is also exactly what the directory will accept:

| | |
| :--- | :--- |
| Which build | the build number and version name, and the first twelve characters of the content fingerprint — which pit a seed means in that build |
| Which run | the mode (solo, co-op, race), how many climbers it started with, which climber you played, the pit's seed, and whether you were on keyboard or gamepad when it ended |
| How it ended | won, died, lost (still standing when a rival won the race) or left (walked away mid-climb); what took your last heart, if one did; the level you were on and how many there are; how far up you were, from 0 at the floor to 1 at the surface; hearts left and hearts you could have had |
| On the way | score, kills, best combo, how long the run lasted in game ticks (pauses included), every upgrade you took in order, what was on the menu each time you took one, and what hurt you, with how many times each |

The directory adds one thing when it stores a report: the date it arrived, with
no time of day.

**What is not in it.** Your name, your account, your address, anything that
identifies you, your computer or this installation, and any text you could have
typed — every word in a report comes from a short fixed list of letters and
digits, and the directory refuses one that does not. The directory does not
write down the address a report came from. Nothing is kept on your machine
either: a report that cannot be sent is thrown away, not saved for later.

**Changing your answer.** SETTINGS → SHARE RUN REPORTS, at any time, including from
the pause menu; the game reads it at the moment a run ends, so it applies to
the run you are in. RESET TO DEFAULTS turns sharing off if you had said yes, and
does not ask again. Reports already sent cannot be picked out and deleted,
because nothing in them says whose they are — [SERVER.md](SERVER.md#run-reports)
says the same to the people who run a directory.

**What hurt you.** The names a report uses for what took a heart:

| Id | What it means |
| :--- | :--- |
| `golem`, `slime`, `pursuer`, `bat`, `spitter` | that enemy's body, or landing on it in a way it does not allow |
| `spit` | the spitter's acid blob |
| `bomb` | caught in a bomb's blast |
| `bomb_point_blank` | a bomb set off against your own body (two hearts) |
| `crush` | squeezed between two pieces of the level |
| `rival` | another racer's strike, shockwave, shot, beam or dash-stomp |
| `own_beam` | your own railgun beam coming back at you |
| `enemy`, `blast` | an enemy or a blast that could not name itself |

An enemy's id is the name of its stats file in `data/enemies/`, so an enemy
added later names itself the same way. The list lives in
`src/telemetry/hurt_cause.gd`.

## Where the numbers live

Code defines behaviour; `.tres` files define numbers. If you are tuning,
you should be in the inspector, not a script.

| Surface | File(s) |
| :--- | :--- |
| A climber: hearts, jump, starting jumps, attack scene, frames, upgrades | `data/characters/*.tres` (CharacterDef) |
| Which climbers exist and in what order | `data/characters/roster.tres` (CharacterRoster) |
| One upgrade: title, subtitle, effect, icon, the action it is on | `data/upgrades/*.tres` (UpgradeDef) |
| One weapon: dwell, how far out it sits, reach | exports on `Strike.tscn` / `SwordStrike.tscn` |
| World geometry, platform ramps, spawn pacing, milestones, camera | `data/worlds/pit.tres` (WorldProfile) |
| World textures, background gradient | `data/worlds/pit_theme.tres` (WorldTheme) |
| Enemy spawn weights, placement, caps | `data/worlds/spawn/*.tres` (SpawnEntry) |
| Per-enemy combat numbers, and how likely a kill is to leave oil | `data/enemies/*.tres` (EnemyStats) |
| How often the pit may leave oil at all, and how much at once | `GapTimer.wait_time` and `max_alive` on `Pickups` in `World.tscn` |
| An oil canister: how it pops out and falls, how long it waits | exports and the two timers on `scenes/OilCan.tscn` |
| One set piece: the drawing, row spacing, whether it may be mirrored | `data/worlds/structures/*.tres` (StructureDef) |
| Which set pieces exist, the first level that gets one, their clearance | `structures` and `structure_*` on `data/worlds/pit.tres` |
| What each level is called | `level_titles` on `data/worlds/pit_theme.tres` |
| The jump buffer, and the air dash's length and cooldown | `JumpBufferTimer`, `AirDashTimer`, `AirDashCooldownTimer` on `Player.tscn` |
| The bomb: fall speed, throw arc, spin, how much a clipped hit is worth, despawn | `data/enemies/bomb.tres` (BombStats) |
| The blast: radius, peak force, falloff curve, knockback, the point-blank case, score, shake, flash, particle layers | `data/fx/blast.tres` (BlastDef) |
| How tough one object is | `strength` on its `Destructible` node, in its `.tscn` |
| Particle burst shapes | `data/fx/*.tres` (BurstPreset) |
| How a drawing is cut up when it breaks | `data/fx/shards.tres` (ShardPreset) |
| Every sound: stream, volume, pitch range, bus, whether distance applies | `data/audio/sound_bank.tres` (SoundBank) |
| Sprite animations (frame timing) | `data/animations/*_frames.tres` (SpriteFrames) |
| UI look: the font, every frame and control style, the label and panel variations | `assets/ui/pit_theme.tres` (Theme), drawn by `tools/art/build_pixel_font.py` and `build_ui_kit.py` |
| The mood of the pit by height: how dark it is, the air, the backdrop's tint, the lamps, the drifting motes | the `Mood` gradients on `data/worlds/pit_theme.tres` (WorldTheme) |
| Glow: what blooms and how much | `data/fx/pit_environment.tres`; which pixels of a sprite count as lit is the `glow_*.tres` material on that sprite |
| Chains under platforms, the shade along the walls | exports on `Atmosphere` in `World.tscn` |
| How long a level banner and a notification stay; the last-heart pulse | the clips in `LevelBanner.tscn` and `HUD.tscn` |
| The fade between scenes | the `fade_in` clip in `scenes/ui/Fade.tscn` |
| Crush recovery window | `CrushRecoveryTimer.wait_time` on `Player.tscn` |
| Every binding, keyboard, mouse and pad, and each stick's dead zone (walk 0.3, dive 0.7, aim 0.4) | `[input]` in `project.godot` |
| Every string a player reads, in Russian | `assets/i18n/*.ru.po` — the English is the text in the scenes and `.tres` files themselves |
| The languages on offer | `Settings.LANGUAGES` and the `Language` row's `choices` in `scenes/ui/SettingsPanel.tscn` |
| Where the game asks for a newer build, and the key a release must be signed with | `data/update/channel.tres` (UpdateChannel) |
| This build's version and build number | `application/config/version` and `application/config/build` in `project.godot` — stamped by the release script into the copy it exports from, so a checkout is build 0 |
| Every address the game sends a player to (issues, releases) | `src/ui/project_links.gd` (ProjectLinks) |
| What a run report may contain, and each field's limits | `src/telemetry/run_report.gd` (RunReport) — code, not data, because it is the schema both ends parse with |
| Whether this player shares run reports | `share_runs` in the player's settings file (`Settings.share_runs`: `unasked`, `yes`, `no`), set by `ConsentPanel` and the SHARE RUN REPORTS row |
| Whether a directory takes run reports, how many per address per minute, the disk ceiling | `runs/accept`, `runs/per_minute`, `runs/max_disk_mb` in the directory's `server.cfg` — see [SERVER.md](SERVER.md#run-reports) |

Player movement constants are still literals in `player.gd` — they are the
game feel, changed rarely and reviewed hard. `JUMP_CUT` and `AIR_DASH_SPEED`
joined them there, for the same reason. So are the two screen-shake
numbers in `fx.gd`. The updater's few numbers — how many failed starts roll a
build back, how many frames prove it started, how long a download may stall —
are constants and variables in `src/update/`, because they are safety limits,
not tuning. Everything else is data.

## Audio

19 CC0 sound effects (Kenney packs) and one ambience loop (OpenGameArt,
JaggedStone). Full provenance: `assets/audio/CREDITS.md`. Ids and tuning:
`data/audio/sound_bank.tres`. Buses: `Master / SFX / Music / UI`.

Sound splits two ways, and the split is about *whose* sound it is:

- **World sounds** — an enemy dying, a golem setting, a bomb going off, a
  platform coming apart. Played on every machine from one replicated event,
  through an `AudioStreamPlayer2D` at the place it happened, so they fade with
  distance. The listener is each machine's own camera on its own avatar, which
  is why distance works in multiplayer with nothing about volume on the wire.
- **Avatar sounds** — your jump, your landing, your hurt, your punch, your
  stomp, your bounce. Flat, and played *only* on the machine steering that
  avatar. A lobby does not hear everybody else's footsteps.

## Sprites still to draw

A slot is filled the moment its file exists and
`tools/build_sprite_frames.gd` is re-run, with no code change. The generator has
two ways of reserving: an animation that nothing plays is left empty, and one
that something *does* play falls back to a frame that exists, because an empty
clip draws nothing at all.

Several sounds are stand-ins rather than slots: the pistol borrows the punch's
`strike` sample, and the railgun borrows `shockwave` to fire, `upgrade` and
`ui_click` to come out and go away, and `bomb_hit` where the beam lands — because
a gunshot is an audio file to source rather than something to invent. All four
are `StringName`s on `data/weapons/railgun.tres`, so replacing them is four words
in a `.tres` and no code at all.

| Slot | Files | What it is |
| :--- | :--- | :--- |
| `bomb_frames.tres` → `explode` | `bomb_explode_1..3.png` | a drawn explosion. Until it exists the blast is carried by particles and by shards of the bomb's own shell, and `Explosion.tscn` keeps the sprite hidden; once it exists the sprite is scaled to the blast radius automatically |
| `uzi_frames.tres` → everything but `uzi_standing_1`, drawn by hand | `uzi_running_1..3`, `uzi_jumping_1`, `uzi_falling_1`, `uzi_attacking_1`, `uzi_aiming_1`, `uzi_shooting_1..2`, `uzi_died`, `uzi_standing_2` | Uzi still has one drawing of the owner's. Every other file now exists as a generated stand-in: `tools/art/build_uzi_frames.py` derives each from `uzi_standing_1.png` — her body swayed or sunk a pixel, her legs and arms repainted in her own colours, her eyes changed — so she breathes, runs, jumps, falls, aims and takes the recoil instead of sliding about as a still. No slot is empty and no clip falls back any more. They are placeholders for his own drawings: overwriting a file and re-importing is the entire job, and `build_uzi_frames.py` must not be run after that, because it would put the stand-in back |
| `rail_indicator_mask.png` → hand-painted | — | the fill ORDER is generated left-to-right by `tools/aseprite/build_rail_mask.lua`. Repainting it in Aseprite is how the order changes — light the receiver before the barrel, or group the cells into six blocks that each light as one |
| `rail_indicator` → a drawn empty state | — | an unlit cell is currently its own pixel pushed down to a dead green. Drawing what an empty slot actually looks like and putting it in the shader's `drained_tex` needs no code change; the switch is `use_drained_tex` |

The bomb's `falling` animation is complete: three frames at half a second each,
the core lighting up as it comes down.

## What the dedicated server added, and what it did not

Added on the owner's instruction on **6 August 2026**: server software for the
game, with moderation and administration, rooms with different modes, control
over players, a domain, accounts and a protection scheme. He delegated the design
in the same message ("планирование за тобой", "тут планирование за тобой") and
asked explicitly for the game itself to be fixed wherever it got in the way.

**The inventory above is unchanged.** No enemy, ability, character, world,
structure or mechanic went in with it. What did go in is two player-facing
things that are not game content but are visible, and they are listed here so
that nobody has to guess later whether they were asked for:

| | What | Why it is there |
| :--- | :--- | :--- |
| **Chat** | a line of text, to the room you are in or to the whole server | moderation without it is a set of verbs with nothing to apply them to — you cannot mute somebody who cannot speak. Rate-limited, length-capped, word-filtered, and `moderation/chat` turns all of it off |
| **An administration panel** | in the game, on `F8`, for whoever the server gave the right to | he asked for the settings to be in the server's interface in the game. Its buttons build the same command lines the console takes, so there is no second implementation of moderation |

Neither appears in a solo game, and neither exists without a server: the panel
refuses to open, and there is nobody to chat to.

Three things about the *game* changed, all of them fixing something that was
already wrong and only became visible once a second room existed — a blast's
hitbox hanging off the cosmetics root, tree-wide group queries answering with
another room's pit, and run state being a global that a second run cleared. They
are in CLAUDE.md §7 with the rest of the fixed bugs.

The server's own tuning surface is **not** in `data/`. It is `server.cfg`, an INI
the server writes itself, because it is edited by an operator on a headless
machine with no Godot on it — see `src/server/setting_def.gd` for why that is a
deliberate departure from "numbers live in a `.tres`" and not an oversight.

## The November update

Everything in this section went in between 9 and 26 November 2026 under the
delegation recorded in CLAUDE.md §1 — the owner handed over content decisions
and asked for every aspect of the game to be improved. It is collected here so
that nobody later has to work out from a diff what was meant.

**What you play.** Each has its own section above.

| | In one line |
| :--- | :--- |
| Air Dash | a fifth kind of upgrade, in every pool — so Cyn's menu is a choice, not an order |
| The jump button | a press just before landing is honoured; letting go cuts the rise |
| Oil canisters | a kill sometimes pays a heart, or score at full health; the room bounds how often |
| Set pieces | one drawn arrangement of platforms per level from the second up |
| Level names | each of the eight has one, on a banner as you cross into it |
| Records | best score, highest ascent, runs and wins — per climber, per machine |
| A seed box | type a number or a word on the main menu and climb that pit again |

**What you see.** None of it is simulation: a dedicated server strips it, and
none of it is in the build fingerprint except the lamp and glow material on the
entity scenes themselves.

- **A pit behind the pit.** Three parallax layers — a far wall of heaped drones,
  girders and cables crossing the shaft, chains by the walls — cut by
  `tools/art/build_backdrop.py` out of the game's own sprites, so the backdrop
  is in the same hand as everything standing in front of it. Its air changes
  with the climb: red at the floor, purple, cold blue, pale at the top.
- **Dark, and lit from inside.** The gameplay layer is darkened by height and
  every climber carries a lamp, so teammates are moving lights. Visors, eyes,
  bomb cores, acid and the railgun's beam are drawn past white and bloom; the
  rest of each sprite does not. The rule it was tuned under: at every depth,
  with the lamp 600 px away, every threat is still plainly there —
  `tools/look_check.tscn lineup` is that check.
- **The surface is somewhere.** The last level opens onto a night sky, a moon
  and the rim of the pit, with light coming down the shaft.
- **The camera looks where you are going.** Falling fast, and above all diving,
  it leads downward so the landing is on screen; it comes back to rest exactly.

**What you read.**

- **An original pixel font**, Latin and Cyrillic, drawn in
  `tools/art/build_pixel_font.py` — nothing downloaded. Sizes are multiples of
  8 because it scales by whole numbers only.
- **The HUD** answers one question per corner: hearts, score and the chain with
  the time left on it; the level and its name; a bar of the climb marked where
  the upgrades are and, in a session, where everybody else is; and a chip per
  ability with its key and a shade that sweeps off as it recharges. The edges
  pulse on the last heart — not for Tessa, for whom it is the only one.
- **Upgrade cards** carry the drawing, one line on what it does and the button
  it will be on.
- **The main menu** has the pit behind it, a logo, the picked climber on her
  plinth with her record, and three panels: character, **settings** (four
  volumes, music, full screen, screen shake, flashes, FPS — applied and saved
  as they move) and **controls**, which is read off the InputMap and so cannot
  go stale the way the old legend did.
- **Pause** reaches settings and controls without abandoning the climb, and
  names the pit's seed. **The end screen** is a card rather than a paragraph:
  the five numbers, how far up against the best ever, the record, the seed.

**Uzi moves.** Eleven stand-in frames derived from the one drawing the owner
made — see "Sprites still to draw".

**What was looked at and left alone**, because he had ruled on it: Tessa's
single heart and no heal, the spitter demanding a dash, `Engine.time_scale`.

## Stage 0 of the roadmap — delivery (December 2026)

The first stage of the two-year roadmap the owner approved on 7 December 2026
([ROADMAP.md](ROADMAP.md) §7, «Этап 0»). Its goal is that an update reaches a
player by itself, and that the game can be played from a pad, in Russian or
English. It went in under the delegation of 9 November, like the November
update.

**The six set pieces are the only game content in it.** Everything else is how
the game reaches a player and how a player uses it: no enemy, ability,
character, world, boss or mechanic went in, and the inventory above changed in
one row.

| | In one line |
| :--- | :--- |
| Self-update | a released build finds a newer one, asks, fetches it, verifies it against a key it shipped with, and comes up as it on the next start — rolled back if it does not start. Off until the owner makes the signing key |
| Gamepad | every action, the railgun aimed by the right stick, hints that name the buttons of the device in your hands — see [The gamepad](#the-gamepad) |
| Languages | Russian and English, switchable in settings, AUTO following the OS — see [Languages](#languages) |
| Server messages as codes | a refusal, notice, kick or system line arrives as a code the player's own game words in its own language (protocol 5); what an operator typed is shown as written |
| Every menu without a mouse | a focus frame that is never lost, panels that keep it inside them and give it back, lists that keep it across a redraw |
| The feedback panel | the build, a prefilled bug report, the log folder and the build facts on the clipboard — and nothing about the person |
| Run reports | the owner's decision of 7 December 2026 («Включай»): for a player who says yes, a released build tells the directory how each run went — what ended it and what each upgrade menu offered — so the stage 1 gate can be measured. Asked once, both answers the same size, the focus on the one that declines — see [Run reports](#run-reports) |
| The release script and CI | `tools/release.sh` makes every artifact from a clean copy of a commit; the full suite runs on every push (`.github/workflows/tests.yml`). See [RELEASE.md](RELEASE.md) |
| Six set pieces | Hourglass, Switchback, Eaves, Ladders, Chasm, Gallery — twelve in all, each proved climbable by a test that flies it |

**A debt closed.** A dash-stomp on a rival's head in a race went nowhere on a
dedicated server — clients there are connected to nobody but the server, so
the attacker bounced and the rival lost nothing. The server now passes it on,
after checking it came from a member of the room, about another, in a race, and
that its own picture has the one roughly on top of the other.
[NETWORKING.md](NETWORKING.md#what-the-server-passes-on-between-clients) has
the rules and why each is there.

**What is left, and whose it is.** The signing key, which only the owner
should make; the store page, whose
text is in `docs/STORE_PAGE.md`; Cyn's record spoiled by probe runs; the oil and
the last-heart pulse, never played by hand; and a real pad, which nobody has
held. ROADMAP.md §7 keeps that list.

## Deliberate history

Bugs fixed on the owner's instruction that must not be "restored", plus the
mechanics removed on purpose (kill hitstop; `Engine.time_scale` is banned)
are listed in CLAUDE.md §4 and §7 — read them before "improving" anything
back in.
