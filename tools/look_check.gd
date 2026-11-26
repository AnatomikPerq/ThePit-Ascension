extends Node
## How the pit LOOKS, depth by depth, for eyeballing:
##
##   godot --path . --fixed-fps 60 tools/look_check.tscn -- <out_dir> [stage ...]
##
## Stages, any number of them, all of them when none is named:
##
##   backdrop   scenes/fx/Backdrop.tscn on its own under a plain Camera2D, at
##              four ascents - which is exactly how the main menu would use it,
##              so this is also the check that it works with no World at all.
##   live       a real run at a fixed seed with Cyn parked at each depth and the
##              spawner left alone for a while: what a player actually sees.
##   lineup     the same depths with one of every threat placed BY HAND at least
##              600 px from her and frozen. This is the readability check: her
##              lamp does not reach any of them, so whatever shows is what the
##              ambient alone lets through. If a golem is hard to find in one of
##              these, the pit is too dark - raise WorldTheme.ambient_by_ascent.
##   fx         the things that are lit from inside, caught in the act: a blast,
##              a kill burst and its popup, Cyn's strike and shockwave, and - in
##              a second run as Uzi - a railgun shot. For judging what glows.
##   spectator  the pit from a spectator's camera at full zoom-out, at the
##              bottom, the middle and the mouth. This is the only camera that
##              sees past one copy of each backdrop texture and past the walls,
##              so it is where a gap in either would show.
##   fall       the camera's look-ahead, MEASURED: a long fall and a dive with
##              the level's collision switched off, printing where the view is
##              and where she is on the screen, and that the camera comes back
##              to rest exactly on its base offset.
##   cost       what the atmosphere costs: CPU and GPU milliseconds per frame
##              with it on and with it hidden, same frame otherwise.
##   ui         the HUD and the three overlays over a flat grey, once with HDR 2D
##              on and once with it off, and how far apart the two pictures are.
##              HDR blends in linear light, so translucent UI does not come out
##              the same; this says by how much instead of leaving it to be
##              argued about.
##
##   server     the one stage that runs --headless, and only when asked for by
##              name: a world built the way a dedicated server builds one
##              (`simulation_only`), checked for what that promises - the
##              atmosphere is off, nothing of it was freed, and the simulation
##              underneath is still running. Exits non-zero if not.
##
## NOT a gate and NOT deterministic - embers drift, the spawner rolls. It is the
## atmosphere's version of ui_check: something to look at after a change, not
## something to diff.
##
## Not headless: it needs a real renderer. Captures go through tools/lib/capture
## so they are what the window shows and not the linear buffer behind it.

const Capture := preload("res://tools/lib/capture.gd")

const SEED: int = 20260728
## Two per mood, bottom to top, and the last one under the mouth of the pit.
const DEPTHS: Array[float] = [15500.0, 13000.0, 11000.0, 9000.0, 7000.0, 5000.0,
		3000.0, 1100.0, 260.0]
const BACKDROP_ASCENTS: Array[float] = [0.05, 0.38, 0.62, 0.9]
## How long the spawner gets at each depth before the picture is taken.
const LIVE_FRAMES: int = 300
## Where the fall and cost stages happen: mid-pit, a long way from either end.
const TEST_DEPTH: float = 9000.0
## Where the effects are set off: the purple levels, dark enough to judge a glow.
const FX_DEPTH: float = 10600.0
const COST_FRAMES: int = 240
## Where the fall is measured from. Between two dividers' ledges, which reach
## 600 px in from each wall and leave the middle of the shaft open.
const FALL_FROM: float = 7200.0
## What the UI is laid over for the HDR comparison.
const UI_GREY := Color(0.25, 0.25, 0.25)
## How many frames the server stage waits for the first enemy before giving up.
const SERVER_PATIENCE: int = 3000

## One of everything that can hurt, and where it stands relative to the climber.
## All of it further than 600 px from her and inside the frame the camera gives
## (which looks 180 px above her).
const LINEUP: Array = [
	["res://scenes/Golem.tscn", Vector2(-700, -330)],
	["res://scenes/Slime.tscn", Vector2(-420, -520)],
	["res://scenes/Bomb.tscn", Vector2(-200, -570)],
	["res://scenes/Bat.tscn", Vector2(430, -500)],
	["res://scenes/Pursuer.tscn", Vector2(720, -260)],
	["res://scenes/Spitter.tscn", Vector2(-740, 90)],
	["res://scenes/Projectile.tscn", Vector2(-560, 250)],
	["res://scenes/Trampoline.tscn", Vector2(640, 170)],
	# Not a threat, but the other small thing that has to be findable in the dark.
	["res://scenes/OilCan.tscn", Vector2(300, 250)],
]

