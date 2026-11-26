extends Node
## Two-instance network probe. Run once as host, once as client:
##
##   godot --headless --path . tools/net_probe.tscn -- host [port]
##   godot --headless --path . tools/net_probe.tscn -- client [port]
##
## The host waits for the client, starts a CO-OP session with a FIXED seed,
## lets the world run, then checks the things multiplayer stands on. Both
## sides print `PROBE <name> <value>` lines; tools/run_net_probe.sh starts
## both and compares.
##
## Checked end to end, over a real ENet socket:
##   world_hash    — both machines built identical geometry from the seed
##   avatars       — both machines have both avatars, right authorities
##   enemies       — the host spawned, the client's spawner mirrored
##   score         — a host-credited kill reached the client's run mirror
##   restart       — the host restarts the session and both machines land in
##                   the SAME new world, without anyone rejoining
##   roster        — the two peers picked DIFFERENT climbers, and both machines
##                   built one of each with that character's hearts on it
##   race          — rivals are solid, each machine watches only its own hurt
##                   box, and a client's strike costs the host a heart
##   revive        — the client runs out of hearts, its body stays in the world,
##                   the host pays one of its own to stand it back up
##   oil           — the host drops two canisters: one heals the HOST, who is
##                   a heart down from the pick-up; one pays the CLIENT score,
##                   because Tessa has no heart missing — and each decision is
##                   made on the machine whose avatar it is
##   destruction   — the host sets off a real bomb against one platform and the
##                   CLIENT loses that platform and keeps a distant one

const FIXED_SEED: int = 20260728
const RACE_SEED: int = 20260729
## Process frames to let the run live. At max_fps 144 this is ~3.3 s, safely
## past the first 2.0 s spawn interval.
const RUN_FRAMES: int = 480

var _role: String = "host"
var _port: int = 24565
var _failures: Array[String] = []
## Host side: the client has finished the checks that a restart would wipe.
## The restart resets every run's score, so this is a barrier, not politeness.
var _client_done: bool = false
## Client side: the host has finished asserting our score, so we may climb.
## Climbing earns milestone and zone points, which would otherwise land on the
## host mid-assertion and make the expected 100 into 850.
var _host_done: bool = false
## Destruction stage: the two platforms the host picked, by name. The client
## decides nothing about destruction, so it has to be told what to watch.
var _blast_victim: String = ""
var _blast_control: String = ""
## The client has judged the blast. The host must not quit before this: closing
## the socket drops the client back to the main menu, and the first run of this
## stage had the client reporting "no world to blow anything up in" for exactly
## that reason — it was already in MainMenu when its turn came.
var _client_blast_done: bool = false


func _ready() -> void:
	_run.call_deferred()


## The role, before _run() has parsed the arguments into _role — the climbers
## have to be picked before Net announces anything.
func _role_from_args() -> String:
	var args := OS.get_cmdline_user_args()
	return args[0] if args.size() > 0 else "host"


func _run() -> void:
	# The Router frees current_scene on every swap, and when this probe runs
	# as the main scene, current_scene is the probe itself — the swap into the
	# world would kill the probe mid-await. Hand the Router a placeholder and
	# survive as a plain child of root, the way state_probe does.
	var placeholder := Node.new()
	placeholder.name = "ProbePlaceholder"
	get_tree().root.add_child(placeholder)
	get_tree().current_scene = placeholder

	# Pin the climbers, and pin them DIFFERENTLY. The race stage counts hearts,
	# so neither may be whatever the machine running this last played — and the
	# two picks being different is itself a check: they travel with the roster,
	# so if that ever stopped working both machines would build two of the same
	# avatar and the roster stage below would say so.
	Game.selected_character = &"cyn" if _role_from_args() == "host" else &"tessa"
	Net.local_choice = Game.selected_character

	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_role = args[0]
	if args.size() > 1:
		_port = int(args[1])

	if _role == "host":
		await _run_host()
	else:
		await _run_client()


