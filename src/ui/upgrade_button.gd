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


func fill(def: UpgradeDef, hotkey: String) -> void:
	icon_rect.texture = def.icon
	icon_rect.visible = def.icon != null
	title_label.text = def.title
	subtitle_label.text = def.subtitle
	use_label.text = "always on" if def.key_hint == "" else "on %s" % def.key_hint
	key_label.text = hotkey
	key_cap.visible = hotkey != ""