var _out_dir: String = "user://look_check"
var _stages: PackedStringArray = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out_dir = args[0]
	_stages = args.slice(1)
	DirAccess.make_dir_recursive_absolute(_out_dir)

	if _stages.has("server"):
		# On its own: there is nothing to photograph on a server.
		get_tree().quit(await _check_server())
		return
	if _wants("backdrop"):
		await _shoot_backdrop()
	for stage in ["live", "lineup", "fx", "spectator", "fall", "cost", "ui"]:
		if _wants(stage):
			await _shoot_world()
			break
	if _wants("fx"):
		await _shoot_railgun()
	print("look_check: captures in ", _out_dir)
	get_tree().quit(0)


func _wants(stage: String) -> bool:
	return _stages.is_empty() or _stages.has(stage)


# ── The backdrop alone ──────────────────────────────────────────────────────
func _shoot_backdrop() -> void:
	var stage := Node2D.new()
	add_child(stage)
	var camera := Camera2D.new()
	camera.position = Vector2(1000.0, 5000.0)
	stage.add_child(camera)
	var backdrop: Node2D = load("res://scenes/fx/Backdrop.tscn").instantiate()
	stage.add_child(backdrop)
	backdrop.set(&"auto_scroll", Vector2(0.0, -40.0))
	for ascent in BACKDROP_ASCENTS:
		backdrop.call(&"set_ascent", ascent)
		await _frames(20)
		await _shot("backdrop_%02d.png" % int(round(ascent * 100.0)))
	stage.free()


# ── A world with nobody looking at it ───────────────────────────────────────
func _check_server() -> int:
	var world: Node = load("res://scenes/World.tscn").instantiate()
	world.world_seed = SEED
	world.simulation_only = true
	get_tree().root.add_child(world)
	# Read at once, before a single physics tick: a moving platform is somewhere
	# else on every frame after this one, and that is not the difference being
	# looked for.
	var bare := _colliders(world)
	# The first spawn is two seconds in, and a headless run has no fixed frame
	# rate to count them by — so wait for the enemy, with a ceiling.
	var waited := 0
	while world.enemies_node.get_child_count() == 0 and waited < SERVER_PATIENCE:
		await get_tree().process_frame
		waited += 1

	var atmosphere: Node2D = world.get_node(^"Atmosphere")
	var checks: Dictionary[String, bool] = {
		"the atmosphere is hidden": not atmosphere.visible,
		"and has stopped processing": atmosphere.process_mode == Node.PROCESS_MODE_DISABLED,
		"the glow is switched off": atmosphere.get_node(^"Glow").environment == null,
		"the embers are not being simulated": not world.get_node(^"Camera2D/Embers").emitting,
		"nothing was freed (Backdrop/Far/Heap)": world.has_node(^"Atmosphere/Backdrop/Far/Heap"),
		"nothing was freed (Surface/Moon)": world.has_node(^"Atmosphere/Surface/Moon"),
		"nothing was freed (Shaft/ShadeLeft)": world.has_node(^"Atmosphere/Shaft/ShadeLeft"),
		"the avatar still carries its lamp node": world.player.has_node(^"Lamp"),
		"the level was built": world.platforms_node.get_child_count() > 100,
		"and the spawner is running": world.enemies_node.get_child_count() > 0,
	}
	# The same seed built the way a PLAYER's machine builds it: dressed, chains
	# hung, backdrop up. If the two do not have the same colliders, the dressing
	# has changed the level, and every client is standing in a different pit from
	# the server it is talking to.
	var dressed_world: Node = load("res://scenes/World.tscn").instantiate()
	dressed_world.world_seed = SEED
	get_tree().root.add_child(dressed_world)
	var dressed := _colliders(dressed_world)
	var hung: int = dressed_world.atmosphere.chains.get_child_count()
	checks["the dressing hung some chains (%d)" % hung] = hung > 0
	checks["a dressed world has the same %d colliders as a bare one" % bare.size()] = \
			bare == dressed and not bare.is_empty()
	dressed_world.free()
	var failed := 0
	print("server: a simulation_only world, %d frames in" % waited)
	for what in checks:
		print("  %s %s" % ["." if checks[what] else "x", what])
		if not checks[what]:
			failed += 1
	world.free()
	return 1 if failed > 0 else 0