func _run_host() -> void:
	if Net.host(_port) != OK:
		_fail_now("host: could not open port %d" % _port)
		return
	print("PROBE hosting %d" % _port)

	# Wait for the client to connect.
	for i in 1200:
		await get_tree().process_frame
		if multiplayer.get_peers().size() > 0:
			break
	if multiplayer.get_peers().is_empty():
		_fail_now("host: no client connected")
		return

	# Give the client a beat to settle, then start the shared run.
	for i in 30:
		await get_tree().process_frame
	Net.start_session(Net.Mode.COOP, FIXED_SEED)

	if not await _await_world():
		_fail_now("host: never entered the world")
		return
	await _probe_world()

	# One authoritative kill credited to the client; its machine must see it.
	var client_peer: int = multiplayer.get_peers()[0]
	Game.enemy_killed(Vector2(1000, 7000), 100, Color.WHITE, client_peer)
	for i in 60:
		await get_tree().process_frame
	_expect_eq("score_p%d" % client_peer, Game.run_of(client_peer).score, 100)
	_host_checkpoint.rpc_id(client_peer)

	# Wait for the client to reach the same point before wiping the run.
	for i in 1200:
		await get_tree().process_frame
		if _client_done:
			break
	if not _client_done:
		_failures.append("host: client never reached the restart barrier")

	var old_seed: int = get_tree().current_scene.world_seed
	Net.restart_session()
	await _probe_race(await _probe_restart(old_seed))
	await _probe_revive()
	await _probe_oil()
	await _probe_destruction()

	# Hold the session open until the client has finished its checks. Quitting
	# here closes the socket, which sends the client to the main menu.
	for i in 1200:
		await get_tree().process_frame
		if _client_blast_done:
			break
	if not _client_blast_done:
		_failures.append("host: the client never reported on the blast")
	for i in 60:
		await get_tree().process_frame
	_finish()


func _run_client() -> void:
	if Net.join("127.0.0.1", _port) != OK:
		_fail_now("client: join failed")
		return

	# The host's start_session swaps us into the world.
	if not await _await_world():
		_fail_now("client: never entered the world")
		return

	await _probe_world()

	# The kill the host credits to us must land in our run mirror.
	var deadline := 600
	while deadline > 0 and (Game.local_run() == null or Game.local_run().score < 100):
		deadline -= 1
		await get_tree().process_frame
	_expect_eq("score_p%d" % Game.local_peer_id, Game.local_run().score, 100)

	# The host has to be done reading our score before we go earn more of it.
	for i in 600:
		await get_tree().process_frame
		if _host_done:
			break
	if not _host_done:
		_failures.append("client: the host never released the score barrier")

	# Climb past the first upgrade milestone before the restart. The point is
	# what the host is still hearing about us when the new run starts: our
	# avatar node has the same path in every run, so position packets from the
	# run we just left land on the fresh puppet. Read as progress, they earn a
	# free upgrade at the bottom of the new pit — and a player near the surface
	# would end the fresh run on the spot.
	var world := get_tree().current_scene
	var mine: CharacterBody2D = world.players[Game.local_peer_id]
	var fractions: Array = world.profile.upgrade_fractions
	var above_first_upgrade: float = world.max_depth * float(fractions[0]) - 1000.0
	for i in 60:
		await get_tree().process_frame
		mine.global_position.y = above_first_upgrade
	print("PROBE climbed_to %d" % int(mine.global_position.y))

	# Everything a restart would wipe has been checked; let the host restart.
	var old_seed: int = get_tree().current_scene.world_seed
	_client_checkpoint.rpc_id(1)
	await _probe_race(await _probe_restart(old_seed))
	await _probe_revive()
	await _probe_oil()
	await _probe_destruction()
	_client_blast_checkpoint.rpc_id(1)
	# Let the packet actually leave. An RPC is queued, not sent, and quit() can
	# end the process before the socket is next flushed — which showed up as the
	# host failing with "the client never reported on the blast" about one run in
	# three, while the client's own log said it had passed. The other checkpoint
	# never hit this because a whole probe stage follows it.
	for i in 30:
		await get_tree().process_frame
	_finish()


