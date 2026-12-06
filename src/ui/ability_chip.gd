class_name AbilityChip
extends VBoxContainer
## One thing the climber can do, on the HUD: its drawing, the key that uses it,
## and a shade that sweeps off while it recharges.
##
## The HUD builds one per upgrade taken, from that upgrade's own `icon` and
## `key_hint`, and asks the avatar one question a frame —
## `Player.cooldown_left(effect)`. So nothing here knows what a strike or a
## railgun is, and an upgrade added later gets a chip by having an icon.
##
## The dive, which nobody has to unlock, is the same scene with its two exports
## filled in where it is instanced in HUD.tscn.

## Set on an instance authored into a scene. A chip built at runtime is given
## these through fill() instead.
@export var icon_texture: Texture2D
@export var key_text: String = ""
## The InputMap action the chip stands for. When set it wins over `key_text`:
## the cap is read through KeyNames and redrawn when the player picks up the
## other device, so the dive says "S" at the keyboard and "LS ↓" on a pad.
@export var action: StringName = &""

## The `UpgradeDef.Effect` this chip reports the cooldown of, or -1 for a chip
## that has none to report.
var effect: int = -1

var _cooling: bool = false

@onready var icon: TextureRect = $Slot/Icon
@onready var cooldown: TextureProgressBar = $Slot/Cooldown
@onready var key_cap: PanelContainer = $Key
@onready var key_label: Label = $Key/Label
@onready var anim: AnimationPlayer = $AnimationPlayer


func _ready() -> void:
	fill(icon_texture, key_text)
	DeviceTracker.watch(_on_device_changed)


## What it shows. An empty `key` means the upgrade is passive — an extra jump —
## and the key cap is hidden rather than left blank.
func fill(texture: Texture2D, key: String) -> void:
	icon_texture = texture
	key_text = key
	icon.texture = texture
	_show_key()


func _show_key() -> void:
	var key := KeyNames.hint(action) if action != &"" else key_text
	key_label.text = key
	key_cap.visible = key != ""


func _on_device_changed(_pad: bool) -> void:
	_show_key()


## 1.0 just used, 0.0 ready. The frame it comes back is worth a beat: that is
## the moment the player is waiting for, and it happens off in a corner.
func show_cooldown(left: float) -> void:
	cooldown.value = left
	var cooling := left > 0.0
	if _cooling and not cooling:
		pop()
	_cooling = cooling


func pop() -> void:
	anim.stop()
	anim.play(&"ready")
