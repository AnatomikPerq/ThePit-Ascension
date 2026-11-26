extends Node
## Settings — autoload for what this machine's player has chosen about how the
## game is presented: how loud, whether it fills the screen, how hard the camera
## is allowed to shake.
##
## Nothing here is simulation. That is why the file lives under `src/ui`, which
## the build fingerprint leaves out: a player moving a volume slider has not
## changed the game a dedicated server is running, and must not be refused by
## one. It is also why a dedicated server — this same binary with `--server` —
## reads no settings file and applies nothing: it has no window to size and no
## speakers.
##
## Every value is a property. Assigning one applies it at once and saves, so a
## settings screen is nothing but controls bound to these names — it never has
## an Apply button to forget, and there is no second copy of the state to drift.
##
## How each one lands:
## - **volumes** are 0..1 and sit ON TOP of the bus layout. `default_bus_layout`
##   authors Music at −18 dB on purpose, and a player's 100% must still mean
##   that mix rather than every bus slammed to 0 dB — so the layout's own level
##   is remembered at startup and the slider is added to it. Zero mutes.
## - **screen shake** and **flashes** are pushed into `Fx` as scale factors. Fx
##   does not know this file exists; it has two numbers that somebody may set.
## - **fullscreen** goes to the window, and is skipped where there is none.

signal changed(key: StringName)

const SAVE_PATH := "user://thepit_settings.cfg"
const SECTION := "settings"

## The buses a player can turn down, by the property that holds each level.
const BUS_OF: Dictionary[StringName, StringName] = {
	&"master_volume": &"Master",
	&"sfx_volume": &"SFX",
	&"music_volume": &"Music",
	&"ui_volume": &"UI",
}

## Every setting there is, in the order a settings screen would list them. The
## one place that knows the list: loading, saving and resetting all walk it.
const KEYS: Array[StringName] = [
	&"master_volume", &"sfx_volume", &"music_volume", &"ui_volume",
	&"music_enabled", &"fullscreen", &"screen_shake", &"flashes", &"show_fps",
]

## Where the file is. A variable so a suite can point it somewhere else, and a
## separate file altogether when this process is a probe or a test run — the
## same two reasons `Game.save_path` has. A probe that presses `M` to see that
## the key is reachable used to turn the developer's music off for good.
var save_path: String = Harness.path_for(SAVE_PATH)

var master_volume: float = 1.0:
	set(value):
		master_volume = clampf(value, 0.0, 1.0)
		_touched(&"master_volume")

var sfx_volume: float = 1.0:
	set(value):
		sfx_volume = clampf(value, 0.0, 1.0)
		_touched(&"sfx_volume")

var music_volume: float = 1.0:
	set(value):
		music_volume = clampf(value, 0.0, 1.0)
		_touched(&"music_volume")

var ui_volume: float = 1.0:
	set(value):
		ui_volume = clampf(value, 0.0, 1.0)
		_touched(&"ui_volume")

## The music track, on or off. The `M` key flips the same switch.
var music_enabled: bool = true:
	set(value):
		music_enabled = value
		_touched(&"music_enabled")

var fullscreen: bool = true:
	set(value):
		fullscreen = value
		_touched(&"fullscreen")

## 0 = the camera never moves for an impact, 1 = as authored.
var screen_shake: float = 1.0:
	set(value):
		screen_shake = clampf(value, 0.0, 1.0)
		_touched(&"screen_shake")

## 0 = no full-screen flash at all, 1 = as authored. A bomb at point blank fills
## the frame with a fireball; that is exactly the kind of thing somebody needs
## to be able to turn down.
var flashes: float = 1.0:
	set(value):
		flashes = clampf(value, 0.0, 1.0)
		_touched(&"flashes")

var show_fps: bool = false:
	set(value):
		show_fps = value
		_touched(&"show_fps")

## bus -> the level the bus layout authored it at.
var _layout_db: Dictionary[StringName, float] = {}
## True once the file has been read. Until then a setter is the script
## initialising its own defaults, which must neither apply nor save.
var _live: bool = false
## Set while several values change at once, so the file is written once.
var _batching: bool = false
var _defaults: Dictionary[StringName, Variant] = {}


func _ready() -> void:
	for key in KEYS:
		_defaults[key] = get(key)
	for bus: StringName in BUS_OF.values():
		var index := AudioServer.get_bus_index(String(bus))
		if index >= 0:
			_layout_db[bus] = AudioServer.get_bus_volume_db(index)
	if ServerBoot.wanted() or ServerBoot.directory_wanted():
		return # no window, no speakers, no player: nothing to read or apply
	_live = true
	load_settings()
	# The M key and the settings screen are the same switch.
	Audio.music_toggled.connect(_on_music_toggled)


## Read the file at `save_path` and apply everything. A key that is missing
## keeps its default, so a file from an older build still loads.
func load_settings() -> void:
	var cf := ConfigFile.new()
	var found := cf.load(save_path) == OK
	_batching = true
	for key in KEYS:
		set(key, cf.get_value(SECTION, String(key), _defaults[key]) if found else _defaults[key])
	_batching = false
	for key in KEYS:
		_apply(key)


func reset_to_defaults() -> void:
	_batching = true
	for key in KEYS:
		set(key, _defaults[key])
	_batching = false
	for key in KEYS:
		_apply(key)
	save_settings()


func save_settings() -> void:
	var cf := ConfigFile.new()
	for key in KEYS:
		cf.set_value(SECTION, String(key), get(key))
	cf.save(save_path)


## The level a bus ends up at for a 0..1 slider: the layout's own level with the
## slider on top of it. Public because a suite checks the arithmetic.
func bus_db(bus: StringName, level: float) -> float:
	return _layout_db.get(bus, 0.0) + linear_to_db(maxf(level, 0.0001))


func _touched(key: StringName) -> void:
	if not _live:
		return
	if not _batching:
		_apply(key)
		save_settings()
	changed.emit(key)


func _apply(key: StringName) -> void:
	if BUS_OF.has(key):
		_apply_volume(BUS_OF[key], float(get(key)))
		return
	match key:
		&"music_enabled":
			if Audio.music_enabled != music_enabled:
				Audio.music_enabled = music_enabled
		&"screen_shake":
			Fx.shake_scale = screen_shake
		&"flashes":
			Fx.flash_scale = flashes
		&"fullscreen":
			_apply_fullscreen()


func _apply_volume(bus: StringName, level: float) -> void:
	var index := AudioServer.get_bus_index(String(bus))
	if index < 0:
		return
	AudioServer.set_bus_mute(index, level <= 0.0)
	AudioServer.set_bus_volume_db(index, bus_db(bus, level))


## Not under a headless display (every probe and suite), and not when the game
## is embedded in the editor's own window, where it is not ours to resize.
func _apply_fullscreen() -> void:
	if DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor():
		return
	var wanted := DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN if fullscreen \
			else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != wanted:
		DisplayServer.window_set_mode(wanted)


func _on_music_toggled(enabled: bool) -> void:
	if music_enabled != enabled:
		music_enabled = enabled