## The host pressed restart. Nobody rejoins, nobody reloads by hand: a brand
## new world with a brand new seed arrives on both machines, and it is the
## same world on both. Returns the new seed, 0 if it never came.
func _probe_restart(old_seed: int) -> int:
	var new_seed := await _await_new_world(old_seed)
	if new_seed == 0:
		_failures.append("%s: the session never restarted" % _role)
		return 0
	var scene := get_tree().current_scene
	print("PROBE restart_seed %d" % new_seed)
	print("PROBE restart_hash %s" % _geometry_hash(scene.get_node("Platforms")))
	print("PROBE restart_players %d" % scene.players.size())
	if scene.players.size() != 2:
		_failures.append("restart: %d avatars, wanted 2" % scene.players.size())

	# A fresh run starts at the bottom, playing, with nothing unlocked and
	# nothing on offer. Anything else means progress leaked across the restart.
	for i in 180:
		await get_tree().process_frame
	print("PROBE restart_state %d" % scene.state)
	print("PROBE restart_menu %s" % scene.upgrade_menu.visible)
	if scene.state != scene.GameState.PLAYING:
		_failures.append("%s: the fresh run is in state %d, not PLAYING" % [_role, scene.state])
	if scene.upgrade_menu.visible:
		_failures.append("%s: the fresh run opened an upgrade menu at the bottom" % _role)
	return new_seed


## Race mode, the part a single instance can never check: solidity and hit
## resolution are per-machine decisions, and one machine always agrees with
## itself. The client walks up to the host's avatar and punches it; the heart
## has to come off on the HOST's machine, because the victim owns its damage.
func _probe_race(prev_seed: int) -> void:
	if _role == "host":
		Net.start_session(Net.Mode.RACE, RACE_SEED)
	if await _await_new_world(prev_seed) == 0:
		_failures.append("%s: never entered the race" % _role)
		return

	var world := get_tree().current_scene
	_expect_eq("versus", Net.is_versus(), true)

	var mine: CharacterBody2D = world.players[Game.local_peer_id]
	var rival: CharacterBody2D = null
	for peer_id in world.players:
		if peer_id != Game.local_peer_id:
			rival = world.players[peer_id]
	if not is_instance_valid(mine) or not is_instance_valid(rival):
		_failures.append("%s: race world is missing an avatar" % _role)
		return

	_expect_eq("solid_to_rivals", mine.get_collision_mask_value(Layers.BIT_PLAYER), true)
	_expect_eq("watches_own_hurtbox", mine.hurt_box.monitoring, true)
	_expect_eq("ignores_rival_hurtbox", rival.hurt_box.monitoring, false)

	if _role == "client":
		# Our machine owns where we stand, so we can walk into range; the
		# strike spawns on every machine and lands wherever the host sees us.
		for i in 30:
			await get_tree().process_frame
			mine.global_position = rival.global_position - Vector2(52, 0)
		mine._spawn_strike.rpc()
		print("PROBE struck_rival 1")
		for i in 240:
			await get_tree().process_frame
		return

	for i in 600:
		await get_tree().process_frame
		if mine.health < 5:
			break
	_expect_eq("health_after_rival_strike", mine.health, 4)


## Being picked up off the floor. A single instance cannot check any of this,
## because the whole point is that the machine that runs out of hearts and the
## machine that pays one for it are different machines: the client goes down on
## its own machine, the HOST decides the pick-up happened, and the client stands
## itself back up because health is nobody else's to write.
func _probe_revive() -> void:
	var world := get_tree().current_scene
	if world == null or world.name != "World":
		_failures.append("%s: no world to be revived in" % _role)
		return
	var mine: CharacterBody2D = world.players.get(Game.local_peer_id)
	var other: CharacterBody2D = null
	for peer_id in world.players:
		if peer_id != Game.local_peer_id:
			other = world.players[peer_id]
	if not is_instance_valid(mine) or not is_instance_valid(other):
		_failures.append("%s: revive stage is missing an avatar" % _role)
		return

	if _role == "client":
		# Run ourselves out of hearts on our own machine, which is the only
		# machine allowed to do that, and then wait to be picked back up.
		mine.invincible = false
		mine.health = 1
		mine.take_damage()
		_expect_eq("downed_on_own_machine", mine.is_downed, true)
		_expect_eq("body_is_still_here", is_instance_valid(mine), true)
		for i in 1200:
			await get_tree().physics_frame
			if not mine.is_downed:
				break
		_expect_eq("stood_back_up", mine.is_downed, false)
		_expect_eq("back_on_one_heart", mine.health, 1)
		return

	# Host: wait for the body to show up over here, stand next to it, and pay.
	for i in 1200:
		await get_tree().physics_frame
		if other.is_downed:
			break
	_expect_eq("saw_the_body", other.is_downed, true)
	var before: int = mine.health
	mine.global_position = other.global_position + Vector2(40, 0)
	for i in 10:
		await get_tree().physics_frame
	world._resolve_revive(Game.local_peer_id, other.peer_id)
	for i in 300:
		await get_tree().physics_frame
	_expect_eq("body_stood_up", other.is_downed, false)
	_expect_eq("paid_exactly_one_heart", mine.health, before - 1)


