class_name OptionRow
extends HBoxContainer
## One line of the settings panel, bound to one property of `Settings`.
##
## The row holds no state of its own. It shows whatever `Settings.<key>` is,
## writes the property when its control moves — which applies and saves it at
## once, so there is no Apply button to forget — and listens for the property
## changing behind its back, which is what RESET TO DEFAULTS and the `M` key do.
##
## One script serves every kind of row: a scene with an `HSlider` named
## `Slider` is a level from 0 to 1, shown as a percentage; a scene with a
## `CheckButton` named `Toggle` is a switch; a scene with an `OptionButton`
## named `Choice` is one of a few named values. Which one a row is, is which
## scene it was instanced from — OptionSlider, OptionToggle or OptionChoice.tscn.
##
## `title` is English and stays English: the Title label translates it itself,
## and does so again whenever the language changes.

## The `Settings` property this row edits.
@export var key: StringName = &""
@export var title: String = ""
## Played when a level changes, so the player hears what they just set. Empty
## for a row whose change is silent — or audible by itself, like the music.
@export var preview_sound: StringName = &""
## A choice row only: the values the setting may take, in the order offered...
@export var choices: PackedStringArray = []
## ...and what each is called on screen. Translated like any other text unless
## it is a name that must read the same in every language — a language's own
## name for itself is the one that matters here.
@export var choice_names: PackedStringArray = []
## A toggle row only, for a setting that is a word rather than a bool: what the
## switch writes when turned on, and when turned off. Any other value shows as
## off — `share_runs` reads "unasked" until somebody answers, and an unanswered
## question has to look like the "no" it means. Empty for a plain bool.
@export var on_value: String = ""
@export var off_value: String = ""

## True while the row is copying a value IN from Settings, so that writing the
## control does not write the property straight back.
var _syncing: bool = false

@onready var title_label: Label = $Title
@onready var slider: HSlider = get_node_or_null(^"Slider")
@onready var value_label: Label = get_node_or_null(^"Value")
@onready var toggle: CheckButton = get_node_or_null(^"Toggle")
@onready var choice: OptionButton = get_node_or_null(^"Choice")


func _ready() -> void:
	title_label.text = title
	if slider != null:
		slider.value_changed.connect(_on_slider_moved)
	if toggle != null:
		toggle.toggled.connect(_on_toggled)
	if choice != null:
		for i in choices.size():
			choice.add_item(choice_names[i] if i < choice_names.size() else choices[i], i)
		choice.item_selected.connect(_on_chosen)
	Settings.changed.connect(_on_setting_changed)
	# A slider has no focus frame in Godot — only a brighter grabber — which is
	# too little to find on a screen full of them, so the whole row says which
	# one the pad is on by lighting its title. The colour is the theme's.
	var held := control()
	if held != null:
		held.focus_entered.connect(_show_focus.bind(true))
		held.focus_exited.connect(_show_focus.bind(false))
	refresh()


## Show what the setting is now.
func refresh() -> void:
	_syncing = true
	var value: Variant = Settings.get(key)
	if slider != null:
		slider.value = float(value)
		value_label.text = "%d%%" % roundi(float(value) * 100.0)
	if toggle != null:
		toggle.button_pressed = str(value) == on_value if on_value != "" else bool(value)
	if choice != null:
		choice.select(choices.find(str(value)))
	_syncing = false


## What takes the keyboard when this row is the first on the panel.
func control() -> Control:
	if slider != null:
		return slider
	return toggle if toggle != null else choice


func _on_slider_moved(value: float) -> void:
	if _syncing:
		return
	Settings.set(key, value)
	if preview_sound != &"":
		Audio.play(preview_sound)


func _on_toggled(on: bool) -> void:
	if _syncing:
		return
	if on_value != "":
		Settings.set(key, on_value if on else off_value)
	else:
		Settings.set(key, on)
	Audio.play(&"ui_click")


func _on_chosen(index: int) -> void:
	if _syncing or index < 0 or index >= choices.size():
		return
	Settings.set(key, choices[index])
	Audio.play(&"ui_click")


func _on_setting_changed(changed_key: StringName) -> void:
	if changed_key == key:
		refresh()


func _show_focus(on: bool) -> void:
	title_label.theme_type_variation = &"FocusTitle" if on else &""
