extends GdUnitTestSuite
## Mode semantics of the shared-run ending. The two-instance net probe
## (tools/run_net_probe.sh) proves the transport — same world, mirrored
## enemies, replicated score; this suite pins what the ending MEANS:
## co-op is a shared victory, a race has exactly one winner.
##
## The mode is set on the WORLD's session rather than on `Net`, and that is the
## contract, not a detail of the test. A dedicated server runs a race in one room
## and a co-op climb in the next out of one process, so "which mode is this" stopped
## being a fact about the machine the moment rooms existed — a world that asked the
## Net autoload would give both rooms whichever answer was written last.

var _w: Node


func before_test() -> void:
	# Pin the climber: these assertions are about hearts and upgrade pools, and
	# the character is otherwise whatever this machine last played.
	Game.selected_character = &"cyn"
	_w = load("res://scenes/World.tscn").instantiate()
	_w.world_seed = 1
	add_child(_w)


func after_test() -> void:
	Net.mode = Net.Mode.COOP
	if is_instance_valid(_w):
		_w.free()
	Game.new_run()


## Put the world in a live session of the given mode. Applied after _ready() on
## purpose: the roster these tests want is the solo one an inactive session
## builds, and only the ending is under test.
func _in_session(mode: int) -> void:
	_w.session.active = true
	_w.session.mode = mode


func test_coop_end_is_a_shared_victory() -> void:
	_in_session(Net.Mode.COOP)
	_w._end_session(999) # somebody else reached the surface
	assert_bool(_w.victory_screen.visible) \
		.override_failure_message("co-op: everyone should see the victory screen").is_true()
	assert_bool(_w.game_over_screen.visible).is_false()
	assert_str(_w.victory_screen.headline.text) \
		.contains("PLAYER 999 REACHED THE SURFACE FIRST")


func test_race_loss_shows_race_over_not_victory() -> void:
	_in_session(Net.Mode.RACE)
	_w._end_session(999)
	assert_bool(_w.game_over_screen.visible) \
		.override_failure_message("race: a loser must not see the victory screen").is_true()
	assert_bool(_w.victory_screen.visible).is_false()
	assert_str(_w.game_over_screen.get_node("Title").text).is_equal("RACE OVER")
	assert_str(_w.game_over_screen.headline.text).contains("PLAYER 999 WON THE RACE")


func test_race_winner_sees_victory() -> void:
	_in_session(Net.Mode.RACE)
	_w._end_session(Game.local_peer_id)
	assert_bool(_w.victory_screen.visible).is_true()
	assert_bool(_w.game_over_screen.visible).is_false()


## A dedicated server's room manager listens for this and nothing else. Without
## it a finished room stays "running" for the rest of the server's life: it never
## returns to its lobby, and nobody in it can start another climb.
func test_the_end_of_a_run_is_announced() -> void:
	var heard := [0]
	_w.run_ended.connect(func() -> void: heard[0] += 1)
	_in_session(Net.Mode.COOP)
	_w._end_session(999)
	assert_int(heard[0]) \
		.override_failure_message("nothing told the room that its run had ended") \
		.is_equal(1)


func test_a_wipe_is_announced_the_same_way() -> void:
	var heard := [0]
	_w.run_ended.connect(func() -> void: heard[0] += 1)
	_in_session(Net.Mode.COOP)
	_w._end_session_wiped()
	assert_int(heard[0]).is_equal(1)
	# Twice must not announce twice — the room would return to its lobby, and
	# then be told to again.
	_w._end_session_wiped()
	assert_int(heard[0]).is_equal(1)


func test_session_end_stops_the_simulation() -> void:
	_w._end_session(999)
	assert_bool(_w._should_simulate()) \
		.override_failure_message("enemies must stop spawning once the run is decided").is_false()


# ── Relaying a message to an avatar's owner ─────────────────────────────────
## Room 4 on a dedicated server, peers 2 and 3 in it. The server — peer 1 — is
## not a member, which is what makes it the relay.
func _server_room() -> NetSession:
	var s := NetSession.new()
	s.active = true
	s.mode = NetSession.MODE_RACE
	s.room_id = 4
	s.peers = [2, 3] as Array[int]
	return s


## The one case the server passes on: a client of the room, about another member.
func test_the_server_relays_a_member_to_another_member() -> void:
	var s := _server_room()
	assert_bool(s.relays_here(1)).is_true()
	assert_str(s.relay_refusal(1, 2, 3, &"remote_hurt", 1000)).is_empty()


## Only a dedicated server relays. A peer-to-peer host is a member of its own
## room and the engine already relays for it; a client relays for nobody.
func test_only_a_dedicated_server_relays() -> void:
	var s := _server_room()
	assert_str(s.relay_refusal(2, 3, 2, &"remote_hurt", 0)) \
		.override_failure_message("a client passed a message on").is_not_empty()
	var host := NetSession.new()
	host.active = true
	host.peers = [1, 2, 3] as Array[int]
	assert_bool(host.relays_here(1)) \
		.override_failure_message("a peer-to-peer host turned into a relay").is_false()
	var solo := NetSession.new()
	assert_bool(solo.relays_here(1)).is_false()


## Not a megaphone: nothing from outside the room, nothing for outside it, and
## nothing from the owner about itself.
func test_the_relay_refuses_strangers_and_owners() -> void:
	var s := _server_room()
	assert_str(s.relay_refusal(1, 9, 3, &"remote_hurt", 0)) \
		.override_failure_message("relayed for a peer in another room").contains("not in room")
	assert_str(s.relay_refusal(1, 2, 9, &"remote_hurt", 0)) \
		.override_failure_message("relayed to a peer in another room").contains("not in room")
	assert_str(s.relay_refusal(1, 3, 3, &"remote_hurt", 0)) \
		.override_failure_message("relayed an owner's message to itself").is_not_empty()
	assert_str(s.relay_refusal(1, 0, 3, &"remote_hurt", 0)).is_not_empty()
	assert_str(s.relay_refusal(1, 1, 3, &"remote_hurt", 0)).is_not_empty()


## One per sender per method per RELAY_MIN_GAP_TICKS — and a different sender,
## or a different message, is not held up by it.
func test_the_relay_is_rate_limited_per_sender() -> void:
	var s := _server_room()
	s._relayed_at["2:remote_hurt"] = 1000
	assert_str(s.relay_refusal(1, 2, 3, &"remote_hurt", 1001)).contains("too soon")
	assert_str(s.relay_refusal(1, 2, 3, &"remote_hurt",
		1000 + NetSession.RELAY_MIN_GAP_TICKS)).is_empty()
	assert_str(s.relay_refusal(1, 3, 2, &"remote_hurt", 1001)).is_empty()
	assert_str(s.relay_refusal(1, 2, 3, &"remote_oil", 1001)).is_empty()


## The owner's own copy always applies, and nothing is relayed or refused on its
## behalf: whom it believes is the RPC's business, exactly as before.
func test_the_owner_acts_on_its_own_avatar() -> void:
	var s := _server_room()
	var refused := [0]
	s.relay_refused.connect(func(_a: int, _b: StringName, _c: String) -> void: refused[0] += 1)
	var node := Node.new()
	add_child(node)
	assert_bool(s.relay_to_owner(node, &"remote_hurt")).is_true() # offline: we are peer 1, its owner
	node.set_multiplayer_authority(3)
	# Ours no longer, and with no socket there is no sender to relay for. The
	# refusal is reported because this machine is the room's relay.
	assert_bool(s.relay_to_owner(node, &"remote_hurt")).is_false()
	assert_int(refused[0]).is_equal(1)
	node.free()
