extends Node
## One of two CLIENTS in the SAME room on a real dedicated server.
##
## `tools/run_roommate_probe.sh` starts the server and two of these. The server
## probe puts its two clients in different rooms on purpose, which is exactly why
## it could not see this: on a dedicated server clients have no connection to each
## other, and `network/relay_between_clients` is off, so anything one client sends
## "to the room" reaches the server and stops there. For a while that meant every
## player in a room saw every other player frozen on the spawn pad, never moving
## and never swinging, while the server — which did receive everything — resolved
## the climb correctly.
##
## Each side proves it sees the other one:
##
##   moved   the other avatar has left its spawn point on THIS screen. Each side
##           walks its own avatar a few hundred pixels; a puppet that never moves
##           means the avatar's state never got from its owner to us.
##   strike  a swing the other side threw was spawned on THIS screen. A missing
##           one means a broadcast from a client stopped at the server.
##
##   host   registers first, opens a co-op room, waits for the mate, starts it.
##   mate   registers second and joins that room.
##
## A third argument of `race` runs the other half instead, in a RACE room: the
## host dash-stomps the mate, and the mate must lose a heart ON ITS OWN MACHINE.
## That message is the one that goes from one client to ANOTHER — attacker to
## victim — and on a dedicated server clients have no connection to each other,
## so for as long as the stomp went out as a plain `rpc_id` to the victim it
## bounced the attacker and cost the rival nothing. See `_check_rival_stomp`.

const PASSWORD := "probe-password-1"
## How far each side walks. Far enough that no amount of spawn jitter explains it.
const WALK: float = 300.0
## Less than the walk, more than any spawn offset (slots are 90 px apart).
const MOVED_AT_LEAST: float = 150.0

var role: String = "host"
var port: int = 25911
## "coop" or "race" — which half of the probe this run is.
var mode: String = "coop"
var failures: int = 0
var _notices: Array[String] = []
var _strikes_seen: int = 0


func _ready() -> void:
	_begin.call_deferred()


func _begin() -> void:
	# The Router frees current_scene on every swap; see tools/server_probe.gd.
	var placeholder := Node.new()
	placeholder.name = "ProbePlaceholder"
	get_tree().root.add_child(placeholder)
	get_tree().current_scene = placeholder

	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		role = args[0]
	if args.size() > 1:
		port = int(args[1])
	if args.size() > 2:
		mode = args[2]
	Game.selected_character = &"cyn"
	Hub.notice.connect(func(text: String) -> void: _notices.append(text))
	_run()


func _run() -> void:
	if role == "mate":
		await _wait(3.0)
	if not await _connect():
		_finish()
		return
	var entered: bool
	if role == "host":
		entered = await _host_room()
	else:
		entered = await _join_room()
	if not entered:
		_finish()
		return
	if mode == "race":
		await _check_rival_stomp()
	else:
		await _check_each_other()
		await _check_oil()
	_finish()


func _connect() -> bool:
	var err := Net.connect_to_server("127.0.0.1", port, NetProtocol.INTENT_REGISTER,
		role, PASSWORD)
	if err != OK:
		_fail("connect", "could not dial: %d" % err)
		return false
	if not await _await_signal(Hub.welcomed, 25.0):
		_fail("welcome", "never got past the handshake")
		return false
	return true


func _host_room() -> bool:
	var room_mode := NetSession.MODE_RACE if mode == "race" else NetSession.MODE_COOP
	Hub.ask(&"request_create", ["shared room", room_mode, 4, "",
		String(Game.selected_character)])
	if not await _await_signal(Hub.room_changed, 12.0):
		_fail("room", "never got into a room: %s" % ", ".join(_notices))
		return false
	# Wait for the mate rather than for a clock.
	var joined := await _await_condition(func() -> bool:
		return (Hub.current_room.get("members", []) as Array).size() >= 2, 20.0)
	if not joined:
		_fail("mate", "nobody joined the room")
		return false
	Hub.ask(&"request_start")
	return await _await_world()


func _join_room() -> bool:
	Hub.ask(&"request_rooms")
	var listed := await _await_condition(func() -> bool:
		return not Hub.room_listing.is_empty(), 15.0)
	if not listed:
		_fail("listing", "the host's room never appeared")
		return false
	var room_id := int((Hub.room_listing[0] as Dictionary).get("id", 0))
	Hub.ask(&"request_join", [room_id, "", String(Game.selected_character)])
	return await _await_world()


func _await_world() -> bool:
	if not await _await_condition(func() -> bool: return _world() != null, 20.0):
		_fail("start", "the run never began: %s" % ", ".join(_notices))
		return false
	return true


