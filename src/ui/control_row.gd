class_name ControlRow
extends PanelContainer
## One line of the controls list: what it does, and the keys that do it.
##
## What it does is authored — `title` and `note` are filled in on each row in
## ControlsPanel.tscn. The keys are not: they are read from the InputMap when the
## row enters the tree, so the list is a report of the bindings rather than a
## second copy of them.

const KEY_CAP: PackedScene = preload("res://scenes/ui/KeyCap.tscn")

## The actions this row stands for. Usually one. Two when they are halves of one
## thing — left and right, zoom in and out — and then their keys are shown
## paired up: A D / ← →, not A ← / D →.
@export var actions: Array[StringName] = []
@export var title: String = ""
## A few words of when or how. Empty hides the line.
@export var note: String = ""

@onready var title_label: Label = $Row/Text/Title
@onready var note_label: Label = $Row/Text/Note
@onready var keys_box: HBoxContainer = $Row/Keys


func _ready() -> void:
	title_label.text = title
	note_label.text = note
	note_label.visible = note != ""
	refresh()


## Rebuild the caps from the InputMap as it is now.
func refresh() -> void:
	for cap in keys_box.get_children():
		keys_box.remove_child(cap)
		cap.free()
	var sets := key_sets()
	for i in sets.size():
		for j in sets[i].size():
			var cap: KeyCap = KEY_CAP.instantiate()
			keys_box.add_child(cap)
			cap.show_key(sets[i][j], i > 0 and j == 0)


## The keys as they are grouped on screen: every action's first binding, then
## every action's second, and so on. One action gives one key to a set.
func key_sets() -> Array[PackedStringArray]:
	var by_action: Array[PackedStringArray] = []
	var deepest := 0
	for action in actions:
		var names := KeyNames.of_action(action)
		by_action.append(names)
		deepest = maxi(deepest, names.size())
	var sets: Array[PackedStringArray] = []
	for i in deepest:
		var one := PackedStringArray()
		for names in by_action:
			if i < names.size():
				one.append(names[i])
		sets.append(one)
	return sets


## Every key shown on this row, flat, left to right.
func shown_keys() -> PackedStringArray:
	var out := PackedStringArray()
	for cap: KeyCap in keys_box.get_children():
		out.append(cap.key_name())
	return out