## Oil over the wire. Three machines' worth of opinion meet in one pick-up: the
## authority moves the canister and sees who touched it, the spawner mirrors it,
## and the HEART belongs to the machine steering the avatar that took it.
##
## Straight after the revive stage on purpose, because that stage leaves exactly
## the two cases there are: the host is a heart down from paying for the pick-up,
## and the client is Tessa standing on her one and only heart. So the same
## canister must be a heart on one machine and score on the other — and the
## client's score has to arrive on the HOST, because the client asks for it.
##
## The host hides whichever avatar the canister is NOT meant for from its reach
## while it is being taken. They are standing 40 px apart after the revive, the
## reach is wider than that, and "whoever the physics server lists first" is not
## a result worth printing.
func _probe_oil() -> void:
	var world := get_tree().current_scene
	if world == null or world.name != "World":
		_failures.append("%s: no world to drop oil in" % _role)
		return
	var pickups := world.get_node_or_null("Pickups") as DropDirector
	var mine: CharacterBody2D = world.players.get(Game.local_peer_id)
	var other: CharacterBody2D = null
	for peer_id in world.players:
		if peer_id != Game.local_peer_id:
			other = world.players[peer_id]
	if pickups == null or not is_instance_valid(mine) or not is_instance_valid(other):
		_failures.append("%s: oil stage is missing its director or an avatar" % _role)
		return

	if _role == "client":
		var score_before: int = Game.local_run().score
		var seen := false
		var paid := false
		for i in 3600:
			await get_tree().physics_frame
			if pickups.alive() > 0:
				seen = true
			if Game.local_run().score == score_before + int(mine.OIL_SCORE):
				paid = true
			if seen and paid and pickups.alive() == 0:
				break
		_expect_eq("oil_mirrored_to_client", seen, true)
		_expect_eq("oil_paid_score_on_own_machine", paid, true)
		_expect_eq("oil_left_tessa_on_one_heart", mine.health, 1)
		_expect_eq("oil_gone_on_client", pickups.alive(), 0)
		return

	# Host. First canister: for the host itself, who is missing a heart.
	var hearts_before: int = mine.health
	other.collision_layer = Layers.NONE
	var first := pickups.drop(mine.global_position + Vector2(0, -10)) as CharacterBody2D
	first.velocity = Vector2.ZERO # straight down, not wherever the pop drifts
	for i in 300:
		await get_tree().physics_frame
		if mine.health != hearts_before:
			break
	other.collision_layer = Layers.PLAYER
	_expect_eq("oil_gave_the_host_a_heart", mine.health, hearts_before + 1)

	# Second canister: for the client, who has nothing to heal. The decision is
	# made over there, and the score it asks for has to land here.
	var paid_before: int = Game.run_of(other.peer_id).score
	mine.collision_layer = Layers.NONE
	var second := pickups.drop(other.global_position + Vector2(0, -10)) as CharacterBody2D
	second.velocity = Vector2.ZERO
	for i in 600:
		await get_tree().physics_frame
		if Game.run_of(other.peer_id).score != paid_before:
			break
	mine.collision_layer = Layers.PLAYER
	_expect_eq("oil_paid_the_client_score",
		Game.run_of(other.peer_id).score, paid_before + int(other.OIL_SCORE))
	for i in 30:
		await get_tree().physics_frame
	_expect_eq("oil_gone_on_host", pickups.alive(), 0)


