extends GdUnitTestSuite
## World generation has to be a pure function of its seed. That matters twice
## over: it is what makes a refactor of the generator provable, and it is what
## lets every peer in a multiplayer session build an identical world from a
## seed the host sends.

const SEEDS: Array[int] = [1, 20260728, 999999]

var _worlds: Array[Node] = []


func after_test() -> void:
	for w in _worlds:
		if is_instance_valid(w):
			w.free()
	_worlds.clear()


## Generation runs synchronously inside add_child(), so the geometry is readable
## with no frames elapsed. Waiting frames would let MovingPlatform start
## oscillating and make the sample time-dependent.
func _build(world_seed: int) -> Node:
	var world: Node = load("res://scenes/World.tscn").instantiate()
	world.world_seed = world_seed
	add_child(world)
	_worlds.append(world)
	return world


func _collision_rects(world: Node) -> Array[String]:
	var out: Array[String] = []
	for shape in _shapes(world.get_node("Platforms")):
		var rect := shape.shape as RectangleShape2D
		if rect == null:
			continue
		var origin := shape.global_transform.origin - rect.size * 0.5
		out.append("%.4f,%.4f,%.4f,%.4f" % [origin.x, origin.y, rect.size.x, rect.size.y])
	out.sort()
	return out


func _shapes(root: Node) -> Array[CollisionShape2D]:
	var out: Array[CollisionShape2D] = []
	for child in root.get_children():
		var shape := child as CollisionShape2D
		if shape:
			out.append(shape)
		out.append_array(_shapes(child))
	return out


func test_same_seed_produces_identical_geometry() -> void:
	for s in SEEDS:
		var first := _collision_rects(_build(s))
		var second := _collision_rects(_build(s))
		assert_array(second) \
			.override_failure_message("seed %d generated different geometry on a second run" % s) \
			.is_equal(first)


## The generator itself, without a scene: two plans from the same seed must be
## record-for-record identical. This is the cheap fast check; the scene-level
## tests above prove the builder faithfully transfers the plan into nodes.
func test_generator_is_a_pure_function_of_the_seed() -> void:
	var profile: WorldProfile = load("res://data/worlds/pit.tres")
	for s in SEEDS:
		var a := _plan_lines(WorldGenerator.generate(profile, s))
		var b := _plan_lines(WorldGenerator.generate(profile, s))
		assert_array(b) \
			.override_failure_message("WorldGenerator is not pure for seed %d" % s) \
			.is_equal(a)
		assert_array(a).is_not_empty()


func _plan_lines(plan: WorldPlan) -> Array[String]:
	var out: Array[String] = []
	for piece in plan.statics:
		out.append("%d %s" % [piece.kind, piece.rect])
	for m in plan.movers:
		out.append("mover %s %s %d %f %d %f" % [m.position, m.size, m.axis, m.speed, m.delay, m.travel])
	return out


func test_different_seeds_produce_different_geometry() -> void:
	var a := _collision_rects(_build(SEEDS[0]))
	var b := _collision_rects(_build(SEEDS[1]))
	assert_array(a).is_not_equal(b)


## Regression: World.tscn used to hand-place a wall segment that the generator
## then re-created at the same coordinates, leaving two identical colliders
## stacked on top of each other.
func test_no_duplicate_colliders() -> void:
	for s in SEEDS:
		var rects := _collision_rects(_build(s))
		var seen := {}
		var duplicates: Array[String] = []
		for r in rects:
			if seen.has(r):
				duplicates.append(r)
			seen[r] = true
		assert_array(duplicates) \
			.override_failure_message("seed %d stacks identical colliders at: %s" % [s, str(duplicates)]) \
			.is_empty()


