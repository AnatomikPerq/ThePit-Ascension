extends GdUnitTestSuite
## How the avatar answers the jump button and the burst sideways.
##
## Three promises, and each one is here because breaking it is silent:
##
## - a TAP is a hop and a HOLD is the whole jump — but only for a jump that came
##   from the button. A trampoline, a stomp rebound and every suite that calls
##   `_try_jump()` directly still get the full height, because the cut is armed
##   by the input path and by nothing else;
## - a jump pressed a moment BEFORE the ground is there still happens when it
##   is, and one pressed long before is forgotten;
## - the air dash holds its height, is spent once per time off the ground, and
##   is handed back by landing or by coming down on something's head.
##
## Driven through the real Input singleton rather than by poking state, because
## the thing under test IS the input path. Every case releases what it pressed.
##
## Physics frames, never wall-clock — see docs/TESTING.md.

const PLAYER_SCENE: PackedScene = preload("res://scenes/Player.tscn")
const PLATFORM_SCENE: PackedScene = preload("res://scenes/Platform.tscn")
const ROSTER: CharacterRoster = preload("res://data/characters/roster.tres")

const ACTIONS: Array[StringName] = [&"jump", &"air_dash", &"move_left", &"move_right"]

## Where the top of the test floor is. The platform is 32 thick and the avatar's
## box is 64 tall, so standing on it puts the avatar's origin 32 above this.
const FLOOR_TOP: float = 400.0

var _root: Node2D


func before_test() -> void:
	Game.new_run()
	_root = Node2D.new()
	add_child(_root)


func after_test() -> void:
	for action in ACTIONS:
		Input.action_release(action)
	if is_instance_valid(_root):
		_root.free()


