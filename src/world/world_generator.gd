class_name WorldGenerator
extends Object
## Deterministic function (profile, seed) -> WorldPlan. No scene access, no
## autoloads. It draws from the GLOBAL rng functions after seed(world_seed) —
## not from a RandomNumberGenerator instance, because the two produce
## different streams for the same seed (measured, first draw differs), and
## the global stream is what all pre-refactor worlds were built from.
## The side effect is explicit: generating a world reseeds the global RNG.
##
## The draw ORDER is part of the contract. tools/world_fingerprint.tscn hashes
## the geometry this produces, and every peer in a multiplayer session builds
## its world from the same seed — reordering the draws below silently changes
## every world and desyncs every session. Add new draws only at the end of a
## platform's block, never between existing ones.


static func generate(profile: WorldProfile, world_seed: int) -> WorldPlan:
	seed(world_seed)

	var plan := WorldPlan.new()
	plan.world_seed = world_seed
	var max_depth := profile.max_depth()

	# Shaft walls, floor to top, in stacked segments. No draws.
	var y := max_depth - profile.wall_segment_height
	while y > profile.wall_top_y:
		plan.add_static(WorldPlan.Kind.WALL, Rect2(
			-profile.wall_thickness, y,
			profile.wall_thickness, profile.wall_segment_height))
		plan.add_static(WorldPlan.Kind.WALL, Rect2(
			profile.world_width, y,
			profile.wall_thickness, profile.wall_segment_height))
		y -= profile.wall_segment_height

	# The floor. No draws.
	plan.add_static(WorldPlan.Kind.FLOOR, Rect2(
		0.0, max_depth - profile.floor_thickness,
		profile.world_width, profile.floor_thickness))

	# Level dividers: a ledge from each wall at every level boundary. No draws.
	var dividers_y := profile.divider_ys()
	for div_y in dividers_y:
		var top := div_y - profile.divider_thickness / 2.0
		plan.add_static(WorldPlan.Kind.DIVIDER, Rect2(
			0.0, top, profile.divider_width, profile.divider_thickness))
		plan.add_static(WorldPlan.Kind.DIVIDER, Rect2(
			profile.world_width - profile.divider_width, top,
			profile.divider_width, profile.divider_thickness))

	# Set pieces first, rows second: the rows have to know which bands of the
	# shaft are already spoken for.
	_plan_structures(profile, plan, max_depth)
	_plan_platforms(profile, plan, max_depth, dividers_y)
	return plan


## One set piece per level, from the profile's list. Three draws per level, made
## whether or not the piece ends up fitting, so the stream has the same shape
## for every seed and adding a drawing to the list never shifts the rows of a
## level that could not hold it.
static func _plan_structures(profile: WorldProfile, plan: WorldPlan,
		max_depth: float) -> void:
	if profile.structures.is_empty():
		return
	var previous := -1
	for level in range(profile.structure_first_level, profile.level_count + 1):
		var index := randi_range(0, profile.structures.size() - 1) # draw 1: which
		var where := randf() # draw 2: how high in the level
		var mirrored := randf() < 0.5 # draw 3: which way round
		# Never the same shape twice running. A step rather than a re-roll, so
		# it costs no draw.
		if index == previous and profile.structures.size() > 1:
			index = (index + 1) % profile.structures.size()
		previous = index
		var def := profile.structures[index]
		if def == null or def.rows().is_empty():
			continue

		# The band of this level a piece may stand in: clear of the dividers at
		# both ends, clear of the floor's own run-up on level 1, and clear of
		# the finish line on the last.
		var level_bottom := max_depth - (level - 1) * profile.level_height
		var level_top := level_bottom - profile.level_height
		var keep_out := profile.divider_clearance + profile.structure_clearance
		# The lowest row is a platform with a thickness, and that thickness is
		# inside the band — without it the band reaches 32 px into the clearance
		# it was supposed to be keeping.
		var lowest := level_bottom - profile.platform_height \
				- (profile.row_start_offset if level == 1 else keep_out)
		var top_keep_out := keep_out
		if level == profile.level_count:
			top_keep_out = maxf(keep_out,
				profile.victory_y + profile.structure_finish_clearance)
		var highest := level_top + top_keep_out + def.span()
		if highest > lowest:
			continue # does not fit; the draws above were still made
		_place_structure(profile, plan, def, level, lerpf(lowest, highest, where),
			mirrored and def.mirrorable)