## Every collision rectangle under the level, as sorted text — what
## tools/world_fingerprint.tscn hashes, kept as a list so two worlds can be
## compared directly.
func _colliders(world: Node) -> PackedStringArray:
	var out := PackedStringArray()
	for shape: Node in world.platforms_node.find_children("*", "CollisionShape2D", true, false):
		var box := (shape as CollisionShape2D).shape as RectangleShape2D
		if box == null:
			continue
		var origin := (shape as CollisionShape2D).global_transform.origin - box.size * 0.5
		out.append("%.3f,%.3f,%.3f,%.3f" % [origin.x, origin.y, box.size.x, box.size.y])
	out.sort()
	return out


# ── A real run ──────────────────────────────────────────────────────────────
func _shoot_world() -> void:
	Game.selected_character = &"cyn"
	var world: Node = load("res://scenes/World.tscn").instantiate()
	world.world_seed = SEED
	get_tree().root.add_child(world)
	get_tree().current_scene = world
	await _frames(5)

	var cyn: CharacterBody2D = world.player
	# Hovering: she stays where she is put, and nothing can hurt her — a harness
	# that dies under a golem takes pictures of the game-over screen.
	cyn.flying = true
	cyn.max_jumps = 2
	cyn.has_attack = true
	# No upgrade menu and no level banner over the picture.
	world._upgrade_milestones[Game.local_peer_id].clear()
	world._zone_milestones[Game.local_peer_id].clear()

	if _wants("live") or _wants("lineup"):
		for depth in DEPTHS:
			_park(world, cyn, depth)
			if _wants("live"):
				await _frames(LIVE_FRAMES)
				await _shot("live_%05d.png" % int(depth))
			if _wants("lineup"):
				var cast := _line_up(world, cyn)
				await _frames(4)
				await _shot("lineup_%05d.png" % int(depth))
				for node in cast:
					node.free()

	if _wants("fx"):
		await _shoot_fx(world, cyn)
	if _wants("spectator"):
		await _shoot_spectator(world, cyn)
	if _wants("fall"):
		await _measure_fall(world, cyn)
	if _wants("cost"):
		await _measure_cost(world, cyn)
	if _wants("ui"):
		await _compare_ui(world)
	get_tree().paused = false
	world.free()


func _park(world: Node, cyn: CharacterBody2D, depth: float) -> void:
	for enemy in world.enemies_node.get_children():
		enemy.free()
	cyn.flying = true
	cyn.dashing_down = false
	cyn.global_position = Vector2(world.profile.world_width * 0.5, depth)
	cyn.velocity = Vector2.ZERO
	world.camera.global_position = cyn.global_position
	world.camera.reset_smoothing()


func _line_up(world: Node, cyn: CharacterBody2D) -> Array[Node]:
	for enemy in world.enemies_node.get_children():
		enemy.free()
	var cast: Array[Node] = []
	for entry: Array in LINEUP:
		var node: Node2D = load(entry[0]).instantiate()
		node.position = cyn.global_position + (entry[1] as Vector2)
		world.enemies_node.add_child(node)
		if node.has_method(&"set_player_ref"):
			node.set_player_ref(cyn)
		# Frozen where it stands: _ready() has run, nothing else will.
		node.process_mode = Node.PROCESS_MODE_DISABLED
		cast.append(node)
	return cast


# ── Things lit from inside ──────────────────────────────────────────────────
func _shoot_fx(world: Node, cyn: CharacterBody2D) -> void:
	_park(world, cyn, FX_DEPTH)
	world.current_spawn_interval = 1.0e9
	await _frames(30)
	var at := cyn.global_position

	# A kill, without the enemy: the burst and the number that comes off it.
	Fx.burst(at + Vector2(-380.0, -120.0), load("res://data/fx/kill.tres"), Color(0.4, 0.9, 0.3), 24)
	Fx.popup(at + Vector2(-380.0, -170.0), "+300 x3", Color(0.98, 0.8, 0.3))
	cyn.has_shockwave = true
	cyn._try_strike()
	await _frames(4)
	await _shot("fx_1_strike.png")
	cyn._try_shockwave()
	await _frames(10)
	await _shot("fx_2_shockwave.png")

	var bomb: Resource = load("res://data/enemies/bomb.tres")
	Blast.detonate(world, at + Vector2(420.0, -160.0), bomb.get(&"blast"), Game.local_peer_id,
		PackedStringArray(), -1)
	await _frames(3)
	await _shot("fx_3_blast_early.png")
	await _frames(9)
	await _shot("fx_4_blast_late.png")
	await _frames(40)


