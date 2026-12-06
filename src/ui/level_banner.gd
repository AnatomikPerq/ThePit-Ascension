class_name LevelBanner
extends Control
## The line that greets a climber crossing into a level: its number, and the
## name the WorldTheme gives it. Arrives, holds, leaves — all of it one
## AnimationPlayer clip, so how long it stays is edited in the scene.

@onready var level_label: Label = $Level
@onready var title_label: Label = $Title
@onready var anim: AnimationPlayer = $AnimationPlayer

## The numbers last announced, so the line can be formatted again if the
## language changes while it is up — a run paused on the banner can do that.
var _level: int = 0
var _total: int = 0


## `title` may be empty: a level past the end of the theme's list has no name,
## and the banner is then just the number.
func announce(level: int, total: int, title: String) -> void:
	_level = level
	_total = total
	level_label.text = tr("LEVEL %d / %d") % [level, total]
	# English from the theme; the label translates it, now and on a change.
	title_label.text = title
	title_label.visible = title != ""
	anim.stop()
	anim.play(&"announce")


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready() and _total > 0:
		level_label.text = tr("LEVEL %d / %d") % [_level, _total]
