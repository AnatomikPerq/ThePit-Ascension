class_name MenuPanel
extends Control
## A panel that opens over a screen and closes back onto it: settings, the
## controls list.
##
## It is a panel rather than a scene of its own for the reason CharacterSelect
## is one — the main menu and the pause overlay both need it, and it is the same
## panel in both. Whoever instances it listens for `closed` and puts the focus
## back where it was.
##
## It has to run while the tree is paused, because one of the two places it
## lives is the pause overlay. That is `process_mode = Always` on the root of
## each panel's scene, where it can be seen, rather than a line in here.

signal closed

## What takes the keyboard when the panel opens.
@export var first_focus: NodePath


func open() -> void:
	visible = true
	var target := get_node_or_null(first_focus) as Control
	if target != null:
		target.grab_focus()


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or event.is_echo():
		return
	# `pause` as well as ui_cancel: they are the same key today, and in a run the
	# handler that owns `pause` would otherwise resume the game from under an
	# open panel if the two were ever bound apart.
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		Audio.play(&"ui_click")
		close()
	elif event.is_action_pressed(&"restart"):
		# Swallowed, not acted on. In a paused run R restarts it, and somebody
		# reading the controls list should be able to press the key it names
		# without losing the climb.
		get_viewport().set_input_as_handled()
