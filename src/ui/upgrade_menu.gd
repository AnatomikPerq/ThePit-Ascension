class_name UpgradeMenu
extends Panel
## Upgrade choice panel. It is handed the list of things the climber has not
## taken yet and builds one authored button per entry; the only logic here is
## turning a press into an index into that same list. World decides what the
## index means.
##
## The buttons are instanced from a .tscn rather than assembled out of `new()`
## calls, and the list is variable-length rather than four fixed buttons,
## because the characters do not have the same number of upgrades and the
## pool shrinks as they are taken.

signal chosen(index: int)

const BUTTON_SCENE: PackedScene = preload("res://scenes/ui/UpgradeButton.tscn")

## The actions that take a card, in card order. What they are called is read
## off the InputMap for the device in use, never typed here: this list used to
## be the letters "Z X C V B", which were wrong the moment a pad was picked up.
## A sixth upgrade would simply have no key — the mouse still works.
const HOTKEYS: Array[StringName] = [
	&"upgrade_1", &"upgrade_2", &"upgrade_3", &"upgrade_4", &"upgrade_5",
]
## Physics frames between the menu appearing and accept counting: a quarter of
## a second at the fixed 120 Hz. Long enough to outlast a jump press already on
## its way down, short enough that nobody reading the cards ever meets it.
const ARM_FRAMES: int = 30

@onready var row: HBoxContainer = $Row
@onready var help: Label = $HelpLabel

var _count: int = 0
## The physics frame from which accept chooses a card.
var _armed_at: int = 0


## Show a choice. `upgrades` is the caller's live list; the index that comes back
## on `chosen` indexes it.
func open(upgrades: Array[UpgradeDef]) -> void:
	for child in row.get_children():
		row.remove_child(child)
		child.queue_free()
	_count = upgrades.size()
	for i in upgrades.size():
		var button: UpgradeButton = BUTTON_SCENE.instantiate()
		row.add_child(button)
		button.fill(upgrades[i], HOTKEYS[i] if i < HOTKEYS.size() else &"")
		button.pressed.connect(chosen.emit.bind(i))
	_show_help()
	DeviceTracker.watch(_on_device_changed)
	visible = true
	# The cards are a row of buttons and the focus is the cursor on them: the
	# first is lit the moment the menu opens, so a pad can choose with nothing but
	# the d-pad and accept.
	_armed_at = Engine.get_physics_frames() + ARM_FRAMES
	UIFocus.give(null, row)


## The menu opens in the middle of a climb, under thumbs that were jumping a
## moment ago, and accept is the jump key. So a press of accept in the first
## instant is swallowed rather than spent on whatever card happened to be lit —
## and in a session, where the pit keeps moving and the climber keeps jumping
## while the menu is up, accept on the JUMP key is never a choice at all (Enter,
## a hotkey, a click or a non-jump pad button still is).
func _input(event: InputEvent) -> void:
	if not visible or not event.is_action_pressed(&"ui_accept"):
		return
	var too_soon := Engine.get_physics_frames() < _armed_at
	var mid_climb := not get_tree().paused and event.is_action_pressed(&"jump")
	if too_soon or mid_climb:
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if visible:
		UIFocus.recover(event, row)


## Only the keys of the device in use. On a pad the cards past the third have no
## button of their own, and the highlighted card is taken with A.
func _show_help() -> void:
	var pad := DeviceTracker.pad_active()
	var device := KeyNames.Device.PAD if pad else KeyNames.Device.KEYBOARD
	var keys := PackedStringArray()
	for i in mini(_count, HOTKEYS.size()):
		var key := KeyNames.first(HOTKEYS[i], device)
		if key != "":
			keys.append(key)
	if pad:
		var accept := KeyNames.first(&"ui_accept", device)
		if keys.is_empty():
			help.text = tr("%s to select") % accept
		else:
			help.text = tr("%s to select, or press %s") % [accept, ", ".join(keys)]
		return
	if keys.is_empty():
		help.text = tr("Click to select")
	else:
		help.text = tr("Click to select or press %s") % ", ".join(keys)


func _on_device_changed(_pad: bool) -> void:
	if visible:
		_show_help()


## The help line is formatted here, so a change of language formats it again.
## The cards' names and sentences are English data and translate themselves.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready() and visible:
		_show_help()
