extends GdUnitTestSuite
## What the game puts in a run report, and when it lets one go.
##
## Three halves, each its own question:
##
## - **The report** a run turns into: every field filled from the run, and in a
##   shape the directory would take (`RunReport.check()`).
## - **The causes**: every way of losing a heart names what did it, on the
##   avatar's own machine, and the last one is what a death is blamed on.
## - **The ending**: one report per run, whatever the way out — and nothing at
##   all handed to the network from a test, whatever the player answered.
##
## Nothing here opens a socket. "Would it have been sent" is a function
## (`RunTelemetry.would_send`) precisely so it can be asked without one, and
## `Telemetry.offered` counts reports made whether or not they went anywhere.

const PLAYER := "res://scenes/Player.tscn"
const WORLD := "res://scenes/World.tscn"

var _root: Node2D
var _w: Node


func before_test() -> void:
	Game.selected_character = &"cyn"
	Game.new_run()
	_root = Node2D.new()
	add_child(_root)
	Fx.effects_root = _root
	Audio.world_root = _root
	Fx.listener_position = Vector2.ZERO


func after_test() -> void:
	get_tree().paused = false
	Net.active = false
	Net.mode = Net.Mode.COOP
	Fx.effects_root = null
	Audio.world_root = null
	if is_instance_valid(_w):
		_w.free()
	if is_instance_valid(_root):
		_root.free()
	Game.new_run()