## A second run, as Uzi: the beam is the brightest thing in the game and the only
## thing in it drawn with additive lines, so it gets looked at on its own.
func _shoot_railgun() -> void:
	Game.selected_character = &"uzi"
	var world: Node = load("res://scenes/World.tscn").instantiate()
	world.world_seed = SEED
	get_tree().root.add_child(world)
	get_tree().current_scene = world
	await _frames(5)
	var uzi: CharacterBody2D = world.player
	world._upgrade_milestones[Game.local_peer_id].clear()
	world._zone_milestones[Game.local_peer_id].clear()
	world.current_spawn_interval = 1.0e9
	_park(world, uzi, FX_DEPTH)
	uzi.has_ranged = true
	var gun: Node2D = uzi.weapon
	gun.set(&"charges", 6)
	gun.call(&"alt_pressed")
	uzi.aim_angle = deg_to_rad(-38.0)
	await _frames(20)
	await _shot("fx_5_rail_aiming.png")
	uzi.fire_weapon(uzi.global_position + Vector2(40.0, -30.0), uzi.aim_angle)
	await _frames(2)
	await _shot("fx_6_rail_fired.png")
	await _frames(8)
	await _shot("fx_7_rail_fading.png")
	await _frames(40)
	world.free()
	Game.selected_character = &"cyn"


# ── From a long way back ────────────────────────────────────────────────────
func _shoot_spectator(world: Node, cyn: CharacterBody2D) -> void:
	world.current_spawn_interval = 1.0e9
	for depth: float in [15200.0, 8000.0, 700.0]:
		_park(world, cyn, depth)
		world._enter_spectator(cyn.global_position)
		world.spectator._zoom_wanted = SpectatorCam.ZOOM_MIN
		await _frames(90)
		await _shot("spectator_%05d.png" % int(depth))
		world._leave_spectator()
		await _frames(5)


# ── The camera while falling ────────────────────────────────────────────────
## Numbers, not an impression. A stretch of the pit is cleared of platforms so
## the fall lasts as long as the measurement needs; her own collision, physics
## and input path are left exactly as they are, and the dive is started by
## pressing the key rather than by writing to her state.
func _measure_fall(world: Node, cyn: CharacterBody2D) -> void:
	var rest: Vector2 = world.CAMERA_BASE_OFFSET
	print("fall: the camera rests at offset.y = %.0f" % rest.y)
	# Nothing falls on her halfway through the measurement.
	world.current_spawn_interval = 1.0e9
	world.spawn_timer = 0.0
	for piece in world.platforms_node.get_children():
		var body := piece as Node2D
		if body != null and body.is_in_group(&"platform") \
				and body.position.y > FALL_FROM - 200.0 and body.position.y < FALL_FROM + 6000.0:
			body.free()

	_park(world, cyn, FALL_FROM)
	await _frames(40)
	cyn.flying = false
	print("fall: a long fall — gravity alone, up to terminal velocity")
	for step in 9:
		await _frames(8)
		_report_fall(world, cyn)
	await _shot("fall_long.png")

	_park(world, cyn, FALL_FROM)
	await _frames(60)
	cyn.flying = false
	await _frames(3)
	Input.action_press(&"dash_down")
	await _frames(2)
	Input.action_release(&"dash_down")
	print("fall: a dash-down")
	for step in 6:
		await _frames(4)
		_report_fall(world, cyn)
	await _shot("fall_dive.png")

	# And back: standing still, the view has to be EXACTLY where it started —
	# tools/state_probe.tscn asserts as much, and so would anybody watching.
	_park(world, cyn, FALL_FROM)
	var settled := -1
	for frame in 120:
		await get_tree().process_frame
		if settled < 0 and is_equal_approx(world.camera.offset.y, rest.y) \
				and Fx.get_shake_offset() == Vector2.ZERO:
			settled = frame
	print("fall: back at rest after %d frames; offset.y is now %.3f (%s)" % [
		settled, world.camera.offset.y,
		"exactly the base" if world.camera.offset == rest else "NOT THE BASE"])


func _report_fall(world: Node, cyn: CharacterBody2D) -> void:
	var on_screen: Vector2 = get_viewport().get_canvas_transform() * cyn.global_position
	var height := get_viewport().get_visible_rect().size.y
	print("  speed %4.0f  offset.y %+4.0f  she is %4.0f px down the screen, %4.0f px below her" % [
		cyn.velocity.y, world.camera.offset.y, on_screen.y, height - on_screen.y])


