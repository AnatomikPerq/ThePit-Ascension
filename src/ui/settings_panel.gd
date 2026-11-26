class_name SettingsPanel
extends MenuPanel
## The settings screen: one row per thing in `Settings`, a reset, and a way back.
##
## Every row is authored in SettingsPanel.tscn and bound to a property by name
## (see OptionRow), so this script has nothing to do but the two buttons. There
## is no Apply: a row writes the setting as it moves and the setting saves
## itself.

@onready var reset_btn: Button = $Frame/Box/Buttons/ResetBtn
@onready var back_btn: Button = $Frame/Box/Buttons/BackBtn


func _ready() -> void:
	reset_btn.pressed.connect(_on_reset)
	back_btn.pressed.connect(_on_back)


func _on_reset() -> void:
	Audio.play(&"ui_click")
	Settings.reset_to_defaults()


func _on_back() -> void:
	Audio.play(&"ui_click")
	close()
