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
		assert_float(def.row_height) \
			.override_failure_message("'%s' rows are further apart than Tessa's first jump" % def.id) \
			.is_less(238.0)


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
						and band.rect.has_point(piece.rect.get_center()):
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
