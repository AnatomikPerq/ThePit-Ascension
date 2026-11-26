class_name OptionRow
extends HBoxContainer
## One line of the settings panel, bound to one property of `Settings`.
##
## The row holds no state of its own. It shows whatever `Settings.<key>` is,
## writes the property when its control moves — which applies and saves it at
## once, so there is no Apply button to forget — and listens for the property
## changing behind its back, which is what RESET TO DEFAULTS and the `M` key do.
##
## One script serves both kinds of row: a scene with an `HSlider` named
## `Slider` is a level from 0 to 1, shown as a percentage; a scene with a
## `CheckButton` named `Toggle` is a switch. Which one a row is, is which scene
## it was instanced from — OptionSlider.tscn or OptionToggle.tscn.

## The `Settings` property this row edits.
@export var key: StringName = &""
@export var title: String = ""
## Played when a level changes, so the player hears what they just set. Empty
## for a row whose change is silent — or audible by itself, like the music.
@export var preview_sound: StringName = &""

## True while the row is copying a value IN from Settings, so that writing the
## control does not write the property straight back.
var _syncing: bool = false

@onready var title_label: Label = $Title
@onready var slider: HSlider = get_node_or_null(^"Slider")
@onready var value_label: Label = get_node_or_null(^"Value")
@onready var toggle: CheckButton = get_node_or_null(^"Toggle")


func _ready() -> void:
	title_label.text = title
	if slider != null:
		slider.value_changed.connect(_on_slider_moved)
	if toggle != null:
		toggle.toggled.connect(_on_toggled)
	Settings.changed.connect(_on_setting_changed)
	refresh()


## Show what the setting is now.
func refresh() -> void:
	_syncing = true
	var value: Variant = Settings.get(key)
	if slider != null:
		slider.value = float(value)
		value_label.text = "%d%%" % roundi(float(value) * 100.0)
	if toggle != null:
		toggle.button_pressed = bool(value)
	_syncing = false


## What takes the keyboard when this row is the first on the panel.
func control() -> Control:
	return slider if slider != null else toggle


func _on_slider_moved(value: float) -> void:
	if _syncing:
		return
	Settings.set(key, value)
	if preview_sound != &"":
		Audio.play(preview_sound)


func _on_toggled(on: bool) -> void:
	if _syncing:
		return
	Settings.set(key, on)
	Audio.play(&"ui_click")


func _on_setting_changed(changed_key: StringName) -> void:
	if changed_key == key:
		refresh()
