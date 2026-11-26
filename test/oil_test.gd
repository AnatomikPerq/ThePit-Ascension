extends GdUnitTestSuite
## Oil canisters: what one is worth, who gets it, and how often the pit pays.
##
##   taker                         gets
##   hurt, with a heart missing    one heart, never more than max
##   at full health                score instead
##   Tessa (one heart, always)     score — she has no heal, on purpose
##   a downed body                 nothing; it is not a taker at all
##
## And the half that keeps a good combo from becoming a stream of hearts: an
## enemy's `oil_chance` only says how likely a kill is to pay. How OFTEN the pit
## pays is the DropDirector's gap and cap, and those hold whatever the chance.
##
## Every case builds its own container and frees it straight afterwards.

const PLAYER_SCENE: PackedScene = preload("res://scenes/Player.tscn")
const OIL_SCENE: PackedScene = preload("res://scenes/OilCan.tscn")
const PLATFORM_SCENE: PackedScene = preload("res://scenes/Platform.tscn")
const PURSUER_SCENE: PackedScene = preload("res://scenes/Pursuer.tscn")
const ROSTER: CharacterRoster = preload("res://data/characters/roster.tres")

var _root: Node2D


func before_test() -> void:
	Game.new_run()
	_root = Node2D.new()
	add_child(_root)
	Fx.effects_root = _root


func after_test() -> void:
	Fx.effects_root = null
	if is_instance_valid(_root):
		_root.free()


