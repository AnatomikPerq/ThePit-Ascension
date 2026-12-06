class_name CharacterSelect
extends MenuPanel
## The character-select screen: one plinth per climber, the standing animation
## playing on each.
##
## It is a panel rather than a scene of its own, instanced into both the main
## menu and the lobby, because those are the two places the question comes up
## and the answer is the same in both. It writes the choice to Game, which
## remembers it between runs; the lobby is what tells the other machines.
##
## The keyboard cursor IS the focus: each plinth is a button, the one with the
## focus is the one picked, and pressing it again confirms — the same gesture
## as a second click. It is a MenuPanel so that closing it hands the focus back
## to whichever button opened it, on every screen that has one.

signal picked(id: StringName)

const STAND_SCENE: PackedScene = preload("res://scenes/ui/CharacterStand.tscn")

var _stands: Array[CharacterStand] = []
var _index: int = 0

@onready var row: HBoxContainer = $Row
@onready var confirm_btn: Button = $Buttons/ConfirmBtn


func _ready() -> void:
	confirm_btn.pressed.connect(_confirm)
	_build()


func _build() -> void:
	for character in Game.roster.characters:
		if character == null:
			continue
		var stand: CharacterStand = STAND_SCENE.instantiate()
		row.add_child(stand)
		stand.fill(character)
		stand.pressed.connect(_on_stand_pressed.bind(stand))
		stand.focus_entered.connect(_on_stand_focused.bind(stand))
		_stands.append(stand)


## Show, with the cursor already on whatever this machine last picked.
func open() -> void:
	var current := Game.selected_character
	for i in _stands.size():
		if _stands[i].def.id == current:
			_index = i
	_refresh()
	super.open()


func initial_focus() -> Control:
	return _stands[_index] if _index < _stands.size() else confirm_btn


func _refresh() -> void:
	for i in _stands.size():
		_stands[i].set_selected(i == _index)
	# Up from CONFIRM goes back to the climber it would confirm, not to whichever
	# plinth happens to sit nearest above the button.
	if _index < _stands.size():
		confirm_btn.focus_neighbor_top = confirm_btn.get_path_to(_stands[_index])


## Arriving on a plinth by keyboard or pad picks it. A mouse press also focuses
## the button, on the way down — that one is left to `pressed`, or the first
## click on a new climber would arrive as a second click and confirm her.
func _on_stand_focused(stand: CharacterStand) -> void:
	var at := _stands.find(stand)
	if at < 0 or at == _index or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return
	Audio.play(&"ui_click")
	_index = at
	_refresh()


## Move the pick by `step`, wrapping. The focus follows when it is on the row,
## so the frame and the pick never disagree.
func _step(step: int) -> void:
	var on_row := _stands.has(UIFocus.owner_of(self))
	_index = posmod(_index + step, _stands.size())
	Audio.play(&"ui_click")
	_refresh()
	if on_row:
		_stands[_index].grab_focus()


func _on_stand_pressed(stand: CharacterStand) -> void:
	var at := _stands.find(stand)
	if at < 0:
		return
	Audio.play(&"ui_click")
	# A second click on the stand you are already on confirms it, so picking a
	# climber is one gesture for anyone reaching for the mouse.
	if at == _index:
		_confirm()
		return
	_index = at
	_refresh()


func _confirm() -> void:
	if _stands.is_empty():
		close()
		return
	Audio.play(&"ui_confirm")
	var id: StringName = _stands[_index].def.id
	Game.select_character(id)
	picked.emit(id)
	close()


# Left and right between plinths are focus navigation and never get here; what
# does is the press off either END of the row, which wraps, and A / D, which are
# not navigation keys at all. Cancel is MenuPanel's.
func _unhandled_input(event: InputEvent) -> void:
	if not visible or event.is_echo() or _stands.is_empty():
		return
	if event.is_action_pressed(&"ui_right") or event.is_action_pressed(&"move_right"):
		_step(1)
	elif event.is_action_pressed(&"ui_left") or event.is_action_pressed(&"move_left"):
		_step(-1)
	elif event.is_action_pressed(&"ui_accept") and UIFocus.owner_of(self) == null:
		# A focused plinth or CONFIRM answers accept itself, on the release; this
		# is for the press that finds nothing focused.
		_confirm()
	else:
		super._unhandled_input(event)
		return
	get_viewport().set_input_as_handled()
