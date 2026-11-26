class_name PauseOverlay
extends ColorRect
## Pause menu. Three ways out of a paused run — back into it, restart it, or
## leave for the main menu — as real buttons, and two things to do while it is
## stopped: change a setting, look up a key.
##
## The buttons exist because the hotkeys did not cover the ground: leaving for
## the menu mid-run had no key at all (you had to die first), and in a session R
## did nothing whatsoever. The buttons say who may do what, which a line of
## help text cannot: only the host can restart a shared run.
##
## Settings and controls are the same two panels the main menu opens, instanced
## here. Reaching a volume slider used to mean abandoning the climb.

signal resume_pressed
signal restart_pressed
signal menu_pressed

@onready var help: Label = $VBox/Help
@onready var seed_label: Label = $VBox/Seed
@onready var resume_btn: Button = $VBox/Buttons/ResumeBtn
@onready var restart_btn: Button = $VBox/Buttons/RestartBtn
@onready var settings_btn: Button = $VBox/Buttons/SettingsBtn
@onready var controls_btn: Button = $VBox/Buttons/ControlsBtn
@onready var menu_btn: Button = $VBox/Buttons/MenuBtn
@onready var settings_panel: SettingsPanel = $SettingsPanel
@onready var controls_panel: ControlsPanel = $ControlsPanel


func _ready() -> void:
	resume_btn.pressed.connect(resume_pressed.emit)
	restart_btn.pressed.connect(restart_pressed.emit)
	menu_btn.pressed.connect(menu_pressed.emit)
	settings_btn.pressed.connect(_open_panel.bind(settings_panel))
	controls_btn.pressed.connect(_open_panel.bind(controls_panel))
	settings_panel.closed.connect(settings_btn.grab_focus)
	controls_panel.closed.connect(controls_btn.grab_focus)
	visibility_changed.connect(_on_visibility_changed)


## Which pit this is. Shown so a run worth repeating — or worth sending to
## somebody — can be typed into the main menu's seed box.
func set_seed(world_seed: int) -> void:
	seed_label.text = "SEED %d" % world_seed
	seed_label.visible = world_seed != 0


func _open_panel(panel: MenuPanel) -> void:
	Audio.play(&"ui_click")
	panel.open()


## Re-read the session state every time the overlay comes up rather than once
## at _ready: the same World instance is paused before and after a peer joins,
## and the host is the only one who may restart.
func _on_visibility_changed() -> void:
	if not visible:
		# In a session the tree keeps running behind the overlay, so a button
		# left holding focus would keep eating the arrow keys — and a panel left
		# open would still be there the next time the overlay came up.
		settings_panel.visible = false
		controls_panel.visible = false
		for button: Button in [resume_btn, restart_btn, settings_btn, controls_btn, menu_btn]:
			button.release_focus()
		return
	# On a dedicated server the button is always offered; whether this player may
	# restart the room is the server's call (`rooms/who_may_restart`) and it says
	# so rather than the client guessing on its behalf.
	var may_restart := not Net.active or Net.is_host() or Hub.on_server()
	restart_btn.visible = may_restart
	restart_btn.text = "RESTART FOR EVERYONE" if Net.active else "RESTART"
	menu_btn.text = _leave_text()
	help.text = _help_text(may_restart)
	# Keyboard first: RESUME takes focus, so Enter is always the safe answer.
	resume_btn.grab_focus()


## The keys are read off the InputMap rather than typed here, so the line keeps
## telling the truth if one of them is ever bound to something else.
func _help_text(may_restart: bool) -> String:
	var resume := "%s — resume" % KeyNames.first(&"pause")
	var music := "%s — music" % KeyNames.first(&"music_toggle")
	if may_restart:
		return "%s      %s — restart      %s" % [resume, KeyNames.first(&"restart"), music]
	return "%s      %s      (only the host can restart)" % [resume, music]


## On a server you leave the ROOM and go back to the browser; the connection and
## the conversation survive it. Anywhere else, leaving is leaving.
func _leave_text() -> String:
	if Hub.on_server():
		return "BACK TO THE ROOMS"
	return "LEAVE SESSION" if Net.active else "MAIN MENU"
