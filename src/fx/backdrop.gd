class_name Backdrop
extends Node2D
## What is behind the pit: the far wall of heaped drones, the structure crossing
## the shaft, the chains by the walls, and the air they are all seen through.
##
## Every layer is a `Parallax2D` with a tileable texture from assets/backdrop/
## (cut by tools/art/build_backdrop.py out of the game's own sprites), so there
## is no scrolling arithmetic here at all — the engine does it. What this script
## does is the one thing the engine cannot: it knows how far up the pit the eye
## is, and repaints the air to match.
##
## Standalone by design. It needs no World, only a `Camera2D` somewhere in the
## viewport (and not even that, if all it has to do is drift): the main menu can
## instance this same scene behind its buttons, set `ascent` to whichever mood it
## likes and `auto_scroll` to a few pixels a second.
##
## Nothing here is simulation. A dedicated server hides it and stops it
## processing — see World._strip_presentation.

## The pit is seen from one place at a time, and that place moves a few pixels a
## frame. Below this much change in ascent the colours are the same colours.
const ASCENT_STEP: float = 0.0004

## Where the gradients come from. The same resource the world is built from, so
## a second world brings its own moods with it.
@export var theme: WorldTheme:
	set(value):
		theme = value
		_repaint()

## 0 = the bottom of the pit, 1 = the surface. Set it and the whole backdrop
## moves to that mood. World calls `set_ascent()` every frame; a menu can simply
## leave a value here in the inspector.
@export_range(0.0, 1.0, 0.001) var ascent: float = 0.0: set = set_ascent

## Drift, in pixels a second, for a backdrop nothing is scrolling. Each layer
## takes it scaled by its own depth, so a slow drift still has parallax in it.
## Zero in a run — the camera is what moves there.
@export var auto_scroll: Vector2 = Vector2.ZERO: set = set_auto_scroll

## How far the falling debris stands off the air: 0 is the air's own colour, and
## each step up adds that much of the backdrop tint on top of it.
@export_range(0.0, 1.0, 0.01) var debris_presence: float = 0.2

var _fitted_zoom: float = 1.0
var _layers: Array[Parallax2D] = []
var _fogged: Array[ShaderMaterial] = []

@onready var _fill: ColorRect = $Void/Fill
@onready var _debris: CPUParticles2D = $Drift/Debris


func _ready() -> void:
	for child in get_children():
		var layer := child as Parallax2D
		if layer == null:
			continue
		_layers.append(layer)
		for piece in layer.get_children():
			var fogged := (piece as CanvasItem).material as ShaderMaterial
			if fogged != null:
				_fogged.append(fogged)
	_repaint()
	set_auto_scroll(auto_scroll)


func _process(_delta: float) -> void:
	# A camera that zooms out sees further than one copy of each texture reaches.
	# Parallax2D repeats on request, so ask for exactly as many as are needed and
	# only when the zoom actually changed — which, outside spectating, is never.
	var camera := get_viewport().get_camera_2d()
	var zoom := camera.zoom.x if camera != null else 1.0
	if not is_equal_approx(zoom, _fitted_zoom):
		_fitted_zoom = zoom
		_fit_repeats(zoom)


func set_ascent(value: float) -> void:
	value = clampf(value, 0.0, 1.0)
	if is_node_ready() and absf(value - ascent) < ASCENT_STEP:
		return
	ascent = value
	_repaint()


func set_auto_scroll(value: Vector2) -> void:
	auto_scroll = value
	for layer in _layers:
		layer.autoscroll = value * layer.scroll_scale


func _repaint() -> void:
	if not is_node_ready() or theme == null:
		return
	var air := WorldTheme.mood(theme.fog_by_ascent, ascent, Color.BLACK)
	var tint := WorldTheme.mood(theme.backdrop_tint_by_ascent, ascent)
	_fill.color = WorldTheme.mood(theme.background_by_ascent, ascent, Color.BLACK)
	for fogged in _fogged:
		fogged.set_shader_parameter(&"fog", air)
		fogged.set_shader_parameter(&"tint", tint)
	# Particles take a CanvasItemMaterial, not the fog shader, so the same fade is
	# done here once instead of per pixel: the air, plus a little of what the
	# thing would look like up close. The sheet they are cut from is drawn light,
	# so this is very nearly the colour they end up.
	_debris.modulate = Color(
		air.r + tint.r * debris_presence,
		air.g + tint.g * debris_presence,
		air.b + tint.b * debris_presence)


## How many copies of a layer it takes to cover what a camera at `zoom` can see.
## At the climbing camera's zoom of 1 the answer is the engine's default.
func _fit_repeats(zoom: float) -> void:
	var view := get_viewport_rect().size
	for layer in _layers:
		var times := 1
		for axis in 2:
			var tile: float = layer.repeat_size[axis]
			if tile <= 0.0:
				continue
			# Parallax2D places copy 0 within one tile before the corner of the
			# UNZOOMED screen, then lays `repeat_times / 2` copies before it and
			# the rest after. `margin` is how much further a zoomed-out view
			# reaches on each side.
			var margin := view[axis] * (1.0 / maxf(zoom, 0.05) - 1.0) * 0.5
			var before := ceili(maxf(margin, 0.0) / tile)
			var after := ceili((view[axis] + maxf(margin, 0.0)) / tile)
			var needed := 1
			while (needed >> 1) < before or needed - (needed >> 1) < after:
				needed += 1
			times = maxi(times, needed)
		layer.repeat_times = times
