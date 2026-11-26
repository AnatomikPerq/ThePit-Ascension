class_name Atmosphere
extends Node2D
## Everything about the pit that is there to be looked at and not to be stood on:
## the backdrop, the darkness and the glow, the sky over the mouth of the shaft,
## the shade along its walls and the chains under its platforms.
##
## It is one node in World.tscn on purpose. World knows two things about it —
## "here is the world I built, dress it" and "the eye is this far up" — and the
## rest is in here and in the scenes under it. Nothing in the simulation reads
## any of it, and a dedicated server calls `strip()` and never thinks about it
## again.
##
## What changes with the climb is all `WorldTheme` gradients, sampled at one
## ascent value: how dark the gameplay layer is (`Ambient`, a CanvasModulate),
## what the climbers' lamps look like (`lamp`), the air the backdrop sits in, and
## the colour of whatever is drifting past the camera.

const CHAIN_SCENE: PackedScene = preload("res://scenes/fx/PlatformChain.tscn")

## The embers the camera carries. They live under the Camera2D so they follow
## it, which puts them outside this scene; World.tscn points this at them.
@export var motes: CPUParticles2D
## How much brighter than their colour the motes are drawn. Above 1 they are
## past white and the glow picks them up — sparks rather than dust.
@export_range(0.5, 6.0, 0.05) var motes_gain: float = 1.8

@export_group("Dressing")
## How likely a static platform is to have something hanging under it.
@export_range(0.0, 1.0, 0.01) var chain_chance: float = 0.3
@export var chain_length_min: float = 40.0
@export var chain_length_max: float = 200.0
## A chain keeps this far in from the ends of its platform.
@export var chain_inset: float = 14.0
## How far the darkness along a wall reaches into the shaft, in wall-shade
## textures: 1 is the texture's own width.
@export var shade_reach: float = 1.0
## How much of the air's colour is left in the shade. The rest is black.
@export_range(0.0, 1.0, 0.01) var shade_tint: float = 0.3
## How far past the walls and the floor the ground is filled in. Only a
## spectator's zoomed-out camera ever sees it.
@export var rock_reach: float = 6000.0

## What the climbers' lamps should be showing right now: RGB is the colour, alpha
## the energy. See `light()`.
var lamp: Color = Color(1.0, 0.85, 0.65, 0.5)

var _theme: WorldTheme
var _ascent: float = -1.0

@onready var glow: WorldEnvironment = $Glow
@onready var ambient: CanvasModulate = $Ambient
@onready var backdrop: Backdrop = $Backdrop
@onready var surface: Node2D = $Surface
@onready var shade_left: Sprite2D = $Shaft/ShadeLeft
@onready var shade_right: Sprite2D = $Shaft/ShadeRight
@onready var rock_left: ColorRect = $Shaft/RockLeft
@onready var rock_right: ColorRect = $Shaft/RockRight
@onready var rock_below: ColorRect = $Shaft/RockBelow
@onready var chains: Node2D = $Chains


## Fit the dressing to the world that was just built. Once, from World._ready,
## after WorldBuilder has run — `platforms` is the node it built into.
##
## Nothing here is part of the level: it reads the geometry and never writes it,
## and its dice are its own. The global random stream belongs to the generator
## and the spawner, and a decoration that drew from it would change which enemy
## falls next depending on whether anybody was watching.
func dress(profile: WorldProfile, platforms: Node, world_seed: int) -> void:
	_theme = profile.theme
	backdrop.theme = _theme
	var depth := profile.max_depth()
	var width := profile.world_width

	# The shade is one strip of texture repeated down the whole shaft, mirrored
	# for the far wall.
	var strip := shade_left.texture.get_size()
	var region := Rect2(0.0, 0.0, strip.x, depth / shade_left.scale.y)
	shade_left.position = Vector2.ZERO
	shade_left.region_rect = region
	shade_left.scale.x = absf(shade_left.scale.y) * shade_reach
	shade_right.position = Vector2(width, 0.0)
	shade_right.region_rect = region
	shade_right.scale.x = -absf(shade_right.scale.y) * shade_reach

	# Solid ground outside the shaft, so a camera that can see past the walls
	# sees earth and not the backdrop carrying on behind them.
	var wall := profile.wall_thickness
	_place(rock_left, Rect2(-wall - rock_reach, 0.0, rock_reach, depth + rock_reach))
	_place(rock_right, Rect2(width + wall, 0.0, rock_reach, depth + rock_reach))
	_place(rock_below, Rect2(-wall, depth, width + wall * 2.0, rock_reach))

	_hang_chains(platforms, world_seed)
	_ascent = -1.0


