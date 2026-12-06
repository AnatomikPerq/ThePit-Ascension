class_name UpgradeButton
extends Button
## One card in the upgrade menu: the drawing, the name, one line on what it
## does, the button that will use it, and the key that takes it.
##
## It used to be a name and a key and nothing else, on the argument that four
## sentences side by side are four things to read while the pit is still moving.
## That stopped being true twice over: solo, the pit is paused while the menu is
## up; and with five things to choose four from, "AIR DASH" has to say what it
## is before it can be weighed against a heart. The sentence is the upgrade's
## own `subtitle`, so what the card says is data.

@onready var icon_rect: TextureRect = $Layout/Icon
@onready var title_label: Label = $Layout/Title
@onready var subtitle_label: Label = $Layout/Subtitle
## What button it will be on once taken — the same `key_hint` the HUD chip
## prints — or that it needs none.
@onready var use_label: Label = $Layout/Use
@onready var key_cap: PanelContainer = $Layout/Key
@onready var key_label: Label = $Layout/Key/Label

var _def: UpgradeDef
var _hotkey_action: StringName = &""


## `hotkey_action` is the upgrade_N action that takes this card, or empty for a
## card past the last one — the mouse still works there.
func fill(def: UpgradeDef, hotkey_action: StringName) -> void:
	_def = def
	_hotkey_action = hotkey_action
	icon_rect.texture = def.icon
	icon_rect.visible = def.icon != null
	title_label.text = def.title
	subtitle_label.text = def.subtitle
	_show_keys()
	DeviceTracker.watch(_on_device_changed)


## Both caps name a binding, so both are redrawn when the device changes: the
## card is on screen long enough for somebody to put the mouse down and pick up
## the pad while reading it.
func _show_keys() -> void:
	if _def == null:
		return
	var use := _def.key_hint
	use_label.text = tr("always on") if use == "" else tr("on %s") % use
	# Strictly this device's binding: on a pad, a card past the third has no
	# button of its own (A on the highlighted card takes it), and printing the
	# keyboard's "V" there would send somebody looking for a V on the pad.
	var device := KeyNames.Device.PAD if DeviceTracker.pad_active() else KeyNames.Device.KEYBOARD
	var hotkey := KeyNames.first(_hotkey_action, device) if _hotkey_action != &"" else ""
	key_label.text = hotkey
	key_cap.visible = hotkey != ""


func _on_device_changed(_pad: bool) -> void:
	_show_keys()


## Title and sentence are English data and their labels translate them; the
## "on <key>" line is formatted here, so a change of language formats it again.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_show_keys()
