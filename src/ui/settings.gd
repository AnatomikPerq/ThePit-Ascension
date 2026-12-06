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
## - **language** goes to `TranslationServer`, and is skipped under a harness:
##   every suite and probe reads English text back, and the developer's own
##   choice of Russian must not decide whether they pass.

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
	&"language", &"check_updates", &"share_runs",
]

## What `language` may be. "auto" follows the OS; the others are locales with a
## translation shipped for them ("en" is the msgids themselves).
const LANGUAGES: PackedStringArray = ["auto", "en", "ru"]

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

## "auto", "en" or "ru". Anything else — a file from a build with a language
## this one does not have — is read as "auto" rather than trusted.
var language: String = "auto":
	set(value):
		language = value if LANGUAGES.has(value) else "auto"
		_touched(&"language")

## Ask, once per launch and from the main menu only, whether a newer build has
## been published. It is the one thing a solo game does over the network, so it
## is the one thing with a switch. Nothing is applied here: the menu's update
## panel reads it before it asks.
var check_updates: bool = true:
	set(value):
		check_updates = value
		_touched(&"check_updates")

## Whether a finished run's report may be sent: `RunTelemetry.UNASKED` until the
## player answers, then `YES` or `NO`. A word and not a bool because "nobody has
## asked yet" is the state that decides whether the main menu asks. Anything
## else read from a file is UNASKED — never YES — because a value this build
## cannot read is not an answer anybody gave. Nothing is applied here: the
## Telemetry autoload reads it at the moment it would send.
var share_runs: String = RunTelemetry.UNASKED:
	set(value):
		var answer: Variant = value
		share_runs = answer if answer is String \
				and (answer == RunTelemetry.YES or answer == RunTelemetry.NO) \
				else RunTelemetry.UNASKED
		_touched(&"share_runs")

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
	var answered := share_runs != RunTelemetry.UNASKED
	_batching = true
	for key in KEYS:
		set(key, _defaults[key])
	# The default of `share_runs` is "ask", and a reset is not a reason to ask
	# again somebody who already answered. It does turn sharing off, which is the
	# direction a reset may safely move consent and the only one it may.
	if answered:
		share_runs = RunTelemetry.NO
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
		&"language":
			_apply_language()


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


## The locale a choice of language means. "auto" is Russian for a Russian OS and
## English for everything else: English is what every msgid already is, so it is
## the one answer that is never missing a string. Public and static because a
## suite checks it without touching the live locale.
static func locale_for(choice: String, os_language: String = OS.get_locale_language()) -> String:
	if choice == "auto":
		return "ru" if os_language == "ru" else "en"
	return choice


## Changing the locale is all it takes: Godot sends every node
## NOTIFICATION_TRANSLATION_CHANGED, authored text re-translates itself, and the
## screens that format text in code listen for the same notification.
func _apply_language() -> void:
	if Harness.running():
		return
	var wanted := locale_for(language)
	if TranslationServer.get_locale() != wanted:
		TranslationServer.set_locale(wanted)


func _on_music_toggled(enabled: bool) -> void:
	if music_enabled != enabled:
		music_enabled = enabled