## Turn one drawing into platforms. `bottom_y` is where its lowest row stands.
static func _place_structure(profile: WorldProfile, plan: WorldPlan, def: StructureDef,
		level: int, bottom_y: float, mirrored: bool) -> void:
	var rows := def.rows()
	var columns := def.columns()
	# Centred in the shaft, on the block grid.
	var left := (profile.world_width - columns * profile.block_width) / 2.0
	for r in rows.size():
		var row := rows[r]
		if mirrored:
			# Pad before reversing: a row shorter than the drawing is wide would
			# otherwise slide to the other wall instead of mirroring in place.
			row = row.rpad(columns, ".").reverse()
		var y := bottom_y - (rows.size() - 1 - r) * def.row_height
		for run in StructureDef.runs_in(row):
			plan.add_static(WorldPlan.Kind.PLATFORM, Rect2(
				left + run.x * profile.block_width, y,
				run.y * profile.block_width, profile.platform_height))

	var band := WorldPlan.StructureBand.new()
	band.id = def.id
	band.level = level
	band.mirrored = mirrored
	var top_y := bottom_y - def.span()
	band.rect = Rect2(0.0, top_y - profile.structure_clearance, profile.world_width,
		def.span() + profile.platform_height + 2.0 * profile.structure_clearance)
	plan.structures.append(band)


## Platform rows, bottom to top. This is the only section that draws.
static func _plan_platforms(profile: WorldProfile,
		plan: WorldPlan, max_depth: float, dividers_y: Array[float]) -> void:
	var current_y := max_depth - profile.row_start_offset

	while current_y > profile.row_top_y:
		var progress := 1.0 - (maxf(current_y, 0.0) / max_depth)
		var step_y := lerpf(profile.row_step_bottom, profile.row_step_top, progress)

		# Rows too close to a divider are suppressed — before the chance draw,
		# so a suppressed row consumes nothing from the stream.
		var near_divider := false
		for div_y in dividers_y:
			if absf(current_y - div_y) < profile.divider_clearance:
				near_divider = true
				break
		if near_divider:
			current_y -= step_y
			plan.free_zones.append(Rect2(0.0, current_y, profile.world_width, step_y))
			continue

		# Rows inside a set piece's band are suppressed the same way, and for the
		# same reason before the chance draw: a suppressed row consumes nothing.
		# The jitter is counted in, so a row just outside cannot wobble back in.
		var in_structure := false
		for band in plan.structures:
			var band_top := band.rect.position.y - profile.row_jitter
			var band_bottom := band.rect.end.y + profile.row_jitter
			if current_y > band_top and current_y < band_bottom:
				in_structure = true
				break
		if in_structure:
			current_y -= step_y
			continue

		var chance := lerpf(profile.row_chance_bottom, profile.row_chance_top, progress)
		if randf() < chance: # draw 1: does this row spawn
			var max_plats := int(lerpf(profile.per_row_bottom, profile.per_row_top, progress))
			var plat_count := randi_range(1, maxi(1, max_plats)) # draw 2

			for i in range(plat_count):
				var max_b := int(lerpf(profile.blocks_max_bottom, profile.blocks_max_top, progress))
				var blocks := randi_range(profile.blocks_min, maxi(profile.blocks_min, max_b)) # draw 3
				var w := blocks * profile.block_width

				var x := randf_range(profile.side_margin,
					profile.world_width - profile.side_margin - w) # draw 4
				var type_roll := randf() # draw 5
				var p_y := current_y + randf_range(-profile.row_jitter, profile.row_jitter) # draw 6

				if type_roll < profile.static_threshold:
					plan.add_static(WorldPlan.Kind.PLATFORM,
						Rect2(x, p_y, w, profile.platform_height))
				else:
					var mover := WorldPlan.MoverPiece.new()
					mover.position = Vector2(x, p_y)
					mover.size = Vector2(w, profile.platform_height)
					mover.speed = randf_range(profile.move_speed_min, profile.move_speed_max) # draw 7
					mover.delay = randi_range(0, profile.move_delay_max) # draw 8
					if type_roll < profile.horizontal_threshold:
						mover.axis = MovingPlatform.Axis.HORIZONTAL
						mover.travel = randf_range(
							profile.horizontal_travel_min, profile.horizontal_travel_max) # draw 9
					else:
						mover.axis = MovingPlatform.Axis.VERTICAL
						mover.travel = randf_range(
							profile.vertical_travel_min, profile.vertical_travel_max) # draw 9
					plan.movers.append(mover)

		current_y -= step_y
		plan.free_zones.append(Rect2(0.0, current_y, profile.world_width, step_y))
