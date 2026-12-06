class_name MenuPanel
extends Control
## A panel that opens over a screen and closes back onto it: settings, the
## controls list.
##
## It is a panel rather than a scene of its own for the reason CharacterSelect
## is one — the main menu and the pause overlay both need it, and it is the same
## panel in both.
##
## The focus is this class's job, not each screen's: opening puts it on
## `initial_focus()`, and closing hands it back to whatever held it when the
## panel opened. A screen that also listens for `closed` and grabs the focus
## itself still wins — the hand-back only fills a vacuum — but none has to, so a
## panel opened from somewhere new cannot leave a pad pointing at nothing. While
## it is up, the screen beneath is switched off for focus (`UIFocus.confine`),
## so no direction walks out of the panel onto buttons hidden under the dim.
##
## It has to run while the tree is paused, because one of the two places it
## lives is the pause overlay. That is `process_mode = Always` on the root of
## each panel's scene, where it can be seen, rather than a line in here.

signal closed

## What takes the keyboard when the panel opens.
@export var first_focus: NodePath

## Whoever held the keyboard when the panel opened.
var _opener: Control


func open() -> void:
	var held := UIFocus.owner_of(self)
	if held != null and not is_ancestor_of(held):
		_opener = held
	visible = true
	UIFocus.give(initial_focus(), self)


## What takes the keyboard when the panel opens. A panel whose answer is only
## known at runtime — which climber is picked — overrides this.
func initial_focus() -> Control:
	return get_node_or_null(first_focus) as Control


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()
	UIFocus.hand_back(_opener, self)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		UIFocus.confine(self, is_visible_in_tree())
	elif what == NOTIFICATION_EXIT_TREE:
		UIFocus.confine(self, false)


func _unhandled_input(event: InputEvent) -> void:
	if not visible or event.is_echo():
		return
	if UIFocus.recover(event, self, initial_focus()):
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
