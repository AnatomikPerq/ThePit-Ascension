class_name HudHeart
extends TextureRect
## One heart on the HUD's row. It knows two things: which of its two drawings
## to show, and that changing between them is worth a beat — a heart that
## simply swaps texture is a heart nobody saw leave.
##
## Authored as a scene so the row is built by instancing rather than by
## `TextureRect.new()` and five property assignments in a function.

@export var full_texture: Texture2D
@export var empty_texture: Texture2D

## Whether this heart is one the climber still has. Assigning it after the
## heart is on screen plays the beat; assigning it before `_ready` only sets
## the drawing, so a freshly built row does not flinch.
var full: bool = true:
	set(value):
		var changed := full != value
		full = value
		texture = full_texture if full else empty_texture
		if changed and is_node_ready():
			anim.stop()
			anim.play(&"gained" if full else &"lost")

@onready var anim: AnimationPlayer = $AnimationPlayer


func _ready() -> void:
	texture = full_texture if full else empty_texture