func _check_each_other() -> void:
	var world := _world()
	# Let both machines build their worlds and settle on the pad.
	await _wait(2.0)
	_expect("two_avatars", world.players.size(), 2)
	var mine: CharacterBody2D = world.players.get(Game.local_peer_id)
	var theirs: CharacterBody2D = null
	for peer_id: int in world.players:
		if peer_id != Game.local_peer_id:
			theirs = world.players[peer_id]
	if mine == null or theirs == null:
		_fail("avatars", "missing an avatar")
		return
	var their_start := theirs.global_position
	var my_start := mine.global_position
	var attack_path: String = theirs.character.attack_scene.resource_path
	world.child_entered_tree.connect(func(node: Node) -> void:
		if node.scene_file_path == attack_path and node.get(&"_player") == theirs:
			_strikes_seen += 1)

	# Walk, honestly — in hops the movement guard accepts — and swing on the way.
	mine.has_attack = true
	mine.flying = true
	var walked := 0.0
	while walked < WALK:
		mine.global_position += Vector2(30.0, -30.0)
		mine.velocity = Vector2.ZERO
		walked += 30.0
		if mine.strike_cd_timer.is_stopped():
			mine._try_strike()
		await _wait(0.1)
	# And hold still long enough for the other side's last packets to arrive.
	await _wait(3.0)
	# Our own avatar is ours alone. The echo goes to everyone BUT its owner; if it
	# ever reached us too, the server's copy — a few packets behind — would keep
	# dragging us back to where we were.
	var mine_moved := mine.global_position.distance_to(my_start)
	mine.flying = false

	var moved := theirs.global_position.distance_to(their_start)
	_say("their_avatar_moved", "%.0f px" % moved)
	_say("their_strikes_seen", str(_strikes_seen))
	_expect("sees_the_other_climber_move", moved >= MOVED_AT_LEAST, true)
	_expect("sees_the_other_climber_swing", _strikes_seen >= 1, true)
	_say("own_avatar_moved", "%.0f px" % mine_moved)
	_expect("own_avatar_not_echoed_back", absf(mine_moved - WALK * sqrt(2.0)) < 5.0, true)


## Oil across a real dedicated server, where the three opinions a pick-up needs
## live on three different machines: the SERVER moves the canister and sees who
## touched it, the spawner mirrors it to a room neither client is the authority
## of, and the HEART is added by the client that owns the avatar.
##
## The net probe cannot stand in for this. There the host is a player and the
## authority at once; here the authority has no avatar and is a member of no
## room — the arrangement that once left every client unable to kill anything
## while a peer-to-peer session looked perfect.
##
## Both sides go one heart down on their own machine (the only machine that may),
## the host — who is the server's owner, having registered first — asks the
## server for a canister each, and each side must end up whole again.
func _check_oil() -> void:
	var world := _world()
	if world == null:
		_fail("oil", "no world to pick anything up in")
		return
	var mine: CharacterBody2D = world.players.get(Game.local_peer_id)
	var pickups := world.get_node_or_null("Pickups") as DropDirector
	if mine == null or pickups == null:
		_fail("oil", "missing the avatar or the pickups container")
		return
	mine.health = mine.max_health - 1
	var seen := [false]
	pickups.child_entered_tree.connect(func(_node: Node) -> void: seen[0] = true)

	if role == "host":
		# Long enough for the mate to be a heart down too, and for both healths
		# to have reached the server.
		await _wait(2.0)
		Hub.ask(&"run_command", ["room oil %d" % int(Hub.current_room.get("id", 0))])

	var healed := await _await_condition(
		func() -> bool: return mine.health == mine.max_health, 15.0)
	_expect("oil_canister_mirrored_here", seen[0], true)
	_expect("oil_heart_added_on_own_machine", healed, true)
	var cleared := await _await_condition(func() -> bool: return pickups.alive() == 0, 15.0)
	_expect("oil_canisters_gone", cleared, true)
	# Hold on while the other side finishes: quitting first drops the room.
	await _wait(3.0)