func _step(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame


func _world() -> Node:
	_w = load(WORLD).instantiate()
	_w.world_seed = 1
	add_child(_w)
	return _w


## Position BEFORE add_child — see bomb_test._spawn for why.
func _spawn(path: String, at: Vector2) -> Node2D:
	var node: Node2D = load(path).instantiate()
	node.position = at
	_root.add_child(node)
	return node


## A hit, as if nothing had hit this avatar a moment ago.
func _hit(avatar: CharacterBody2D, cause: StringName) -> void:
	avatar.invincible = false
	avatar.take_damage(1, cause)


## A report that the directory would take: built from a real run, with the one
## field a checkout cannot fill honestly — the build number, 0 off a release —
## set by hand.
func _valid_report() -> RunReport:
	_world()
	var report: RunReport = _w._recorder.build("left")
	report.build = 1
	return report


# ── The report ──────────────────────────────────────────────────────────────
func test_a_run_turns_into_a_report_with_every_field_filled() -> void:
	_world()
	var me: CharacterBody2D = _w.player
	var first: UpgradeDef = _w._my_upgrades[0]
	var second: UpgradeDef = _w._my_upgrades[1]
	_w._apply_upgrade(first)
	_w._apply_upgrade(second)
	_hit(me, &"golem")
	_hit(me, &"golem")
	_hit(me, &"crush")
	await _step(12)

	var report: RunReport = _w._recorder.build("died")
	assert_object(report).is_not_null()
	assert_str(report.mode).is_equal("solo")
	assert_int(report.players).is_equal(1)
	assert_str(report.character).is_equal("cyn")
	assert_str(report.world_seed).is_equal("1")
	assert_str(report.device).is_equal("keys")
	assert_str(report.outcome).is_equal("died")
	assert_str(report.cause).is_equal("crush")
	assert_int(report.level).is_equal(1)
	assert_int(report.level_count).is_equal(_w.profile.level_count)
	assert_float(report.ascent).is_between(0.0, 0.05)
	assert_int(report.max_hearts).is_equal(me.max_health)
	assert_int(report.hearts).is_equal(me.health)
	assert_int(report.ticks).is_greater_equal(12)
	assert_array(Array(report.upgrades)).is_equal([String(first.id), String(second.id)])
	assert_int(report.offered.size()).is_equal(2)
	assert_bool(report.offered[0].has(String(first.id))).is_true()
	assert_bool(report.offered[1].has(String(second.id))).is_true()
	assert_bool(report.offered[1].has(String(first.id))) \
		.override_failure_message("an upgrade already taken was on the second menu") \
		.is_false()
	assert_dict(report.hurt_by).is_equal({"golem": 2, "crush": 1})
	assert_str(report.content).is_equal(NetProtocol.content_hash().left(12))
	assert_str(report.version).is_equal(BuildInfo.version())

	# A checkout is build 0, and build 0 is not a release: the directory would
	# refuse it, which is the second lock on a dev run reporting anything.
	assert_str(report.check()).is_equal("" if BuildInfo.build() > 0 else "build")
	report.build = 1
	assert_str(report.check()) \
		.override_failure_message("the directory would refuse this run: %s" % report.check()) \
		.is_empty()


## A choice is recorded with the whole menu it was made from, in menu order.
func test_a_chosen_upgrade_records_the_menu_it_was_chosen_from() -> void:
	_world()
	var menu: PackedStringArray = []
	for def: UpgradeDef in _w._my_upgrades:
		menu.append(String(def.id))
	_w._show_upgrade_menu()
	_w.choose_upgrade(1)
	var report: RunReport = _w._recorder.build("left")
	assert_array(Array(report.upgrades)).is_equal([menu[1]])
	assert_int(report.offered.size()).is_equal(1)
	assert_array(Array(report.offered[0])).is_equal(Array(menu))
	report.build = 1
	assert_str(report.check()).is_empty()


## The last thing in the pool is handed over without asking: a menu of one. A
## milestone with nothing left pays score and is in neither list.
func test_an_automatic_grant_is_a_menu_of_one_and_a_spent_pool_is_nothing() -> void:
	_world()
	var last: UpgradeDef = _w._my_upgrades[-1]
	_w._my_upgrades.assign([last])
	_w._show_upgrade_menu()
	assert_bool(_w.upgrade_menu.visible).is_false()
	_w._show_upgrade_menu() # nothing left now
	var report: RunReport = _w._recorder.build("left")
	assert_array(Array(report.upgrades)).is_equal([String(last.id)])
	assert_int(report.offered.size()).is_equal(1)
	assert_array(Array(report.offered[0])).is_equal([String(last.id)])
	report.build = 1
	assert_str(report.check()).is_empty()


func test_a_run_that_ended_well_has_no_cause() -> void:
	_world()
	_hit(_w.player, &"bat")
	var report: RunReport = _w._recorder.build("won")
	assert_str(report.cause).is_empty()
	assert_dict(report.hurt_by).is_equal({"bat": 1})


func test_a_session_counts_climbers_and_names_its_mode() -> void:
	_world()
	_w.session.active = true
	_w.session.mode = Net.Mode.RACE
	assert_str(_w._recorder.build("left").mode).is_equal("race")
	_w.session.mode = Net.Mode.COOP
	assert_str(_w._recorder.build("left").mode).is_equal("coop")


# ── The causes ──────────────────────────────────────────────────────────────
## Walking into an enemy's body is that enemy, by the name of its stats file.
## The avatar is kept on the way UP into it: rising, it cannot be a stomp, so
## the only thing the contact can be is the body hurting it.
func test_an_enemys_body_names_the_enemy() -> void:
	var enemy := _spawn("res://scenes/Pursuer.tscn", Vector2.ZERO)
	var me := _spawn(PLAYER, Vector2(0, 0)) as CharacterBody2D
	if enemy.has_method("set_player_ref"):
		enemy.set_player_ref(me)
	for i in 6:
		me.velocity = Vector2(0, -50.0)
		await get_tree().physics_frame
	assert_int(me.health).is_less(5)
	assert_str(String(me.last_hurt)).is_equal("pursuer")
	assert_dict(me.hurt_by).is_equal({"pursuer": 1})


## Landing on the one enemy that demands a dash is that enemy too.
func test_landing_on_a_spitter_names_the_spitter() -> void:
	var enemy := _spawn("res://scenes/Spitter.tscn", Vector2.ZERO)
	var me := _spawn(PLAYER, Vector2(0, -40)) as CharacterBody2D
	me.velocity = Vector2(0, 200.0)
	if enemy.has_method("set_player_ref"):
		enemy.set_player_ref(me)
	await _step(6)
	assert_int(me.health).is_less(5)
	assert_str(String(me.last_hurt)).is_equal("spitter")


func test_an_acid_blob_is_spit() -> void:
	var me := _spawn(PLAYER, Vector2.ZERO) as CharacterBody2D
	var blob := _spawn("res://scenes/Projectile.tscn", Vector2(4000, 0))
	blob._on_body_entered(me)
	assert_str(String(me.last_hurt)).is_equal("spit")


func test_a_bombs_wave_is_the_bomb() -> void:
	var def: BlastDef = load("res://data/fx/blast.tres")
	var bomb := _spawn("res://scenes/Bomb.tscn", Vector2(-4000, 0))
	bomb.process_mode = Node.PROCESS_MODE_DISABLED
	var me := _spawn(PLAYER, Vector2(def.radius * 0.5, 0)) as CharacterBody2D
	Blast.detonate(bomb, Vector2.ZERO, def, -1, PackedStringArray())
	assert_str(String(me.last_hurt)).is_equal("bomb")


## Against the body it is a different event — two hearts, and the bomb landing
## on you rather than you misjudging a radius — so it has its own name.
func test_a_bomb_against_the_body_is_point_blank() -> void:
	var def: BlastDef = load("res://data/fx/blast.tres")
	var bomb := _spawn("res://scenes/Bomb.tscn", Vector2(-4000, 0))
	bomb.process_mode = Node.PROCESS_MODE_DISABLED
	var me := _spawn(PLAYER, Vector2(0, -40)) as CharacterBody2D
	Blast.detonate(bomb, Vector2.ZERO, def, -1, PackedStringArray(), Game.local_peer_id)
	assert_str(String(me.last_hurt)).is_equal("bomb_point_blank")
	assert_dict(me.hurt_by).is_equal({"bomb_point_blank": 1})


## A blast from something with no stats of its own still names something.
func test_a_blast_that_cannot_name_itself_is_a_blast() -> void:
	var def: BlastDef = load("res://data/fx/blast.tres")
	var me := _spawn(PLAYER, Vector2(def.radius * 0.5, 0)) as CharacterBody2D
	Blast.detonate(_root, Vector2.ZERO, def, -1, PackedStringArray())
	assert_str(String(me.last_hurt)).is_equal("blast")


func test_a_squeeze_is_crush() -> void:
	for y: float in [-52.0, 52.0]:
		var body := StaticBody2D.new()
		body.collision_layer = Layers.WORLD
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(600, 64)
		shape.shape = rect
		body.add_child(shape)
		body.position = Vector2(0, y)
		_root.add_child(body)
	var me := _spawn(PLAYER, Vector2.ZERO) as CharacterBody2D
	await _step(4)
	assert_bool(me.is_crushed).is_true()
	assert_str(String(me.last_hurt)).is_equal("crush")


func test_a_rivals_hit_is_rival() -> void:
	Net.active = true
	Net.mode = Net.Mode.RACE
	var me := _spawn(PLAYER, Vector2.ZERO) as CharacterBody2D
	var fist := Area2D.new()
	fist.set_meta(&"owner_peer", 2)
	_root.add_child(fist)
	me._on_hostile_area(fist)
	assert_str(String(me.last_hurt)).is_equal("rival")


## A stomp on our head arrives as a bare remote_hurt, and the wire is not
## changed to say what it was: a rival's word in a race is a rival.
func test_a_rivals_stomp_is_rival() -> void:
	Net.active = true
	Net.mode = Net.Mode.RACE
	var me := _spawn(PLAYER, Vector2.ZERO) as CharacterBody2D
	me.remote_hurt() # sender 0 here: not the host
	assert_int(me.health).is_equal(4)
	assert_str(String(me.last_hurt)).is_equal("rival")


## The same bare message from the host, outside a race, is the enemy under our
## feet — the only thing that sends it.
func test_harm_from_the_host_blames_the_enemy_underfoot() -> void:
	var enemy := _spawn("res://scenes/Spitter.tscn", Vector2(0, 60))
	enemy.process_mode = Node.PROCESS_MODE_DISABLED
	var me := _spawn(PLAYER, Vector2(0, -4000)) as CharacterBody2D
	me.process_mode = Node.PROCESS_MODE_DISABLED
	me.global_position = Vector2.ZERO
	assert_str(String(HurtCause.nearest_enemy(me))).is_equal("spitter")
	me.global_position = Vector2(0, -4000)
	assert_str(String(HurtCause.nearest_enemy(me))).is_equal("enemy")


func test_your_own_beam_is_own_beam() -> void:
	var me := _spawn(PLAYER, Vector2.ZERO) as CharacterBody2D
	var beam := Area2D.new()
	beam.set_meta(&"owner_peer", me.peer_id)
	beam.set_meta(&"self_harm", true)
	_root.add_child(beam)
	me._on_own_area(beam)
	assert_str(String(me.last_hurt)).is_equal("own_beam")


## Only a hit that took a heart is a hit. One absorbed by invincibility is not
## counted, or the table would say the pit is twice as cruel as it is.
func test_a_hit_absorbed_by_invincibility_is_not_counted() -> void:
	var me := _spawn(PLAYER, Vector2.ZERO) as CharacterBody2D
	me.take_damage(1, &"golem")
	me.take_damage(1, &"bat") # still blinking from the golem
	assert_dict(me.hurt_by).is_equal({"golem": 1})
	assert_str(String(me.last_hurt)).is_equal("golem")


func test_every_cause_fits_the_report() -> void:
	for id: StringName in [&"golem", &"slime", &"pursuer", &"bat", &"spitter", &"bomb",
			HurtCause.point_blank(&"bomb"), HurtCause.SPIT, HurtCause.CRUSH,
			HurtCause.RIVAL, HurtCause.OWN_BEAM, HurtCause.ENEMY, HurtCause.BLAST]:
		assert_str(String(HurtCause.clean(String(id), &""))).is_equal(String(id))
	for path in ["golem", "slime", "pursuer", "bat", "spitter", "bomb"]:
		var stats: Resource = load("res://data/enemies/%s.tres" % path)
		assert_str(String(HurtCause.of(stats))).is_equal(path)


# ── The ending ──────────────────────────────────────────────────────────────
## The reported shape of the bug this guards: a death, then RESTART, used to be
## a death AND a "left". Freeing the world is what every way out does.
func test_a_death_then_a_restart_is_one_report() -> void:
	_world()
	var before: int = Telemetry.offered
	var me: CharacterBody2D = _w.player
	_hit(me, &"golem")
	me.health = 1
	_hit(me, &"bat")
	_w._on_player_died()
	assert_int(Telemetry.offered - before).is_equal(1)
	assert_str(Telemetry.last_offered.outcome).is_equal("died")
	assert_str(Telemetry.last_offered.cause).is_equal("bat")
	assert_dict(Telemetry.last_offered.hurt_by).is_equal({"golem": 1, "bat": 1})
	_w.free()
	assert_int(Telemetry.offered - before) \
		.override_failure_message("a death followed by a restart reported twice") \
		.is_equal(1)


## Restarting before it ends, or leaving for the menu, is "left" — said once, by
## the world on its way out of the tree, with the run as it stood.
func test_walking_away_mid_run_is_one_left() -> void:
	_world()
	var before: int = Telemetry.offered
	# No frame in between: halfway up is past a milestone, and the menu it would
	# open pauses the tree. The world reads the climber where it stands.
	_w.player.global_position.y = _w.max_depth * 0.5
	_w.free()
	assert_int(Telemetry.offered - before).is_equal(1)
	var report: RunReport = Telemetry.last_offered
	assert_str(report.outcome).is_equal("left")
	assert_str(report.cause).is_empty()
	assert_float(report.ascent).is_greater(0.3)


## RESTART pressed during the death animation, before the end screen: the
## climber is out of hearts, so it is a death and not a walk.
func test_leaving_while_dying_is_a_death() -> void:
	_world()
	var me: CharacterBody2D = _w.player
	me.health = 1
	_hit(me, &"slime")
	_w.free()
	assert_str(Telemetry.last_offered.outcome).is_equal("died")
	assert_str(Telemetry.last_offered.cause).is_equal("slime")


func test_reaching_the_surface_is_won_once() -> void:
	_world()
	var before: int = Telemetry.offered
	_w._show_victory()
	_w.free()
	assert_int(Telemetry.offered - before).is_equal(1)
	assert_str(Telemetry.last_offered.outcome).is_equal("won")


func test_a_session_ended_lying_down_is_a_death() -> void:
	_world()
	_w.session.active = true
	_w.session.mode = Net.Mode.COOP
	_w.player.is_downed = true
	_w.player.last_hurt = &"pursuer"
	var before: int = Telemetry.offered
	_w._end_session(999)
	assert_int(Telemetry.offered - before).is_equal(1)
	assert_str(Telemetry.last_offered.outcome).is_equal("died")
	assert_str(Telemetry.last_offered.cause).is_equal("pursuer")


func test_a_coop_team_win_is_won() -> void:
	_world()
	_w.session.active = true
	_w.session.mode = Net.Mode.COOP
	_w._end_session(999)
	assert_str(Telemetry.last_offered.outcome).is_equal("won")
	assert_str(Telemetry.last_offered.mode).is_equal("coop")


## Still on her feet when a rival reached the surface: "lost", once, and not
## "left" as well when the world is torn down afterwards.
func test_losing_a_race_on_your_feet_is_lost_once() -> void:
	_world()
	_w.session.active = true
	_w.session.mode = Net.Mode.RACE
	var before: int = Telemetry.offered
	_w._end_session(999)
	_w.free()
	assert_int(Telemetry.offered - before).is_equal(1)
	assert_str(Telemetry.last_offered.outcome).is_equal("lost")
	assert_str(Telemetry.last_offered.cause).is_empty()


func test_everybody_down_is_a_death() -> void:
	_world()
	_w.session.active = true
	_w.player.is_downed = true
	var before: int = Telemetry.offered
	_w._end_session_wiped()
	_w.free()
	assert_int(Telemetry.offered - before).is_equal(1)
	assert_str(Telemetry.last_offered.outcome).is_equal("died")


# ── Sending ─────────────────────────────────────────────────────────────────
func test_the_decision_needs_all_three() -> void:
	var report := _valid_report()
	assert_str(report.check()).is_empty()
	assert_bool(RunTelemetry.would_send(report, RunTelemetry.YES, true)).is_true()
	assert_bool(RunTelemetry.would_send(report, RunTelemetry.YES, false)).is_false()
	assert_bool(RunTelemetry.would_send(report, RunTelemetry.NO, true)).is_false()
	assert_bool(RunTelemetry.would_send(report, RunTelemetry.UNASKED, true)).is_false()
	assert_bool(RunTelemetry.would_send(report, "", true)).is_false()
	assert_bool(RunTelemetry.would_send(null, RunTelemetry.YES, true)).is_false()


func test_an_invalid_report_is_not_sent() -> void:
	var report := _valid_report()
	report.character = "Cyn With Spaces"
	assert_bool(RunTelemetry.would_send(report, RunTelemetry.YES, true)).is_false()
	report = _valid_report()
	report.build = 0
	assert_bool(RunTelemetry.would_send(report, RunTelemetry.YES, true)).is_false()


## Under the harness the build is never one that reports, so a suite cannot
## put a run on the owner's statistics — consent or not.
func test_nothing_leaves_a_test_even_with_consent() -> void:
	var report := _valid_report()
	assert_bool(RunTelemetry.available(true, true)).is_false()
	assert_bool(Telemetry.submit(report)).is_false()
	assert_bool(Telemetry._in_flight).is_false()
	assert_object(Telemetry._http).is_null()


## Anything but exactly YES reads as no.
func test_consent_is_yes_or_no() -> void:
	assert_array([RunTelemetry.YES, RunTelemetry.NO]).contains([RunTelemetry.consent()])
