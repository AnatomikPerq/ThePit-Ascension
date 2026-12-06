class_name DeviceTracker
extends Node
## Which hands are on the game: the keyboard and mouse, or a gamepad.
##
## Every hint on screen names a binding, and a binding is only true for one
## device — "LMB" is a lie to somebody holding a pad. So the hints ask here
## which device gave the last MEANINGFUL input and redraw when `changed` fires.
## Meaningful matters: a pad lying on the desk with a stick drifting a few
## percent, or a mouse nudged by an elbow, must not flip every key cap in the
## game. A stick counts only once it has crossed the dead zone of some action
## in the InputMap — the same dead zones the game itself plays by, so there is
## no second threshold here to disagree with project.godot.
##
## Registered once, as the `InputDevice` autoload, because it has to hear input
## in every scene and while the tree is paused. Callers go through the statics
## below rather than naming the autoload, so a script that uses KeyNames still
## compiles under `-s`, where autoloads do not exist — there the answer is
## simply "keyboard".
##
## It also hides the mouse pointer while the pad is in charge: a cursor parked
## in the middle of the screen (or Uzi's crosshair, frozen where the mouse last
## was) is noise to somebody aiming with a stick.

signal changed(pad: bool)

## How far the mouse has to move in one event to count as the player picking it
## up. Not a tuning number for play — it only separates a hand from a tremor.
const MOUSE_WAKE_PIXELS: float = 3.0

const AUTOLOAD_PATH: NodePath = ^"/root/InputDevice"

var pad: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Input.joy_connection_changed.connect(_on_joy_connection_changed)


## The tracker, or null where there is none (a `-s` script, a bare unit test).
static func active() -> DeviceTracker:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(AUTOLOAD_PATH) as DeviceTracker


## Is the gamepad the device the player is using right now?
static func pad_active() -> bool:
	var tracker := active()
	return tracker != null and tracker.pad


## Call `on_change(pad: bool)` whenever the device flips. Safe where there is no
## tracker: nothing ever flips there.
static func watch(on_change: Callable) -> void:
	var tracker := active()
	if tracker != null and not tracker.changed.is_connected(on_change):
		tracker.changed.connect(on_change)


func set_pad(on: bool) -> void:
	if on == pad:
		return
	pad = on
	_apply_pointer()
	changed.emit(pad)


# _input rather than _unhandled_input: a click on a button is consumed by the
# GUI before it would get here, and it is still the player using the mouse.
func _input(event: InputEvent) -> void:
	if pad:
		if _wakes_keyboard(event):
			set_pad(false)
	elif _wakes_pad(event):
		set_pad(true)


func _wakes_pad(event: InputEvent) -> bool:
	if event is InputEventJoypadButton:
		return event.is_pressed()
	if event is InputEventJoypadMotion:
		for action in InputMap.get_actions():
			if event.is_action_pressed(action):
				return true
	return false


func _wakes_keyboard(event: InputEvent) -> bool:
	if event is InputEventKey or event is InputEventMouseButton:
		return event.is_pressed()
	var motion := event as InputEventMouseMotion
	return motion != null and motion.relative.length() >= MOUSE_WAKE_PIXELS


## The pad was pulled out while it was in charge: whatever is left is a keyboard,
## and the hints should say so before anybody presses anything.
func _on_joy_connection_changed(_device: int, connected: bool) -> void:
	if not connected and pad and Input.get_connected_joypads().is_empty():
		set_pad(false)


func _apply_pointer() -> void:
	if DisplayServer.get_name() == "headless":
		return
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if pad else Input.MOUSE_MODE_VISIBLE
