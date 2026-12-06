extends GdUnitTestSuite
## The whole game from a pad, and every hint naming the device in the player's
## hands.
##
## Nobody can plug a pad into a test run, so this holds the parts a pad would
## exercise that are not the pad itself: that every action somebody needs has a
## pad binding at all, that the hints switch device and switch back, that the
## railgun reads the stick when the pad is in charge, and that the spectator's
## stick does not spin through the roster. Whether the buttons FEEL right is a
## question for somebody holding one.
##
## The device is switched through the real `InputDevice` autoload, because that
## is what every hint asks; after_test always hands it back to the keyboard, or
## the next suite would see pad names where it expects key names.

const ROSTER: CharacterRoster = preload("res://data/characters/roster.tres")
const PLAYER_SCENE: PackedScene = preload("res://scenes/Player.tscn")
const CONTROL_ROW: PackedScene = preload("res://scenes/ui/ControlRow.tscn")

## Everything a player needs to climb, fight, pick somebody up, choose an
## upgrade, watch, and get out. The three keyboard-only actions are debug and
## operator tools, and music has a menu toggle of its own.
const PLAYER_FACING: Array[StringName] = [
	&"move_left", &"move_right", &"move_up", &"move_down",
	&"jump", &"dash_down", &"attack", &"attack_alt", &"shockwave", &"air_dash",
	&"pause", &"restart", &"revive",
	&"upgrade_1", &"upgrade_2", &"upgrade_3",
	&"spectate_toggle", &"spectate_zoom_in", &"spectate_zoom_out",
	&"aim_left", &"aim_right", &"aim_up", &"aim_down",
	&"ui_accept", &"ui_cancel",
]

var _root: Node2D
var _held: Array[StringName] = []


func before_test() -> void:
	Game.new_run()
	_root = Node2D.new()
	add_child(_root)


func after_test() -> void:
	for action in _held:
		Input.action_release(action)
	_held.clear()
	_tracker().set_pad(false)
	if is_instance_valid(_root):
		_root.free()


func _tracker() -> DeviceTracker:
	var tracker := DeviceTracker.active()
	assert_object(tracker).override_failure_message(
		"the InputDevice autoload is missing — every hint would be stuck on the keyboard"
	).is_not_null()
	return tracker


func _press(action: StringName, strength: float = 1.0) -> void:
	Input.action_press(action, strength)
	_held.append(action)


func _pad_button(index: JoyButton) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.button_index = index
	event.pressed = true
	return event