func _step(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame


func _avatar(at: Vector2, id: StringName = &"cyn") -> CharacterBody2D:
	var avatar: CharacterBody2D = PLAYER_SCENE.instantiate()
	avatar.character = ROSTER.by_id(id)
	avatar.position = at
	_root.add_child(avatar)
	return avatar


## An avatar that stays exactly where it was put.
func _parked_avatar(at: Vector2, id: StringName = &"cyn") -> CharacterBody2D:
	var slab: StaticBody2D = PLATFORM_SCENE.instantiate()
	slab.position = at + Vector2(0, 32.0 + 16.0)
	_root.add_child(slab)
	return _avatar(at, id)


func _can(at: Vector2) -> CharacterBody2D:
	var can: CharacterBody2D = OIL_SCENE.instantiate()
	can.position = at
	# Straight down, so where it lands is not a roll.
	can.pop_drift = 0.0
	can.pop_speed = 0.0
	_root.add_child(can)
	return can


## The director as World.tscn authors it: the node, its timer, its group.
func _director(max_alive: int = 2) -> DropDirector:
	var director := DropDirector.new()
	var gap := Timer.new()
	gap.name = "GapTimer"
	gap.one_shot = true
	gap.wait_time = 30.0
	director.add_child(gap)
	director.oil_scene = OIL_SCENE
	director.max_alive = max_alive
	director.add_to_group(DropDirector.GROUP)
	_root.add_child(director)
	return director


func _stats(chance: float) -> EnemyStats:
	var stats := EnemyStats.new()
	stats.oil_chance = chance
	return stats


func _gone(node: Variant) -> bool:
	return not is_instance_valid(node) or (node as Node).is_queued_for_deletion()


# ── What it is worth ────────────────────────────────────────────────────────
func test_oil_gives_back_one_heart() -> void:
	var cyn := _avatar(Vector2.ZERO)
	cyn.health = 2
	cyn.take_oil()
	assert_int(cyn.health).is_equal(3)
	assert_int(Game.local_run().score).override_failure_message(
		"a heart is the whole reward when one was missing").is_equal(0)


func test_oil_never_goes_past_max_health_and_pays_score_instead() -> void:
	var cyn := _avatar(Vector2.ZERO)
	cyn.take_oil()
	assert_int(cyn.health).is_equal(cyn.max_health)
	assert_int(Game.local_run().score).is_equal(cyn.OIL_SCORE)


## One heart, and no way to buy another: the owner turned a heal down for her
## by name. Oil is never a heart for Tessa because she is never missing one.
func test_oil_is_only_ever_score_for_tessa() -> void:
	var tessa := _avatar(Vector2.ZERO, &"tessa")
	tessa.take_oil()
	tessa.take_oil()
	assert_int(tessa.health).is_equal(1)
	assert_int(tessa.max_health).is_equal(1)
	assert_int(Game.local_run().score).is_equal(tessa.OIL_SCORE * 2)


# ── Being picked up ─────────────────────────────────────────────────────────
func test_a_canister_is_taken_by_the_climber_standing_in_it() -> void:
	var cyn := _parked_avatar(Vector2.ZERO)
	cyn.health = 1
	var can := _can(Vector2(0, -10))
	# Not at once: it has to be seen to pop out first.
	await _step(4)
	assert_int(cyn.health).override_failure_message(
		"a canister must not be drunk on the frame it appears").is_equal(1)
	await _step(80)
	assert_int(cyn.health).is_equal(2)
	assert_bool(_gone(can)).override_failure_message(
		"a canister that was taken must leave the world").is_true()


func test_a_canister_lands_on_the_level_and_waits() -> void:
	var slab: StaticBody2D = PLATFORM_SCENE.instantiate()
	slab.position = Vector2(0, 200)
	_root.add_child(slab)
	var can := _can(Vector2(0, 0))
	await _step(120)
	assert_bool(_gone(can)).is_false()
	assert_bool(can.is_on_floor()).override_failure_message(
		"a canister falls THROUGH nothing — it rests on the first thing under it").is_true()
	assert_float(can.global_position.y).is_less(200.0)


func test_a_canister_nobody_takes_goes_away() -> void:
	var can: CharacterBody2D = OIL_SCENE.instantiate()
	# The scene says twelve seconds; a test does not have twelve seconds.
	(can.get_node(^"LifeTimer") as Timer).wait_time = 0.2
	_root.add_child(can)
	await _step(60)
	assert_bool(_gone(can)).is_true()


func test_a_downed_body_does_not_drink() -> void:
	var cyn := _parked_avatar(Vector2.ZERO)
	# What _go_down does to the collision side of a body, without the session.
	cyn.is_downed = true
	cyn.collision_layer = Layers.NONE
	cyn.health = 0
	var can := _can(Vector2(0, -10))
	await _step(80)
	assert_int(cyn.health).is_equal(0)
	assert_bool(_gone(can)).is_false()


# ── How often the pit pays ──────────────────────────────────────────────────
func test_a_kill_with_no_chance_leaves_nothing() -> void:
	var director := _director()
	director.enemy_died(Vector2.ZERO, _stats(0.0))
	assert_int(director.alive()).is_equal(0)


func test_two_kills_in_a_row_pay_once() -> void:
	var director := _director()
	director.enemy_died(Vector2.ZERO, _stats(1.0))
	director.enemy_died(Vector2(100, 0), _stats(1.0))
	assert_int(director.alive()).override_failure_message(
		"the gap between canisters must hold even at a 100% chance").is_equal(1)


func test_the_pit_never_holds_more_than_its_cap() -> void:
	var director := _director(2)
	for i in 5:
		director.gap_timer.stop() # the gap has passed; only the cap is left
		director.enemy_died(Vector2(i * 100.0, 0), _stats(1.0))
	assert_int(director.alive()).is_equal(2)


## The wiring end to end: a real enemy, killed the way everything is killed,
## asks the director of the room it died in.
func test_a_killed_enemy_asks_the_director() -> void:
	var director := _director()
	# Somebody for the enemy to track, parked well clear of it.
	var bystander := _parked_avatar(Vector2(4000, 0))
	bystander.can_input = false
	var pursuer: Node2D = PURSUER_SCENE.instantiate()
	pursuer.position = Vector2.ZERO
	_root.add_child(pursuer)
	var combat := pursuer.get_node(^"Combat") as EnemyCombat
	combat.stats = combat.stats.duplicate()
	combat.stats.oil_chance = 1.0
	combat._kill_everywhere(true, Game.local_peer_id)
	assert_int(director.alive()).is_equal(1)


## With no director above — which is every other suite in this repo — a kill
## leaves nothing, whatever the enemy's chance says. That is what keeps a suite
## that kills things from sometimes finding a canister in the next case.
func test_no_director_no_drop() -> void:
	var bystander := _parked_avatar(Vector2(4000, 0))
	bystander.can_input = false
	var pursuer: Node2D = PURSUER_SCENE.instantiate()
	_root.add_child(pursuer)
	var combat := pursuer.get_node(^"Combat") as EnemyCombat
	combat.stats = combat.stats.duplicate()
	combat.stats.oil_chance = 1.0
	combat._kill_everywhere(true, Game.local_peer_id)
	assert_int(get_tree().get_nodes_in_group(&"pickup").size()).is_equal(0)
