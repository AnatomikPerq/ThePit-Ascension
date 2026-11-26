class_name DropDirector
extends Node2D
## Decides when the pit hands something back, and holds what it handed.
##
## Authored into World.tscn as `Pickups`, with a MultiplayerSpawner beside it
## mirroring its children — the same arrangement `Trampolines` has. An enemy
## that dies asks the director of ITS room (found through NetSession.in_world,
## never a tree-wide group: every room's pit stands at the same coordinates),
## and the director rolls.
##
## Why a director and not a roll in EnemyCombat: the limit that matters is per
## room, not per enemy. The top of the pit spawns two and a half enemies a
## second, and a per-kill chance alone turns a good combo into a stream of
## hearts. So the chance on the enemy says how LIKELY a kill is to pay, and the
## two numbers here say how OFTEN the pit may pay at all:
##
## - `GapTimer.wait_time` — the least time between two canisters;
## - `max_alive` — how many may be lying around at once.
##
## Both are tuned on this node in World.tscn. With no director above — every
## unit suite that kills an enemy under a bare Node2D — nothing drops, which is
## what keeps those suites deterministic.

const GROUP: StringName = &"drop_director"

## What a kill may leave. One scene today; it is a field so that a second kind
## of pickup is a second field and a second roll, not a rewrite.
@export var oil_scene: PackedScene
@export_range(1, 8) var max_alive: int = 2

@onready var gap_timer: Timer = $GapTimer


## Called by EnemyCombat on the machine simulating the room, once per kill.
func enemy_died(at: Vector2, stats: EnemyStats) -> void:
	if not Net.is_sim_authority() or stats == null or oil_scene == null:
		return
	if stats.oil_chance <= 0.0 or not gap_timer.is_stopped():
		return
	if alive() >= max_alive or randf() >= stats.oil_chance:
		return
	gap_timer.start()
	drop(at)


## Put a canister in the world. Public so a probe or a test can ask for one
## without arranging a lucky roll.
func drop(at: Vector2) -> Node2D:
	var can := oil_scene.instantiate() as Node2D
	# Position before add_child, so the spawn packet carries it; scoped before
	# add_child, so that packet goes to this room and nobody else; a readable
	# name, so the MultiplayerSpawner can mirror it.
	can.position = at - global_position
	NetSession.of(self).scope(can)
	add_child(can, true)
	return can


func alive() -> int:
	var count := 0
	for child in get_children():
		if child != gap_timer and not child.is_queued_for_deletion():
			count += 1
	return count
