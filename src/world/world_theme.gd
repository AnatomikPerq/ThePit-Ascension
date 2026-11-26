class_name WorldTheme
extends Resource
## The look of one world: shaft textures and the background sky.
## A future world is this theme swapped out under the same WorldProfile —
## or the same theme under different numbers.


## Source PNGs are authored at half scale (the ×2 legacy of the Pygame
## original), so every piece of shaft geometry is drawn at this factor.
@export var pixel_scale: float = 2.0

@export var wall_texture: Texture2D
@export var floor_texture: Texture2D
@export var divider_texture: Texture2D
@export var platform_texture: Texture2D

## Background clear color, sampled by ascent progress
## (0 = the bottom of the pit, 1 = the surface).
@export var background_by_ascent: Gradient

@export_group("Mood")
## Everything in this group is sampled on the same axis as the background:
## 0 = the bottom of the pit, 1 = the surface. Each one is a Gradient rather than
## a pair of colours because the climb is supposed to read as a handful of
## distinct PLACES, not one slow fade — a gradient can hold a colour flat across
## a pair of levels and then turn it over in the space of a divider.
##
## A world that leaves one of these empty simply does not get that effect: see
## `mood()`.

## What the gameplay layer is multiplied by — the world's CanvasModulate.
##
## This is how dark the pit is, and it is the one number here with a hard floor:
## a golem falling in from 1200 px above a climber has to be visible long before
## her own light reaches it. Darkness that hides a threat is a difficulty setting
## nobody chose. Mood comes from the hue; keep the value up.
@export var ambient_by_ascent: Gradient
## The air. Backdrop layers fade towards it with distance and it is what clings
## to the walls of the shaft. Slightly lighter than the background at every depth
## — a heap seen through it has to stand off the void behind, however faintly.
@export var fog_by_ascent: Gradient
## Multiplies the backdrop's textures before the air gets at them.
@export var backdrop_tint_by_ascent: Gradient
## The light every climber carries. The colour is the colour; the ALPHA IS THE
## ENERGY, so one gradient says both what the lamp looks like and how much of it
## there is. It fades out towards the surface on purpose: the ambient up there is
## already near white, and a lamp on top of daylight pushes everything it touches
## past white and into the glow.
@export var lamp_by_ascent: Gradient
## Tint of whatever is drifting in the air: embers at the bottom, something
## colder by the top.
@export var motes_by_ascent: Gradient

## What each level is called, bottom to top — the line under "LEVEL 3 / 8" on the
## banner that greets a climber crossing into it. A level past the end of the
## list simply has no name, so a world with more levels than names still works.
@export var level_titles: PackedStringArray = PackedStringArray()


## `level` counts from 1 at the bottom of the pit.
func title_for_level(level: int) -> String:
	if level < 1 or level > level_titles.size():
		return ""
	return level_titles[level - 1]


## Ascent progress for a depth: 0 at the bottom of a pit `max_depth` deep, 1 at
## the surface. The one place the axis every gradient above is sampled on is
## defined, so the backdrop, the light and the clear colour cannot disagree
## about where "halfway up" is.
static func ascent_at(y: float, max_depth: float) -> float:
	if max_depth <= 0.0:
		return 0.0
	return clampf(1.0 - y / max_depth, 0.0, 1.0)


## One of the mood gradients at `ascent`, or `fallback` for a theme that never
## filled it in. Everything that reads a mood goes through here, so a new world
## with half its gradients missing renders plainly instead of crashing on null.
static func mood(gradient: Gradient, ascent: float, fallback: Color = Color.WHITE) -> Color:
	if gradient == null:
		return fallback
	return gradient.sample(clampf(ascent, 0.0, 1.0))


func texture_for(kind: WorldPlan.Kind) -> Texture2D:
	match kind:
		WorldPlan.Kind.WALL:
			return wall_texture
		WorldPlan.Kind.FLOOR:
			return floor_texture
		WorldPlan.Kind.DIVIDER:
			return divider_texture
		_:
			return platform_texture