func _step(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame


func _floor() -> void:
	# Several blocks wide, so a burst along it stays on it.
	for i in range(-6, 7):
		var slab: StaticBody2D = PLATFORM_SCENE.instantiate()
		slab.position = Vector2(i * 64.0, FLOOR_TOP + 16.0)
		_root.add_child(slab)


## Position before add_child, the way World spawns everything.
func _avatar(at: Vector2, id: StringName = &"cyn") -> CharacterBody2D:
	var avatar: CharacterBody2D = PLAYER_SCENE.instantiate()
	avatar.character = ROSTER.by_id(id)
	avatar.position = at
	_root.add_child(avatar)
	return avatar


func _standing_avatar() -> CharacterBody2D:
	_floor()
	var avatar := _avatar(Vector2(0, FLOOR_TOP - 34.0))
	await _step(6)
	assert_bool(avatar.is_on_floor()).override_failure_message(
		"the harness is wrong: the avatar never settled on the test floor").is_true()
	return avatar


## How far above its starting height an avatar gets, holding the button for
## `hold_frames` physics frames (0 = never pressed, call the jump directly).
func _apex(avatar: CharacterBody2D, hold_frames: int) -> float:
	var start_y := avatar.global_position.y
	var best := 0.0
	if hold_frames > 0:
		Input.action_press(&"jump")
	else:
		avatar._try_jump()
	for i in 90:
		await get_tree().physics_frame
		if hold_frames > 0 and i == hold_frames:
			Input.action_release(&"jump")
		best = maxf(best, start_y - avatar.global_position.y)
		if i > 4 and avatar.is_on_floor():
			break
	Input.action_release(&"jump")
	return best


# ── Jump height ─────────────────────────────────────────────────────────────
func test_a_tap_is_a_hop_and_a_hold_is_the_whole_jump() -> void:
	var avatar := await _standing_avatar()
	var full: float = absf(avatar.jump_force()) ** 2 / (2.0 * float(avatar.GRAVITY))

	var held := await _apex(avatar, 80)
	assert_float(held).override_failure_message(
		"holding the button must give the whole jump (%.0f px), got %.0f" % [full, held]) \
		.is_between(full * 0.93, full * 1.03)

	await _step(10)
	var tapped := await _apex(avatar, 1)
	assert_float(tapped).override_failure_message(
		"a one-frame tap went %.0f px of a %.0f px jump — it should be a hop" % [tapped, full]) \
		.is_between(full * 0.1, full * 0.5)


## The cut belongs to the button. A jump started by code — which is how every
## other suite measures jump height, and how nothing in the game does — must be
## exactly as high as it always was with no button held at all.
func test_a_jump_nobody_pressed_for_is_never_cut() -> void:
	var avatar := await _standing_avatar()
	var full: float = absf(avatar.jump_force()) ** 2 / (2.0 * float(avatar.GRAVITY))
	var got := await _apex(avatar, 0)
	assert_float(got).is_between(full * 0.93, full * 1.03)


## A rebound is not a jump: letting go of the button on the way up off an
## enemy's head must not cut it short.
func test_a_rebound_is_not_cut_by_releasing_the_button() -> void:
	var avatar := await _standing_avatar()
	Input.action_press(&"jump")
	await _step(2)
	avatar.rebound(-900.0)
	Input.action_release(&"jump")
	await _step(2)
	assert_float(avatar.velocity.y).override_failure_message(
		"a rebound of 900 was cut the moment the jump button was released") \
		.is_less(-700.0)


# ── Jump buffer ─────────────────────────────────────────────────────────────
func test_a_jump_pressed_just_before_landing_still_happens() -> void:
	_floor()
	var avatar := _avatar(Vector2(0, FLOOR_TOP - 34.0 - 150.0))
	# Fall until the floor is a few frames away, then press. Cyn has one jump
	# and it is spent by being airborne, so this press cannot be an air jump.
	var pressed := false
	var jumped := false
	for i in 120:
		await get_tree().physics_frame
		var gap := (FLOOR_TOP - 32.0) - avatar.global_position.y
		if not pressed and avatar.velocity.y > 0.0 and gap < 40.0:
			assert_bool(avatar.is_on_floor()).is_false()
			Input.action_press(&"jump")
			pressed = true
		elif pressed and avatar.velocity.y < -1000.0:
			jumped = true
			break
	assert_bool(pressed).override_failure_message(
		"the harness is wrong: the avatar never got close to the floor").is_true()
	assert_bool(jumped).override_failure_message(
		"a jump pressed a few frames before landing was swallowed").is_true()


func test_a_press_long_before_landing_is_forgotten() -> void:
	_floor()
	var avatar := _avatar(Vector2(0, FLOOR_TOP - 34.0 - 900.0))
	await _step(3)
	Input.action_press(&"jump")
	await _step(2)
	Input.action_release(&"jump")
	var left_floor_again := false
	var landed := false
	for i in 240:
		await get_tree().physics_frame
		if avatar.is_on_floor():
			landed = true
		elif landed and avatar.velocity.y < -500.0:
			left_floor_again = true
	assert_bool(landed).is_true()
	assert_bool(left_floor_again).override_failure_message(
		"a press from the top of a long fall was still honoured on landing").is_false()


# ── Air dash ────────────────────────────────────────────────────────────────
func test_the_burst_needs_the_upgrade() -> void:
	var avatar := _avatar(Vector2(0, -3000))
	await _step(3)
	Input.action_press(&"air_dash")
	await _step(2)
	assert_bool(avatar.air_dashing).is_false()


func test_the_burst_holds_its_height_and_covers_ground() -> void:
	var avatar := _avatar(Vector2(0, -3000))
	avatar.has_air_dash = true
	await _step(3)
	var from := avatar.global_position
	Input.action_press(&"air_dash")
	await _step(2)
	assert_bool(avatar.air_dashing).is_true()
	var mid_y := avatar.global_position.y
	await _step(8)
	assert_float(avatar.global_position.y).override_failure_message(
		"a burst sideways must hold its height while it lasts") \
		.is_equal_approx(mid_y, 1.0)
	# Out the other side: the whole burst is AirDashTimer long.
	await _step(30)
	assert_bool(avatar.air_dashing).is_false()
	var expected: float = avatar.AIR_DASH_SPEED * avatar.air_dash_timer.wait_time
	assert_float(avatar.global_position.x - from.x).override_failure_message(
		"facing right, the burst should carry about %.0f px" % expected) \
		.is_between(expected * 0.8, expected * 1.2)


func test_the_burst_goes_where_she_is_steering() -> void:
	var avatar := _avatar(Vector2(0, -3000))
	avatar.has_air_dash = true
	await _step(3)
	Input.action_press(&"move_left")
	Input.action_press(&"air_dash")
	await _step(6)
	assert_float(avatar.velocity.x).is_less(-1000.0)


func test_one_burst_per_time_off_the_ground() -> void:
	var avatar := _avatar(Vector2(0, -6000))
	avatar.has_air_dash = true
	await _step(3)
	Input.action_press(&"air_dash")
	await _step(2)
	Input.action_release(&"air_dash")
	assert_bool(avatar.air_dashing).is_true()
	# Past the cooldown, still in the air.
	avatar.air_dash_cd_timer.stop()
	avatar.air_dash_timer.stop()
	await _step(3)
	Input.action_press(&"air_dash")
	await _step(2)
	Input.action_release(&"air_dash")
	assert_bool(avatar.air_dashing).override_failure_message(
		"a second burst without touching anything is hovering, not a dash").is_false()

	# Coming down on something's head hands it back.
	avatar.rebound(-600.0)
	await _step(2)
	Input.action_press(&"air_dash")
	await _step(2)
	assert_bool(avatar.air_dashing).override_failure_message(
		"a stomp rebound must hand the burst back").is_true()


func test_the_burst_reports_its_cooldown_and_a_passive_upgrade_has_none() -> void:
	var avatar := _avatar(Vector2(0, -3000))
	avatar.has_air_dash = true
	await _step(3)
	assert_float(avatar.cooldown_left(UpgradeDef.Effect.AIR_DASH)).is_equal(0.0)
	Input.action_press(&"air_dash")
	await _step(2)
	assert_float(avatar.cooldown_left(UpgradeDef.Effect.AIR_DASH)).is_greater(0.5)
	assert_float(avatar.cooldown_left(UpgradeDef.Effect.EXTRA_JUMP)).is_equal(0.0)
	assert_float(avatar.cooldown_left(UpgradeDef.Effect.MAX_HP)).is_equal(0.0)


## Every climber has the burst in their pool, and it is the same upgrade.
func test_every_climber_can_earn_the_burst() -> void:
	for character: CharacterDef in ROSTER.characters:
		var found := false
		for upgrade in character.upgrades:
			if upgrade.effect == UpgradeDef.Effect.AIR_DASH:
				found = true
		assert_bool(found).override_failure_message(
			"%s has no AIR_DASH in the upgrade pool" % character.id).is_true()
