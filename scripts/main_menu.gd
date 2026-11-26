extends Control
## Main menu behaviour. The whole layout — the pit behind it, the logo, the
## button column, the climber on her plinth — is authored in MainMenu.tscn; this
## script wires the buttons and fills in what is about THIS machine: who is
## picked, what she has managed, which keys do what.
##
## Three panels open over it — character select, settings, controls — and each
## is a scene of its own instanced here, the same ones the lobby and the pause
## overlay use. While one is up the menu's own keys are its business.

@onready var logo: TextureRect = $Logo
@onready var best_label: Label = $BestScore
@onready var start_btn: Button = $UI/StartBtn
@onready var character_btn: Button = $UI/CharacterBtn
@onready var seed_edit: LineEdit = $UI/Seed
@onready var climber_sprite: AnimatedSprite2D = $Climber/Sprite
@onready var climber_name: Label = $Climber/Name
@onready var climber_record: Label = $Climber/Record
@onready var help: Label = $Help
@onready var character_select: CharacterSelect = $CharacterSelect
@onready var settings_panel: SettingsPanel = $SettingsPanel
@onready var controls_panel: ControlsPanel = $ControlsPanel


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.07, 0.02, 0.03))
	if Game.best_score > 0:
		best_label.text = "BEST SCORE  %d" % Game.best_score
		best_label.visible = true
	start_btn.pressed.connect(_start_game)
	character_btn.pressed.connect(character_select.open)
	character_select.closed.connect(_on_panel_closed.bind(character_btn))
	# One button, not two. It used to be MULTIPLAYER (open a port on your own
	# machine) and JOIN A SERVER (somebody else's dedicated one) side by side —
	# a distinction a player had to already understand in order to choose between
	# them. Both live inside the browser now, under the list of servers, which is
	# the thing somebody opening the game for the first time can actually use.
	$UI/MultiplayerBtn.pressed.connect(Router.to_multiplayer)
	$UI/SettingsBtn.pressed.connect(_open_panel.bind(settings_panel))
	$UI/ControlsBtn.pressed.connect(_open_panel.bind(controls_panel))
	settings_panel.closed.connect(_on_panel_closed.bind($UI/SettingsBtn))
	controls_panel.closed.connect(_on_panel_closed.bind($UI/ControlsBtn))
	$UI/QuitBtn.pressed.connect(func() -> void: get_tree().quit())
	seed_edit.text_submitted.connect(func(_text: String) -> void: _start_game())
	# The keys named here are read off the InputMap, so the line cannot go on
	# promising a key that has been bound to something else.
	help.text = "%s — start      %s — quit      %s — music" % [
		KeyNames.first(&"ui_accept"), KeyNames.first(&"ui_cancel"),
		KeyNames.first(&"music_toggle")]
	_refresh_character()
	_pulse_logo()
	start_btn.grab_focus()


## Whoever is picked, standing on the menu with what she has managed so far.
func _refresh_character() -> void:
	var def := Game.character_def()
	character_btn.text = "CHARACTER: %s" % def.display_name
	climber_sprite.sprite_frames = def.frames
	climber_sprite.play(&"standing")
	climber_name.text = def.display_name
	climber_name.add_theme_color_override(&"font_color", def.accent)
	climber_record.text = Game.record_of(def.id).summary()


func _pulse_logo() -> void:
	var tw := create_tween()
	tw.set_loops()
	tw.tween_property(logo, "modulate", Color(1.18, 1.1, 1.0), 1.4)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(logo, "modulate", Color.WHITE, 1.4)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _open_panel(panel: MenuPanel) -> void:
	Audio.play(&"ui_click")
	panel.open()


## Focus goes back to the button that opened the panel, so the keyboard is
## never left pointing at something that is no longer on screen.
func _on_panel_closed(opener: Control) -> void:
	_refresh_character()
	opener.grab_focus()


func _panel_open() -> bool:
	return character_select.visible or settings_panel.visible or controls_panel.visible


func _unhandled_input(event: InputEvent) -> void:
	# Named actions, not raw physical keycodes. The menu used to match
	# event.physical_keycode directly, which meant these keys could not be
	# rebound and could not be driven by anything outside a real keyboard —
	# the end-to-end suite could boot the menu and then had no way to leave it.
	# ui_accept and ui_cancel are Godot's built-ins, so a gamepad works too.
	if event.is_echo() or _panel_open():
		return
	if event.is_action_pressed(&"ui_accept"):
		_start_game()
	elif event.is_action_pressed(&"ui_cancel"):
		get_tree().quit()
	elif event.is_action_pressed(&"music_toggle"):
		Audio.toggle_music()
	else:
		return
	get_viewport().set_input_as_handled()


func _start_game() -> void:
	Audio.play(&"ui_confirm")
	Router.start_run(seed_from(seed_edit.text))


## What the seed box means. Empty is 0, which rolls a fresh pit; digits are that
## number; anything else is hashed, so a word works as a seed and two people who
## type the same word get the same pit. Never 0 for something that was typed —
## 0 means "roll one", and a typed seed that rolled a random pit would be a lie.
static func seed_from(text: String) -> int:
	var typed := text.strip_edges()
	if typed == "":
		return 0
	var value := typed.to_int() if typed.is_valid_int() else int(typed.hash())
	value = absi(value)
	return value if value != 0 else 1
