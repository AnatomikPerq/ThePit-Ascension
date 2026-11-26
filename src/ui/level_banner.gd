class_name LevelBanner
extends Control
## The line that greets a climber crossing into a level: its number, and the
## name the WorldTheme gives it. Arrives, holds, leaves — all of it one
## AnimationPlayer clip, so how long it stays is edited in the scene.

@onready var level_label: Label = $Level
@onready var title_label: Label = $Title
@onready var anim: AnimationPlayer = $AnimationPlayer


## `title` may be empty: a level past the end of the theme's list has no name,
## and the banner is then just the number.
func announce(level: int, total: int, title: String) -> void:
	level_label.text = "LEVEL %d / %d" % [level, total]
	title_label.text = title
	title_label.visible = title != ""
	anim.stop()
	anim.play(&"announce")