func test_walls_span_the_full_climb() -> void:
	var world := _build(SEEDS[0])
	var max_depth: float = world.max_depth
	var bounds := Rect2()
	var first := true
	for shape in _shapes(world.get_node("Platforms")):
		var rect := shape.shape as RectangleShape2D
		if rect == null:
			continue
		var r := Rect2(shape.global_transform.origin - rect.size * 0.5, rect.size)
		bounds = r if first else bounds.merge(r)
		first = false
	# The floor sits at the bottom of the climb and the walls run past the top.
	assert_float(bounds.end.y).is_greater_equal(max_depth)
	assert_float(bounds.position.y).is_less(0.0)


func test_trampolines_container_is_used_not_the_enemies_one() -> void:
	var world := _build(SEEDS[0])
	var container := world.get_node_or_null("Trampolines")
	assert_object(container) \
		.override_failure_message("World.tscn lost its Trampolines container").is_not_null()
	assert_bool(container.is_in_group(&"trampoline_container")) \
		.override_failure_message("Trampolines is not discoverable, so slimes will fall back to the Enemies container") \
		.is_true()


# ── Set pieces ──────────────────────────────────────────────────────────────
## A set piece is a drawing, and a drawing can be wrong in ways no generator
## will ever report: too wide for the shaft, a row with nothing in it, a bottom
## row with a single way in.
func test_every_set_piece_drawing_fits_the_shaft() -> void:
	var profile: WorldProfile = load("res://data/worlds/pit.tres")
	assert_array(profile.structures).is_not_empty()
	for def in profile.structures:
		var rows := def.rows()
		assert_int(def.columns()) \
			.override_failure_message("'%s' is wider than the shaft has room for" % def.id) \
			.is_less_equal(profile.structure_columns())
		assert_int(rows.size()) \
			.override_failure_message("'%s' is a single row — that is a platform" % def.id) \
			.is_greater_equal(2)
		for row in rows:
			assert_array(StructureDef.runs_in(row)) \
				.override_failure_message("'%s' has a row with nothing to stand on" % def.id) \
				.is_not_empty()
		assert_int(StructureDef.runs_in(rows[rows.size() - 1]).size()) \
			.override_failure_message(
				"'%s' has one way in — the bottom row is reached from anywhere" % def.id) \
			.is_greater_equal(2)
		for row in rows:
			assert_int(row.length()).override_failure_message(
				"'%s' has rows of different widths; a short row mirrors off-centre" % def.id) \
				.is_equal(def.columns())


## The spacing rules, with the numbers read from where they live rather than
## copied: no further apart than the weakest climber's FIRST jump (an air jump
## is nothing to lean on: Uzi and Cyn have none), and no closer than a climber
## standing on one row can fit under the next.
func test_set_piece_rows_are_inside_every_first_jump() -> void:
	var profile: WorldProfile = load("res://data/worlds/pit.tres")
	var physics := _flight_physics()
	var weakest := INF
	for jumps: PackedFloat32Array in _climbers().values():
		weakest = minf(weakest, jumps[0] * jumps[0] / (2.0 * physics.gravity))
	assert_float(weakest).is_greater(0.0)
	var headroom: float = physics.body.y + profile.platform_height
	for def in profile.structures:
		assert_float(def.row_height).override_failure_message(
			"'%s' rows are %d px apart; the weakest first jump is %d px"
			% [def.id, def.row_height, weakest]).is_less(weakest)
		assert_float(def.row_height).override_failure_message(
			"'%s' rows are %d px apart; a climber needs %d px to stand under a ledge"
			% [def.id, def.row_height, headroom]).is_greater(headroom)


func test_runs_are_read_off_the_drawing() -> void:
	assert_array(StructureDef.runs_in("..###.#..##")) \
		.is_equal([Vector2i(2, 3), Vector2i(6, 1), Vector2i(9, 2)] as Array[Vector2i])
	assert_array(StructureDef.runs_in("......")).is_empty()
	assert_array(StructureDef.runs_in("####")).is_equal([Vector2i(0, 4)] as Array[Vector2i])