## A dash-stomp on a rival's head, across a real dedicated server.
##
## The stomp is resolved where every contact in a race is: on the ATTACKER's
## machine, which sees the rival's puppet under its feet. The heart is taken on
## the VICTIM's, which is the only machine that may write that health. Those are
## two clients, and on a dedicated server two clients have no connection — so the
## message has to go through the server, which checks it and passes it on.
##
## What is measured is a heart lost on the victim's own machine BY A MESSAGE —
## counted only when `take_damage` runs inside an RPC, which is what
## `get_remote_sender_id()` being non-zero says. Not the attacker's rebound (that
## is local and happens whether or not the hit travelled anywhere), not the
## victim's puppet on the attacker's screen (health lives with the owner), and
## not simply "health went down": the first version of this check counted any
## lost heart, and passed against the broken build because an enemy at the
## bottom of the pit wandered into the victim and took one locally. The only
## remote harm a climber standing still in a race can receive is this stomp.
##
## Run with the stomp sent the old way, `stomped_the_rival` still passes and
## `stomp_heart_arrived_on_own_machine` fails — which is exactly the bug: the
## attacker bounced, the rival lost nothing.
##
##   host  climbs above the mate, hovers long enough for the server to see it
##         there (the server will not pass on a stomp from across the pit), then
##         dives — STOMPS_LANDED times, further apart than a hit's invincibility,
##         so a heart an enemy took a moment earlier cannot swallow every one.
##   mate  stands on the pad and waits for a heart to arrive over the wire.
func _check_rival_stomp() -> void:
	var world := _world()
	await _wait(2.0)
	var mine: CharacterBody2D = world.players.get(Game.local_peer_id)
	var theirs: CharacterBody2D = null
	for peer_id: int in world.players:
		if peer_id != Game.local_peer_id:
			theirs = world.players[peer_id]
	if mine == null or theirs == null:
		_fail("avatars", "missing an avatar")
		return
	_expect("race_room", world.session.is_versus(), true)

	if role == "mate":
		# The bottom of the pit is busy, and an enemy that takes the last of a
		# climber's hearts leaves a body the stomp can no longer reach. Health is
		# this machine's to write, so the probe gives itself enough to outlast them.
		mine.health = 50
		var hearts := {"wire": 0, "local": 0}
		mine.player_damaged.connect(func(_health: int) -> void:
			# player_damaged is emitted from inside take_damage, so while it runs
			# the sender of the RPC that called it — if any — is still current.
			var from := multiplayer.get_remote_sender_id()
			hearts["wire" if from != 0 else "local"] += 1
			_say("victim_lost_a_heart", "from peer %d" % from))
		var arrived := await _await_condition(func() -> bool: return hearts["wire"] > 0, 40.0)
		_say("victim_hearts", "%d over the wire, %d locally" % [hearts["wire"], hearts["local"]])
		_expect("stomp_heart_arrived_on_own_machine", arrived, true)
		# Hold on while the host finishes: quitting first drops the room.
		await _wait(15.0)
		return

	var landed := 0
	for attempt in STOMPS_LANDED * 2:
		await _hop_to(mine, theirs.global_position + Vector2(0.0, -STOMP_FROM))
		# Long enough for our position to reach the server, which judges the
		# stomp against its own picture of where the two of us are.
		await _wait(1.0)
		mine.flying = false
		mine.dashing_down = true
		mine.velocity = Vector2(0.0, PLAYER_SCRIPT.DASH_SPEED)
		# The rebound is the attacker's own evidence that it landed on a head.
		if await _await_condition(func() -> bool: return mine.velocity.y < 0.0, 2.0):
			landed += 1
		else:
			_say("stomp_attempt_missed", str(attempt + 1))
		if landed >= STOMPS_LANDED:
			break
		# Past the victim's invincibility, so the next one can land.
		await _wait(1.5)
	_say("stomps_landed", str(landed))
	_expect("stomped_the_rival", landed > 0, true)
	await _wait(3.0)


## How far above the rival's head the host hovers before diving.
const STOMP_FROM: float = 220.0
## How many times the host comes down on the mate's head.
const STOMPS_LANDED: int = 3
const PLAYER_SCRIPT := preload("res://scripts/player.gd")


## Fly an avatar to `target` in hops the movement guard accepts, and leave it
## hovering there.
func _hop_to(avatar: CharacterBody2D, target: Vector2) -> void:
	avatar.flying = true
	avatar.dashing_down = false
	while avatar.global_position.distance_to(target) > 1.0:
		avatar.global_position = avatar.global_position.move_toward(target, 30.0)
		avatar.velocity = Vector2.ZERO
		for i in 6:
			await get_tree().physics_frame
	avatar.velocity = Vector2.ZERO


func _world() -> Node:
	for child in get_tree().root.get_children():
		if child.is_in_group(NetSession.HOST_GROUP):
			return child
	return null


func _await_signal(sig: Signal, timeout: float) -> bool:
	var fired := [false]
	var on_fire := func(_a: Variant = null) -> void: fired[0] = true
	sig.connect(on_fire, CONNECT_ONE_SHOT)
	var ok := await _await_condition(func() -> bool: return fired[0], timeout)
	if sig.is_connected(on_fire):
		sig.disconnect(on_fire)
	return ok


## Counted in physics frames, never wall-clock — see CLAUDE.md §5.
func _await_condition(test: Callable, timeout: float) -> bool:
	for i in int(timeout * Engine.physics_ticks_per_second):
		if test.call():
			return true
		await get_tree().physics_frame
	return test.call()


func _wait(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _say(what: String, value: String) -> void:
	print("PROBE %s %s" % [what, value])


func _expect(what: String, got: Variant, wanted: Variant) -> void:
	if got == wanted:
		_say(what, "ok")
	else:
		_fail(what, "got %s, wanted %s" % [str(got), str(wanted)])


func _fail(what: String, why: String) -> void:
	failures += 1
	print("PROBE FAIL %s — %s" % [what, why])


func _finish() -> void:
	print("PROBE %s %s" % [role, "PASSED" if failures == 0 else "FAILED"])
	get_tree().quit(0 if failures == 0 else 1)