## The eye is this far up the pit: 0 at the bottom, 1 at the surface. Called
## every frame; does nothing when the answer has not moved.
func set_ascent(value: float) -> void:
	value = clampf(value, 0.0, 1.0)
	if absf(value - _ascent) < Backdrop.ASCENT_STEP:
		return
	_ascent = value
	backdrop.set_ascent(value)
	if _theme == null:
		return
	ambient.color = WorldTheme.mood(_theme.ambient_by_ascent, value)
	lamp = WorldTheme.mood(_theme.lamp_by_ascent, value, lamp)
	var air := WorldTheme.mood(_theme.fog_by_ascent, value, Color.BLACK)
	var shade := Color.BLACK.lerp(air, shade_tint)
	shade_left.modulate = shade
	shade_right.modulate = shade
	if motes != null:
		# The particles' own `color`, not `modulate`: Embers.tscn is also behind
		# the menus, where nothing sets it and it keeps the orange it was authored
		# with.
		var mote := WorldTheme.mood(_theme.motes_by_ascent, value)
		motes.color = Color(mote.r * motes_gain, mote.g * motes_gain, mote.b * motes_gain)


## Hand the current lamp to everybody carrying one. `avatars` is the world's own
## roster rather than a group query: every room on a server stands in the same
## coordinates, and "all the lamps in the tree" is a question with the wrong
## answer the moment there are two of them.
func light(avatars: Array) -> void:
	for avatar: Node in avatars:
		if not is_instance_valid(avatar):
			continue
		var carried := avatar.get_node_or_null(^"Lamp") as MoodLamp
		if carried != null:
			carried.set_mood(lamp)


## A dedicated server has nobody to show this to. Turned off rather than freed,
## for the reason World gives: a server whose tree is a different shape from a
## client's is a server whose packets land nowhere.
func strip() -> void:
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED
	glow.environment = null
	if motes != null:
		motes.emitting = false
		motes.process_mode = Node.PROCESS_MODE_DISABLED


func _place(rock: ColorRect, where: Rect2) -> void:
	rock.position = where.position
	rock.size = where.size


## A chain or two under some of the static platforms. Movers are left alone: a
## chain is a child of this scene, not of the platform, so it would be left
## hanging in the air when the platform slid away.
func _hang_chains(platforms: Node, world_seed: int) -> void:
	for old in chains.get_children():
		old.queue_free()
	var dice := RandomNumberGenerator.new()
	dice.seed = hash([world_seed, name])
	for piece in platforms.get_children():
		var body := piece as StaticBody2D
		# A mover is an AnimatableBody2D, which IS a StaticBody2D as far as `as`
		# is concerned — so it has to be turned away by name.
		if body == null or body is AnimatableBody2D or not body.is_in_group(&"platform"):
			continue
		# One draw per platform whether or not it is used, so removing a platform
		# from the plan does not reshuffle the chains on every other one.
		var roll := dice.randf()
		var along := dice.randf()
		var length := dice.randf_range(chain_length_min, chain_length_max)
		if roll >= chain_chance:
			continue
		var shape := body.get_node_or_null(^"CollisionShape2D") as CollisionShape2D
		var box := shape.shape as RectangleShape2D if shape != null else null
		if box == null or box.size.x <= chain_inset * 2.0:
			continue
		var half := box.size * 0.5
		var chain: PlatformChain = CHAIN_SCENE.instantiate()
		chain.position = chains.to_local(body.global_position + Vector2(
			lerpf(-half.x + chain_inset, half.x - chain_inset, along), half.y))
		chains.add_child(chain)
		chain.hang(length)
		body.tree_exiting.connect(chain.let_go)