## One per level from the first structure level up, each inside its own level
## and clear of the dividers at both ends.
func test_every_level_gets_one_set_piece_clear_of_the_dividers() -> void:
	var profile: WorldProfile = load("res://data/worlds/pit.tres")
	for s in SEEDS:
		var plan := WorldGenerator.generate(profile, s)
		var levels: Array[int] = []
		for band in plan.structures:
			levels.append(band.level)
			var level_bottom := profile.max_depth() - (band.level - 1) * profile.level_height
			var level_top := level_bottom - profile.level_height
			assert_float(band.rect.position.y).override_failure_message(
				"seed %d: '%s' crowds the divider above level %d" % [s, band.id, band.level]) \
				.is_greater_equal(level_top + profile.divider_clearance)
			assert_float(band.rect.end.y).override_failure_message(
				"seed %d: '%s' crowds the divider below level %d" % [s, band.id, band.level]) \
				.is_less_equal(level_bottom - profile.divider_clearance)
		var wanted: Array[int] = []
		for level in range(profile.structure_first_level, profile.level_count + 1):
			wanted.append(level)
		assert_array(levels).override_failure_message(
			"seed %d: set pieces landed in levels %s, wanted %s" % [s, levels, wanted]) \
			.is_equal(wanted)


## The rows keep out of a set piece's band, so what stands in it is exactly the
## drawing — no stray ledge and no mover parked in the middle of the shape.
## A ledge is where its TOP is, for statics as for movers: that is the y the
## generator keeps out of the band. Measuring a static by its centre counted a
## row ledge whose top sat clear of the band but whose middle was 4 px inside
## it — seed 1 did exactly that once the list grew to twelve.
func test_a_set_piece_band_holds_only_its_own_ledges() -> void:
	var profile: WorldProfile = load("res://data/worlds/pit.tres")
	var by_id := {}
	for def in profile.structures:
		by_id[def.id] = def
	for s in SEEDS:
		var plan := WorldGenerator.generate(profile, s)
		for band in plan.structures:
			var expected := 0
			for row in (by_id[band.id] as StructureDef).rows():
				expected += StructureDef.runs_in(row).size()
			var inside := 0
			for piece in plan.statics:
				if piece.kind == WorldPlan.Kind.PLATFORM \
						and band.rect.has_point(piece.rect.position):
					inside += 1
			for mover in plan.movers:
				if band.rect.has_point(mover.position):
					inside += 1
			assert_int(inside).override_failure_message(
				"seed %d: the '%s' in level %d holds %d ledges, its drawing has %d"
				% [s, band.id, band.level, inside, expected]).is_equal(expected)


func test_the_same_set_piece_never_comes_twice_running() -> void:
	var profile: WorldProfile = load("res://data/worlds/pit.tres")
	for s in range(1, 30):
		var plan := WorldGenerator.generate(profile, s)
		for i in range(1, plan.structures.size()):
			assert_bool(plan.structures[i].id == plan.structures[i - 1].id) \
				.override_failure_message(
					"seed %d builds '%s' in two levels running" % [s, plan.structures[i].id]) \
				.is_false()


## Mirrored is the same shape the other way round, about the middle of the
## shaft — not the same shape slid against the other wall.
func test_a_mirrored_set_piece_is_the_same_shape_reversed() -> void:
	var profile: WorldProfile = load("res://data/worlds/pit.tres")
	var stair: StructureDef = null
	for def in profile.structures:
		if def.id == &"stair":
			stair = def
	assert_object(stair).is_not_null()
	var plain := WorldPlan.new()
	var flipped := WorldPlan.new()
	WorldGenerator._place_structure(profile, plain, stair, 2, 5000.0, false)
	WorldGenerator._place_structure(profile, flipped, stair, 2, 5000.0, true)
	var a: Array[String] = []
	var b: Array[String] = []
	for piece in plain.statics:
		a.append("%.1f %.1f %.1f" % [piece.rect.position.y, piece.rect.position.x, piece.rect.size.x])
	for piece in flipped.statics:
		# Reflect back about the centre line of the shaft.
		var mirrored_x := profile.world_width - piece.rect.end.x
		b.append("%.1f %.1f %.1f" % [piece.rect.position.y, mirrored_x, piece.rect.size.x])
	a.sort()
	b.sort()
	assert_array(b).is_equal(a)
	assert_bool(flipped.structures[0].mirrored).is_true()


