class_name KeyNames
extends RefCounted
## What a key is called on screen, read off the InputMap.
##
## Every hint in the menus that names a key asks here instead of spelling the
## key out, because a key typed into a label is a promise nobody is keeping: the
## main menu went on advertising "Z — strike" and "C — shockwave" for two
## climbers who have neither, and said nothing at all about the mouse. A hint
## built from the binding cannot go stale — rebind the action, or change it in
## project.godot, and every screen that mentions it follows.
##
## Names are short because they are printed on a key cap: ESC rather than
## Escape, LMB rather than Left Mouse Button, an arrow rather than the word.

## Godot's name for a key -> what fits on a cap. Anything not here is shown as
## Godot names it, in capitals.
const SHORT: Dictionary[String, String] = {
	"Escape": "ESC",
	"Enter": "ENTER",
	"Kp Enter": "ENTER",
	"Space": "SPACE",
	"Shift": "SHIFT",
	"Ctrl": "CTRL",
	"Alt": "ALT",
	"Tab": "TAB",
	"Backspace": "BKSP",
	"Delete": "DEL",
	"Insert": "INS",
	"PageUp": "PGUP",
	"PageDown": "PGDN",
	"Left": "←",
	"Right": "→",
	"Up": "↑",
	"Down": "↓",
}

const MOUSE: Dictionary[int, String] = {
	MOUSE_BUTTON_LEFT: "LMB",
	MOUSE_BUTTON_RIGHT: "RMB",
	MOUSE_BUTTON_MIDDLE: "MMB",
	MOUSE_BUTTON_WHEEL_UP: "WHEEL ↑",
	MOUSE_BUTTON_WHEEL_DOWN: "WHEEL ↓",
	MOUSE_BUTTON_XBUTTON1: "MOUSE 4",
	MOUSE_BUTTON_XBUTTON2: "MOUSE 5",
}


## The name of one binding, or "" for a kind of event this does not print —
## a gamepad button has no letter to put on a key cap.
static func of_event(event: InputEvent) -> String:
	var key := event as InputEventKey
	if key != null:
		return _of_key(key)
	var button := event as InputEventMouseButton
	if button != null:
		return MOUSE.get(button.button_index, "MOUSE %d" % button.button_index)
	return ""


## Every key bound to `action`, in the order the InputMap lists them, each name
## once. An action that does not exist answers with nothing rather than an
## error: a hint for a key that is not there is simply not drawn.
static func of_action(action: StringName) -> PackedStringArray:
	var names := PackedStringArray()
	if not InputMap.has_action(action):
		return names
	for event in InputMap.action_get_events(action):
		var text := of_event(event)
		if text != "" and not names.has(text):
			names.append(text)
	return names


## The first key bound to `action` — what a one-line hint has room for.
static func first(action: StringName) -> String:
	var names := of_action(action)
	return names[0] if not names.is_empty() else ""


## Gameplay actions are bound by PHYSICAL key, so WASD is where the fingers are
## on any layout — and the cap has to show what is printed on that key on THIS
## keyboard, which on AZERTY is not the letter in project.godot. The display
## server knows.
##
## A headless one does not, and it must not be asked: it has no keyboard layout
## and answers every call with an ERROR line. That is every row of the controls
## list on every boot of a dedicated server — the main menu is built there for
## one frame before the router replaces it — and it was thirteen lines of error
## at the top of the server's log about nothing at all. The physical code is
## the right answer there: nobody is looking at the caps.
static func _of_key(key: InputEventKey) -> String:
	var code := key.keycode
	if code == KEY_NONE and key.physical_keycode != KEY_NONE:
		if DisplayServer.get_name() != "headless":
			code = DisplayServer.keyboard_get_keycode_from_physical(key.physical_keycode)
		if code == KEY_NONE:
			code = key.physical_keycode
	if code == KEY_NONE:
		return ""
	var named := OS.get_keycode_string(code)
	return SHORT.get(named, named.to_upper())