func _stick(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = value
	return event


func _key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	return event


# ── The bindings ────────────────────────────────────────────────────────────
func test_every_player_facing_action_has_a_pad_binding() -> void:
	for action in PLAYER_FACING:
		assert_bool(InputMap.has_action(action)) \
			.override_failure_message("'%s' is not in the InputMap" % action).is_true()
		var on_pad := false
		for event in InputMap.action_get_events(action):
			on_pad = on_pad or KeyNames.is_pad_event(event)
		assert_bool(on_pad) \
			.override_failure_message("'%s' cannot be done from a gamepad" % action).is_true()


## The pad was added beside the keyboard, not over it.
func test_the_keyboard_and_mouse_bindings_are_still_there() -> void:
	var kb := KeyNames.Device.KEYBOARD
	assert_array(Array(KeyNames.of_action(&"attack", kb))).contains(["Z", "LMB"])
	assert_array(Array(KeyNames.of_action(&"attack_alt", kb))).contains(["RMB", "X"])
	assert_array(Array(KeyNames.of_action(&"jump", kb))).contains(["SPACE"])
	assert_array(Array(KeyNames.of_action(&"air_dash", kb))).contains(["SHIFT"])
	assert_array(Array(KeyNames.of_action(&"pause", kb))).contains(["ESC"])


# ── The names ───────────────────────────────────────────────────────────────
func test_key_names_follow_the_device_in_use() -> void:
	assert_str(KeyNames.first(&"jump")).is_equal("SPACE")
	assert_str(KeyNames.hint(&"attack")).is_equal("LMB")
	assert_str(KeyNames.hint(&"attack_alt")).is_equal("RMB")

	_tracker().set_pad(true)
	assert_str(KeyNames.first(&"jump")).is_equal("A")
	assert_str(KeyNames.hint(&"attack")).is_equal("X")
	assert_str(KeyNames.hint(&"attack_alt")).is_equal("Y")
	assert_str(KeyNames.first(&"pause")).is_equal("START")
	assert_str(KeyNames.first(&"revive")).is_equal("LB")
	assert_str(KeyNames.first(&"dash_down")).is_equal("LS ↓")
	assert_array(Array(KeyNames.of_action(&"attack"))) \
		.override_failure_message("no keyboard name may leak into a pad's list") \
		.is_equal(["X", "RT"])

	_tracker().set_pad(false)
	assert_str(KeyNames.first(&"jump")).is_equal("SPACE")


## A key the pad has no binding for is still a true hint; a blank cap is not.
func test_a_keyboard_only_action_still_names_its_key_on_a_pad() -> void:
	_tracker().set_pad(true)
	assert_str(KeyNames.first(&"toggle_flight")).is_equal("F")
	assert_str(KeyNames.first(&"toggle_flight", KeyNames.Device.PAD)) \
		.override_failure_message("asking for the pad strictly must not fall back") \
		.is_empty()


func test_four_ways_of_one_stick_read_as_the_stick() -> void:
	var moves: Array[StringName] = [&"move_up", &"move_left", &"move_down", &"move_right"]
	assert_str(KeyNames.together(moves, KeyNames.Device.PAD)).is_equal("LS")
	assert_str(KeyNames.together(moves, KeyNames.Device.KEYBOARD)).is_equal("WASD")


func test_an_upgrade_names_its_button_for_the_device_in_use() -> void:
	var strike: UpgradeDef = null
	for def in ROSTER.by_id(&"cyn").upgrades:
		if def.effect == UpgradeDef.Effect.ATTACK:
			strike = def
	assert_object(strike).is_not_null()
	assert_str(strike.key_hint).is_equal("LMB")
	_tracker().set_pad(true)
	assert_str(strike.key_hint).is_equal("X")


func test_the_controls_list_redraws_when_the_device_changes() -> void:
	var row: ControlRow = CONTROL_ROW.instantiate()
	row.actions = [&"jump"] as Array[StringName]
	row.title = "JUMP"
	_root.add_child(row)
	assert_array(Array(row.shown_keys())).contains(["SPACE"])
	_tracker().set_pad(true)
	assert_array(Array(row.shown_keys())).is_equal(["A"])
	_tracker().set_pad(false)
	assert_array(Array(row.shown_keys())).contains(["SPACE"])


# ── The tracker ─────────────────────────────────────────────────────────────
func test_the_tracker_switches_on_meaningful_input_only() -> void:
	var tracker := DeviceTracker.new()
	_root.add_child(tracker)
	var flips: Array[bool] = []
	tracker.changed.connect(func(pad: bool) -> void: flips.append(pad))

	# A drifting stick, inside every dead zone, is a pad lying on the desk.
	tracker._input(_stick(JOY_AXIS_LEFT_X, 0.1))
	assert_bool(tracker.pad).is_false()
	tracker._input(_pad_button(JOY_BUTTON_A))
	assert_bool(tracker.pad).is_true()

	# An elbow on the mouse is not somebody picking it up.
	var nudge := InputEventMouseMotion.new()
	nudge.relative = Vector2(1.0, 0.0)
	tracker._input(nudge)
	assert_bool(tracker.pad).is_true()
	tracker._input(_key(KEY_SPACE))
	assert_bool(tracker.pad).is_false()

	# A stick pushed past a dead zone is the pad as surely as a button.
	tracker._input(_stick(JOY_AXIS_LEFT_X, 0.9))
	assert_bool(tracker.pad).is_true()
	assert_array(flips).is_equal([true, false, true])


# ── The railgun's aim ───────────────────────────────────────────────────────
func _armed_uzi() -> Node2D:
	var uzi := PLAYER_SCENE.instantiate()
	uzi.character = ROSTER.by_id(&"uzi")
	uzi.peer_id = Game.local_peer_id
	_root.add_child(uzi)
	uzi.has_ranged = true
	return uzi.weapon


func test_on_a_pad_the_railgun_aims_with_the_right_stick() -> void:
	var gun := _armed_uzi()
	var uzi: Node = gun.player
	_tracker().set_pad(true)
	gun.alt_pressed()
	assert_bool(bool(uzi.aiming)).is_true()

	_press(&"aim_left")
	assert_vector(gun.aim_input()).is_equal_approx(Vector2.LEFT, Vector2(0.01, 0.01))
	gun._process(0.0)
	assert_float(absf(angle_difference(float(uzi.aim_angle), PI))).is_less(0.01)
	assert_bool(bool(uzi.facing_right)) \
		.override_failure_message("she faces where the stick aims").is_false()

	# Let go: the aim stands where it was rather than swinging back to the right.
	Input.action_release(&"aim_left")
	assert_vector(gun.aim_input()).is_equal(Vector2.ZERO)
	gun._process(0.0)
	assert_float(absf(angle_difference(float(uzi.aim_angle), PI))).is_less(0.01)

	_press(&"aim_up")
	gun._process(0.0)
	assert_float(absf(angle_difference(float(uzi.aim_angle), -PI * 0.5))).is_less(0.01)


## A stick inside its dead zone is a stick at rest.
func test_a_drifting_stick_does_not_move_the_aim() -> void:
	var gun := _armed_uzi()
	_tracker().set_pad(true)
	_press(&"aim_right", 0.2)
	assert_vector(gun.aim_input()).is_equal(Vector2.ZERO)


## Drawn with the stick at rest while she walks left: the gun comes out pointing
## where she is going, not at whatever was last aimed at behind her.
func test_drawn_on_a_pad_with_the_stick_at_rest_it_points_ahead() -> void:
	var gun := _armed_uzi()
	var uzi: Node = gun.player
	uzi.aim_angle = 0.0
	uzi.facing_right = false
	_tracker().set_pad(true)
	gun.alt_pressed()
	gun._process(0.0)
	assert_float(absf(angle_difference(float(uzi.aim_angle), PI))).is_less(0.01)
	assert_bool(bool(uzi.facing_right)).is_false()


# ── Watching ────────────────────────────────────────────────────────────────
## Holding the stick over sends a stream of motion events, each one "pressed".
## It must switch climber once per lean, not once per event.
func test_the_spectators_stick_switches_once_per_lean() -> void:
	var world_script := GDScript.new()
	world_script.source_code = "extends Node\nvar players := {}\n"
	world_script.reload()
	var world: Node = world_script.new()
	_root.add_child(world)
	for peer in [1, 2, 3]:
		var avatar := CharacterBody2D.new()
		_root.add_child(avatar)
		world.players[peer] = avatar
	var cam := SpectatorCam.new()
	_root.add_child(cam)
	var camera := Camera2D.new()
	_root.add_child(camera)
	cam.begin(world, camera, Vector2.ZERO)
	assert_object(cam.target).is_same(world.players[1])

	for value in [0.5, 0.8, 1.0, 0.9]:
		cam._unhandled_input(_stick(JOY_AXIS_LEFT_X, value))
	assert_object(cam.target).override_failure_message(
		"one lean of the stick went past more than one climber").is_same(world.players[2])

	cam._unhandled_input(_stick(JOY_AXIS_LEFT_X, 0.0))
	cam._unhandled_input(_stick(JOY_AXIS_LEFT_X, 1.0))
	assert_object(cam.target).is_same(world.players[3])
	cam._unhandled_input(_stick(JOY_AXIS_LEFT_X, -1.0))
	assert_object(cam.target).is_same(world.players[2])
	cam.end()


func test_the_spectators_line_names_the_pads_buttons_on_a_pad() -> void:
	var cam := SpectatorCam.new()
	_root.add_child(cam)
	cam.free_cam = true
	assert_str(cam.status_text()).contains("WASD").contains("TAB")
	_tracker().set_pad(true)
	assert_str(cam.status_text()).contains("LS").contains("Y").contains("LB/RB")