# ── Set-piece fairness ──────────────────────────────────────────────────────
## Fairness used to be a paragraph in structure_def.gd. These tests are that
## paragraph, flown: every drawing in the profile's list, both ways round if it
## may be mirrored, by every climber on the roster with nothing unlocked, at the
## physics rate, with her real body and jumps and the platforms solid from
## below, the way player.gd moves her. Two questions:
##
## - from every ledge of the BOTTOM row, is there a way to the TOP row?
## - from a two-block foothold one row under the piece, anywhere across its
##   width, is there a bottom ledge with such a way? Standing under a bottom
##   ledge counts only near one of its ends: she has to come round it.
##
## So a thirteenth piece cannot go in unfair. If an old piece starts failing,
## suspect this model before the drawing.

## player.gd's _try_jump(): an air jump is jump_force() * 0.9. A literal there,
## so a literal here.
const AIR_JUMP_SCALE := 0.9


func test_every_set_piece_can_be_climbed_by_every_climber() -> void:
	var profile: WorldProfile = load("res://data/worlds/pit.tres")
	var failures := _unfairness(profile, profile.structures)
	assert_array(failures).override_failure_message("\n".join(failures)).is_empty()


## The model has to be able to say no, or the test above proves nothing.
func test_the_fairness_check_rejects_unfair_drawings() -> void:
	var profile: WorldProfile = load("res://data/worlds/pit.tres")
	var unfair := {
		&"lid_over_the_way_in": [
			"...........#####...........",
			"###########################",
			".####......#####......####.",
		],
		&"gap_no_jump_crosses": [
			"...........#####...........",
			"####...................####",
		],
		&"slab_too_wide_to_come_round": [
			"...........#####...........",
			"......####.......####......",
			".#########################.",
		],
	}
	for id: StringName in unfair:
		var def := StructureDef.new()
		def.id = id
		def.layout = "\n".join(PackedStringArray(unfair[id]))
		def.row_height = 120.0
		def.mirrorable = false
		assert_array(_unfairness(profile, [def] as Array[StructureDef])) \
			.override_failure_message("'%s' passed the fairness check" % id).is_not_empty()


func _unfairness(profile: WorldProfile, defs: Array[StructureDef]) -> Array[String]:
	var physics := _flight_physics()
	var climbers := _climbers()
	var out: Array[String] = []
	for def in defs:
		var ways: Array[bool] = [false]
		if def.mirrorable:
			ways.append(true)
		for mirrored in ways:
			for who: String in climbers:
				var flight := SetPieceFlight.new(profile, physics, def, mirrored, climbers[who])
				for problem in flight.problems():
					out.append("'%s'%s, %s: %s" % [
						def.id, " mirrored" if mirrored else "", who, problem])
	return out


## Gravity, run speed and body, read from the player rather than copied.
func _flight_physics() -> Dictionary:
	var constants := (load("res://scripts/player.gd") as Script).get_script_constant_map()
	return {
		"gravity": float(constants["GRAVITY"]),
		"speed": float(constants["SPEED"]),
		"jump": -float(constants["JUMP_FORCE"]),
		"body": _player_body(),
	}


## The size of the player's own collision box, out of Player.tscn without
## instancing it.
func _player_body() -> Vector2:
	var state := (load("res://scenes/Player.tscn") as PackedScene).get_state()
	for i in state.get_node_count():
		if state.get_node_name(i) != &"CollisionShape2D" \
				or state.get_node_path(i, true) != NodePath("."):
			continue
		for p in state.get_node_property_count(i):
			if state.get_node_property_name(i, p) == &"shape":
				return (state.get_node_property_value(i, p) as RectangleShape2D).size
	assert_bool(false).override_failure_message("Player.tscn has no body shape").is_true()
	return Vector2.ZERO