## Destruction over the wire — the one thing about the world that changes after
## it is built, and therefore the one thing that cannot be recomputed per peer.
##
## Every machine builds its own copy of the pit from the shared seed, so a
## destroyed platform can only be identified by NAME; WorldBuilder names each
## piece after its place in the plan precisely so the name means the same node
## everywhere. The host aims a real bomb at one platform and sets it off the way
## the game does. The client decides nothing — it is told what died — so it has
## to lose exactly that platform and keep one the wave never reached.
##
## A single instance can never check this: one machine always agrees with itself.
func _probe_destruction() -> void:
	var world := get_tree().current_scene
	if world == null or world.name != "World":
		_failures.append("%s: no world to blow anything up in (current_scene=%s)" \
			% [_role, "null" if world == null else world.name])
		return
	var platforms: Node = world.get_node("Platforms")

	if _role == "host":
		var victim := _first_breakable(platforms)
		if victim == null:
			_failures.append("host: the world has no breakable platform")
			return
		var def: BlastDef = load("res://data/fx/blast.tres")
		var epicentre: Vector2 = victim.global_position
		var control := _far_breakable(platforms, epicentre, def.radius * 3.0)
		if control == null:
			_failures.append("host: no platform far enough away to use as a control")
			return
		_blast_victim = String(victim.name)
		_blast_control = String(control.name)
		_blast_plan.rpc(_blast_victim, _blast_control)

		# A real bomb, spawned into the container the spawner mirrors, then set
		# off — not Blast called directly. The point is the whole path.
		#
		# Held still while the spawn packet travels: a live bomb falls 600 px a
		# second, so waiting for the client to see it moved the epicentre a
		# quarter of a blast radius below the platform being aimed at, and the
		# first run of this stage reported that destruction does not replicate
		# when in fact the wave had simply walked away from its target.
		var bomb: CharacterBody2D = load("res://scenes/Bomb.tscn").instantiate()
		bomb.position = epicentre
		bomb.process_mode = Node.PROCESS_MODE_DISABLED
		world.get_node("Enemies").add_child(bomb, true)
		for i in 60:
			await get_tree().process_frame
		bomb._detonate_soon(1)
		print("PROBE blast_at %d,%d" % [int(epicentre.x), int(epicentre.y)])

	# Both sides now wait for the same two verdicts.
	for i in 600:
		await get_tree().process_frame
		if not is_instance_valid(platforms):
			break
		if _blast_victim != "" and platforms.get_node_or_null(_blast_victim) == null:
			break
	if not is_instance_valid(platforms):
		_failures.append("%s: the world went away before the blast could be judged" % _role)
		return
	if _blast_victim == "":
		_failures.append("%s: never learned which platform the bomb was aimed at" % _role)
		return
	_expect_eq("blast_victim_gone", platforms.get_node_or_null(_blast_victim) == null, true)
	_expect_eq("blast_control_alive", platforms.get_node_or_null(_blast_control) != null, true)


@rpc("authority", "call_remote", "reliable")
func _blast_plan(victim: String, control: String) -> void:
	_blast_victim = victim
	_blast_control = control


func _first_breakable(platforms: Node) -> Node2D:
	for child in platforms.get_children():
		if child.get_node_or_null(^"Destructible") != null:
			return child as Node2D
	return null


func _far_breakable(platforms: Node, from: Vector2, min_distance: float) -> Node2D:
	for child in platforms.get_children():
		if child.get_node_or_null(^"Destructible") == null:
			continue
		var body := child as Node2D
		if body.global_position.distance_to(from) > min_distance:
			return body
	return null


## Wait for a World whose seed is not `prev_seed`. Returns its seed, or 0.
func _await_new_world(prev_seed: int) -> int:
	for i in 2400:
		await get_tree().process_frame
		var scene := get_tree().current_scene
		if scene != null and scene.name == "World" and scene.world_seed != prev_seed:
			return scene.world_seed
	return 0