# ── What it costs ───────────────────────────────────────────────────────────
func _measure_cost(world: Node, cyn: CharacterBody2D) -> void:
	var viewport := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport, true)
	_park(world, cyn, TEST_DEPTH)
	var cast := _line_up(world, cyn)
	await _frames(30)

	var with_it := await _average_cost(viewport)
	world.atmosphere.visible = false
	var environment: Environment = world.atmosphere.glow.environment
	world.atmosphere.glow.environment = null
	await _frames(10)
	var without := await _average_cost(viewport)
	world.atmosphere.visible = true
	world.atmosphere.glow.environment = environment

	print("cost: per frame, averaged over %d frames, eight threats on screen" % COST_FRAMES)
	print("  atmosphere on    cpu %.2f ms   gpu %.2f ms" % [with_it.x, with_it.y])
	print("  atmosphere off   cpu %.2f ms   gpu %.2f ms" % [without.x, without.y])
	print("  (a 144 fps frame is 6.94 ms; lamps and glow materials are on in both)")
	for node in cast:
		node.free()
	RenderingServer.viewport_set_measure_render_time(viewport, false)


## x = CPU ms, y = GPU ms, for the root viewport's own render.
func _average_cost(viewport: RID) -> Vector2:
	var total := Vector2.ZERO
	for i in COST_FRAMES:
		await get_tree().process_frame
		total.x += RenderingServer.viewport_get_measured_render_time_cpu(viewport) \
				+ RenderingServer.get_frame_setup_time_cpu()
		total.y += RenderingServer.viewport_get_measured_render_time_gpu(viewport)
	return total / float(COST_FRAMES)


# ── The UI, with and without HDR ────────────────────────────────────────────
func _compare_ui(world: Node) -> void:
	# Everything in the world out of the way, so the only thing under the UI is a
	# flat grey that is the same grey in both modes.
	for child in world.get_children():
		var item := child as CanvasItem
		if item != null:
			item.visible = false
	world.set_process(false)
	RenderingServer.set_default_clear_color(UI_GREY)
	await _frames(3)

	var surfaces: Array[String] = ["hud", "pause", "upgrade", "game_over"]
	print("ui: HDR 2D on against off, over flat grey. 'apart' is the mean difference per")
	print("    channel in 8-bit levels; 'moved' is the share of pixels more than 8 levels out.")
	for surface in surfaces:
		match surface:
			"pause":
				world.pause_overlay.visible = true
			"upgrade":
				world.pause_overlay.visible = false
				world.upgrade_menu.open(world._my_upgrades)
			"game_over":
				world.upgrade_menu.visible = false
				world.game_over_screen.visible = true
		get_viewport().use_hdr_2d = true
		await _frames(3)
		await RenderingServer.frame_post_draw
		var hdr: Image = await Capture.grab(self)
		get_viewport().use_hdr_2d = false
		await _frames(3)
		await RenderingServer.frame_post_draw
		var sdr: Image = await Capture.grab(self)
		get_viewport().use_hdr_2d = true
		hdr.save_png(_out_dir.path_join("ui_%s_hdr.png" % surface))
		sdr.save_png(_out_dir.path_join("ui_%s_sdr.png" % surface))
		var gap := _difference(hdr, sdr)
		print("  %-10s apart %.2f   moved %.2f%%   worst %d" % [surface, gap.x, gap.y, int(gap.z)])


## x = mean absolute difference per channel (0..255), y = % of pixels with any
## channel more than 8 levels apart, z = the worst single channel.
func _difference(a: Image, b: Image) -> Vector3:
	a.convert(Image.FORMAT_RGB8)
	b.convert(Image.FORMAT_RGB8)
	var left := a.get_data()
	var right := b.get_data()
	var total := 0
	var moved := 0
	var worst := 0
	for i in range(0, left.size(), 3):
		var far := 0
		for c in 3:
			var d := absi(left[i + c] - right[i + c])
			total += d
			far = maxi(far, d)
		worst = maxi(worst, far)
		if far > 8:
			moved += 1
	var pixels := float(left.size()) / 3.0
	return Vector3(float(total) / float(left.size()), 100.0 * float(moved) / pixels, float(worst))


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _shot(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = await Capture.grab(self)
	var err := img.save_png(_out_dir.path_join(file_name))
	if err != OK:
		push_error("look_check: could not write %s (error %d)" % [file_name, err])
		get_tree().quit(1)