## Each distinct way of jumping on the roster, as the upward speed of every jump
## she has before any upgrade. Climbers who jump alike are flown once.
func _climbers() -> Dictionary:
	var roster: CharacterRoster = load("res://data/characters/roster.tres")
	var physics_jump := -float((load("res://scripts/player.gd") as Script) \
		.get_script_constant_map()["JUMP_FORCE"])
	var by_jumps := {}
	for character in roster.characters:
		var v := physics_jump * character.jump_scale
		var jumps := PackedFloat32Array([v])
		for i in character.base_jumps - 1:
			jumps.append(v * AIR_JUMP_SCALE)
		var key := str(jumps)
		if not by_jumps.has(key):
			by_jumps[key] = {"names": [], "jumps": jumps}
		(by_jumps[key]["names"] as Array).append(character.display_name)
	var out := {}
	for key: String in by_jumps:
		out["/".join(PackedStringArray(by_jumps[key]["names"]))] = by_jumps[key]["jumps"]
	return out


## One drawing, one way round, one climber. Ledges are Vector3(left, right,
## top) in pixels, x from the drawing's left edge and top measured UP from the
## bottom row's top, so a jump is a rise and gravity is negative.
class SetPieceFlight:
	extends RefCounted

	const TICK := 1.0 / 120.0
	## Ticks she holds her line before steering: some jumps need the height first.
	const STEER_DELAYS: Array[int] = [0, 6, 12, 24]
	## Where on a ledge she may take off, sampled this often, in px.
	const TAKEOFF_STEP := 8.0
	## Up under a bottom ledge, this many blocks in from an end she can still
	## come round it.
	const UNDER_LEDGE_BLOCKS := 2

	var gravity: float
	var speed: float
	var body: Vector2
	var plate: float
	var block: float
	var row_height: float
	var jumps: PackedFloat32Array
	var max_rise := 0.0
	var wall_left: float
	var wall_right: float
	var row_count: int
	var columns: int
	var ledges: Array[Vector3] = []
	var ledge_rows: PackedInt32Array = []
	var _edges := {}

	func _init(profile: WorldProfile, physics: Dictionary, def: StructureDef,
			mirrored: bool, climber_jumps: PackedFloat32Array) -> void:
		gravity = physics.gravity
		speed = physics.speed
		body = physics.body
		plate = profile.platform_height
		block = profile.block_width
		row_height = def.row_height
		jumps = climber_jumps
		for v in jumps:
			max_rise += v * v / (2.0 * gravity)
		var rows := def.rows()
		row_count = rows.size()
		columns = def.columns()
		# The drawing is centred in the shaft; what is left over is air up to
		# the wall on either side.
		var margin := (profile.world_width - columns * block) / 2.0
		wall_left = -margin
		wall_right = columns * block + margin
		for r in row_count:
			var row := rows[r].rpad(columns, ".")
			if mirrored:
				row = row.reverse()
			for run in StructureDef.runs_in(row):
				ledges.append(Vector3(run.x * block, (run.x + run.y) * block,
					(row_count - 1 - r) * row_height))
				ledge_rows.append(r)

	func problems() -> Array[String]:
		var out: Array[String] = []
		var ways_in: Array[int] = []
		for i in ledges.size():
			if ledge_rows[i] != row_count - 1:
				continue
			if _reaches_top(i):
				ways_in.append(i)
			else:
				out.append("the bottom ledge at blocks %d-%d leads nowhere"
					% [ledges[i].x / block, ledges[i].y / block - 1])
		var shut_out: Array[int] = []
		for column in columns:
			if not _can_get_in(column, ways_in):
				shut_out.append(column)
		if not shut_out.is_empty():
			out.append("a climber below blocks %s cannot get in" % str(shut_out))
		return out

	func _reaches_top(start: int) -> bool:
		var seen := {start: true}
		var stack: Array[int] = [start]
		while not stack.is_empty():
			var at: int = stack.pop_back()
			if ledge_rows[at] == 0:
				return true
			for to in ledges.size():
				if not seen.has(to) and _edge(at, to):
					seen[to] = true
					stack.append(to)
		return false

	func _edge(from: int, to: int) -> bool:
		var key := from * 4096 + to
		if not _edges.has(key):
			_edges[key] = _reachable(ledges, ledges[from], ledges[to])
		return _edges[key]

	func _can_get_in(column: int, ways_in: Array[int]) -> bool:
		for i in ways_in:
			var first := int(ledges[i].x / block)
			var last := int(ledges[i].y / block) - 1
			if column >= first and column <= last \
					and mini(column - first, last - column) <= UNDER_LEDGE_BLOCKS:
				return true
		for left in [column - 1, column]:
			var foothold := Vector3(left * block, (left + 2) * block, -row_height)
			var world: Array[Vector3] = ledges.duplicate()
			world.append(foothold)
			for i in ways_in:
				if _reachable(world, foothold, ledges[i]):
					return true
		return false

	func _reachable(world: Array[Vector3], from: Vector3, to: Vector3) -> bool:
		var rise := to.z - from.z
		if rise > max_rise:
			return false
		var gap := maxf(0.0, maxf(to.x - from.y, from.x - to.y))
		var airtime := 0.0
		for v in jumps:
			airtime += 2.0 * v / gravity
		airtime += sqrt(2.0 * maxf(0.0, -rise) / gravity)
		# She takes off hanging over one edge and lands hanging over the other.
		if gap > speed * airtime + body.x:
			return false
		# Every place on the ledge she could stand, overhang included, nearest
		# the target first: most edges are found on the first few tries.
		var half := body.x / 2.0
		var starts: Array[float] = []
		var x := from.x - half + 1.0
		while x <= from.y + half - 1.0:
			starts.append(x)
			x += TAKEOFF_STEP
		var aim := (to.x + to.y) / 2.0
		starts.sort_custom(func(a: float, b: float) -> bool:
			return absf(a - aim) < absf(b - aim))
		for delay in STEER_DELAYS:
			for start in starts:
				if _fly(world, start, from.z, to, delay):
					return true
		return false

	## One jump at the physics rate: up at once, steer for the target after
	## `delay` ticks, spend each air jump on the way down past the target's top.
	## True if she comes down on the target.
	func _fly(world: Array[Vector3], x: float, y: float, target: Vector3, delay: int) -> bool:
		var half := body.x / 2.0
		var vy := jumps[0]
		var next := 1
		var goal := clampf(x, target.x + half, target.y - half)
		var give_up := minf(y, target.z) - 2.0 * row_height
		for tick in 600:
			vy -= gravity * TICK
			var ny := y + vy * TICK
			for ledge in world:
				if x + half <= ledge.x or x - half >= ledge.y:
					continue
				var underside := ledge.z - plate
				if vy > 0.0 and y + body.y <= underside + 0.01 and ny + body.y > underside:
					ny = underside - body.y
					vy = 0.0
				elif vy < 0.0 and y >= ledge.z - 0.01 and ny < ledge.z:
					return ledge == target
			y = ny
			if vy < 0.0 and y <= target.z and next < jumps.size():
				vy = jumps[next]
				next += 1
			if tick >= delay and absf(goal - x) > 0.5:
				var nx := x + clampf(goal - x, -speed * TICK, speed * TICK)
				if _room_at(world, nx, y):
					x = nx
			if y < give_up:
				return false
		return false

	func _room_at(world: Array[Vector3], x: float, y: float) -> bool:
		var half := body.x / 2.0
		if x - half < wall_left or x + half > wall_right:
			return false
		for ledge in world:
			if x + half <= ledge.x or x - half >= ledge.y:
				continue
			if y < ledge.z and y + body.y > ledge.z - plate:
				return false
		return true
