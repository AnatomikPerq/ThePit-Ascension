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
##
## And they are for the device in the player's hands (DeviceTracker): an action
## bound to both a key and a pad button answers with the button while the pad is
## in use. An action the pad has no binding for answers with its keys anyway —
## a debug key is still true, and a blank cap is not.

## Which bindings to name. ACTIVE follows DeviceTracker; the other two are for
## a caller that has to talk about one device whatever is in use.
enum Device { ACTIVE, KEYBOARD, PAD }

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

## Pad buttons by their position, named the way the Xbox layout prints them —
## SDL maps every pad onto that layout, so on a PlayStation pad "A" is the cross.
const PAD_BUTTONS: Dictionary[int, String] = {
	JOY_BUTTON_A: "A",
	JOY_BUTTON_B: "B",
	JOY_BUTTON_X: "X",
	JOY_BUTTON_Y: "Y",
	JOY_BUTTON_BACK: "BACK",
	JOY_BUTTON_GUIDE: "HOME",
	JOY_BUTTON_START: "START",
	JOY_BUTTON_LEFT_STICK: "L3",
	JOY_BUTTON_RIGHT_STICK: "R3",
	JOY_BUTTON_LEFT_SHOULDER: "LB",
	JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_DPAD_UP: "DPAD ↑",
	JOY_BUTTON_DPAD_DOWN: "DPAD ↓",
	JOY_BUTTON_DPAD_LEFT: "DPAD ←",
	JOY_BUTTON_DPAD_RIGHT: "DPAD →",
}

## A stick is named for the stick and the way it is pushed; a trigger is just
## its name, because it only goes one way.
const PAD_AXES: Dictionary[int, String] = {
	JOY_AXIS_LEFT_X: "LS",
	JOY_AXIS_LEFT_Y: "LS",
	JOY_AXIS_RIGHT_X: "RS",
	JOY_AXIS_RIGHT_Y: "RS",
	JOY_AXIS_TRIGGER_LEFT: "LT",
	JOY_AXIS_TRIGGER_RIGHT: "RT",
}


## The name of one binding, whatever device it is on, or "" for a kind of
## event this does not print.
static func of_event(event: InputEvent) -> String:
	var key := event as InputEventKey
	if key != null:
		return _of_key(key)
	var button := event as InputEventMouseButton
	if button != null:
		return MOUSE.get(button.button_index, "MOUSE %d" % button.button_index)
	var pad_button := event as InputEventJoypadButton
	if pad_button != null:
		return PAD_BUTTONS.get(pad_button.button_index, "PAD %d" % pad_button.button_index)
	var motion := event as InputEventJoypadMotion
	if motion != null:
		return _of_axis(motion)
	return ""


## Is this binding on a gamepad?
static func is_pad_event(event: InputEvent) -> bool:
	return event is InputEventJoypadButton or event is InputEventJoypadMotion


## Every binding of `action` on `device`, in the order the InputMap lists them,
## each name once. An action that does not exist answers with nothing rather
## than an error: a hint for a key that is not there is simply not drawn.
static func of_action(action: StringName, device: Device = Device.ACTIVE) -> PackedStringArray:
	if not InputMap.has_action(action):
		return PackedStringArray()
	var pad := _wants_pad(device)
	var names := _names(action, pad)
	if names.is_empty() and pad and device == Device.ACTIVE:
		return _names(action, false)
	return names


## The first binding of `action` — what a one-line hint has room for.
static func first(action: StringName, device: Device = Device.ACTIVE) -> String:
	var names := of_action(action, device)
	return names[0] if not names.is_empty() else ""


## The ONE name to print for an ability: on the keyboard a mouse button wins
## over a key when the action has both, because the attacks are designed as the
## two mouse buttons and the keys are the fallback (the strike is "LMB", not the
## "Z" that happens to be listed first). On a pad it is simply the first binding.
static func hint(action: StringName, device: Device = Device.ACTIVE) -> String:
	if action == &"" or not InputMap.has_action(action):
		return ""
	if not _wants_pad(device) or _names(action, true).is_empty():
		for event in InputMap.action_get_events(action):
			if event is InputEventMouseButton:
				return of_event(event)
	return first(action, device)


## Several actions as one word, for a line of text that has no room for a cap
## each: move_up/left/down/right is "WASD" on the keyboard and "LS" on the pad,
## because four names that all start with the same stick are that stick.
static func together(actions: Array[StringName], device: Device = Device.ACTIVE) -> String:
	var names := PackedStringArray()
	for action in actions:
		var one := first(action, device)
		if one != "":
			names.append(one)
	if names.is_empty():
		return ""
	var stem := names[0].get_slice(" ", 0)
	var shared := names[0].contains(" ")
	for one in names:
		shared = shared and one.contains(" ") and one.get_slice(" ", 0) == stem
	return stem if shared else "".join(names)


static func _wants_pad(device: Device) -> bool:
	if device == Device.ACTIVE:
		return DeviceTracker.pad_active()
	return device == Device.PAD


static func _names(action: StringName, pad: bool) -> PackedStringArray:
	var names := PackedStringArray()
	for event in InputMap.action_get_events(action):
		if is_pad_event(event) != pad:
			continue
		var text := of_event(event)
		if text != "" and not names.has(text):
			names.append(text)
	return names


static func _of_axis(motion: InputEventJoypadMotion) -> String:
	var stick: String = PAD_AXES.get(motion.axis, "AXIS %d" % motion.axis)
	match motion.axis:
		JOY_AXIS_LEFT_X, JOY_AXIS_RIGHT_X:
			return stick + (" →" if motion.axis_value > 0.0 else " ←")
		JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_Y:
			return stick + (" ↓" if motion.axis_value > 0.0 else " ↑")
	return stick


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