@rpc("any_peer", "call_remote", "reliable")
func _client_checkpoint() -> void:
	_client_done = true


@rpc("any_peer", "call_remote", "reliable")
func _host_checkpoint() -> void:
	_host_done = true


@rpc("any_peer", "call_remote", "reliable")
func _client_blast_checkpoint() -> void:
	_client_blast_done = true


func _await_world() -> bool:
	for i in 2400:
		await get_tree().process_frame
		var scene := get_tree().current_scene
		if scene != null and scene.name == "World":
			return true
	return false


## Shared checks, run inside the live world on both machines.
func _probe_world() -> void:
	var world := get_tree().current_scene
	_expect_eq("seed", world.world_seed, FIXED_SEED)
	print("PROBE world_hash %s" % _geometry_hash(world.get_node("Platforms")))

	# Both avatars, each owned by the right peer.
	for i in RUN_FRAMES:
		await get_tree().process_frame
	var avatars: Dictionary = world.players
	_expect_eq("avatar_count", avatars.size(), 2)
	for peer_id in avatars:
		if is_instance_valid(avatars[peer_id]):
			_expect_eq("authority_p%d" % peer_id,
				avatars[peer_id].get_multiplayer_authority(), peer_id)

	# Who each machine built. The two peers picked different climbers, and the
	# picks travelled inside the same packet as the roster — so both machines
	# have to have built one of each, with that character's hearts on it. If the
	# roster ever stopped carrying them, every machine would fall back to the
	# default and this would show two Cyns.
	var kinds: Array[String] = []
	for peer_id in avatars:
		if not is_instance_valid(avatars[peer_id]):
			continue
		kinds.append("%s(%dhp)" % [avatars[peer_id].character.id, avatars[peer_id].max_health])
	kinds.sort()
	print("PROBE roster %s" % " ".join(kinds))
	_expect_eq("roster_agrees", " ".join(kinds), "cyn(5hp) tessa(1hp)")

	# The host spawns enemies; the client's MultiplayerSpawner mirrors them.
	var enemies := world.get_node("Enemies").get_child_count()
	print("PROBE enemies %d" % enemies)
	if enemies == 0:
		_failures.append("no enemies after %d frames" % RUN_FRAMES)


## The world's LAYOUT, not this frame's picture of it.
##
## A moving platform's live position is a function of how many physics ticks
## its own machine has run since building the world, and two peers never enter
## a world on exactly the same tick — so those shapes are folded back to the
## position they were authored at. Everything else is static and hashes as it
## stands. The result matches tools/world_fingerprint.gd, which hashes a world
## that has never been stepped.
func _geometry_hash(platforms: Node) -> String:
	var rects: Array[String] = []
	_collect_rects(platforms, Vector2.ZERO, rects)
	rects.sort()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for line in rects:
		ctx.update(line.to_utf8_buffer())
	return ctx.finish().hex_encode()


func _collect_rects(node: Node, correction: Vector2, out: Array[String]) -> void:
	var mover := node as MovingPlatform
	if mover != null:
		correction = mover.start_position() - mover.global_position
	var shape := node as CollisionShape2D
	if shape != null:
		var rect := shape.shape as RectangleShape2D
		if rect != null:
			var origin := shape.global_transform.origin + correction - rect.size * 0.5
			out.append("%.4f,%.4f,%.4f,%.4f" % [origin.x, origin.y, rect.size.x, rect.size.y])
	for child in node.get_children():
		_collect_rects(child, correction, out)


func _expect_eq(what: String, got: Variant, wanted: Variant) -> void:
	print("PROBE %s %s" % [what, got])
	if got != wanted:
		_failures.append("%s: got %s, wanted %s" % [what, got, wanted])


func _fail_now(reason: String) -> void:
	_failures.append(reason)
	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("PROBE %s PASSED" % _role)
		get_tree().quit(0)
		return
	print("PROBE %s FAILED" % _role)
	for f in _failures:
		print("  x ", f)
	get_tree().quit(1)
