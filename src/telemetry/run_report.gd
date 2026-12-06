class_name RunReport
extends RefCounted
## One finished run, as the game of a player who agreed to it reports it.
##
## This file is the whole of what is sent, and the whole of what the directory
## will accept: the client fills one in and the server reads one back with the
## same code. That is deliberate. "What do you collect" is answered by reading
## the variables below, and a field cannot be collected on one side without
## appearing here for everybody to see.
##
## What it is for: knowing where the pit is unfair. Which level ends most runs,
## what does the ending, which upgrades are taken and which are passed over —
## questions a developer cannot answer by playing his own game, because he is
## the one player who already knows it.
##
## What is NOT in it, by construction rather than by policy: no name, no
## account, nothing that identifies a machine, an install or a person, and no
## free text. Every string is drawn from a fixed alphabet and a short length,
## so there is nowhere for anything else to ride along. The server does not
## write down the address a report came from, and stamps the DAY it arrived
## rather than the time.
##
## Read back, it is hostile input like anything else off the network: every
## field is checked by type and range, an unknown field is dropped rather than
## stored, and the server keeps the canonical form `to_dict()` writes — never
## the bytes it was sent.

const FORMAT := 1
## A report is a few hundred bytes. This is the ceiling on what is read.
const MAX_BYTES := 4096
const MODES: PackedStringArray = ["solo", "coop", "race"]
const OUTCOMES: PackedStringArray = ["won", "died", "lost", "left"]
const DEVICES: PackedStringArray = ["keys", "pad"]
const MAX_UPGRADES := 16
## Choices one upgrade menu may show.
const MAX_OFFERED := 8
const MAX_CAUSES := 16

const _ID := "abcdefghijklmnopqrstuvwxyz0123456789_"
const _VERSION := "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.+-_"
const _HEX := "0123456789abcdef"
const _DIGITS := "0123456789"

# ── Which build ─────────────────────────────────────────────────────────────
## The build number and its name. Only released builds report, so this is
## never 0.
var build: int = 0
var version: String = ""
## The first twelve characters of the content fingerprint: which pit a seed
## means. Two builds with different content build different pits from one seed.
var content: String = ""

# ── Which run ───────────────────────────────────────────────────────────────
var mode: String = "solo"
## Climbers in the run when it started.
var players: int = 1
var character: String = ""
## The pit's seed, as text: a seed is a 64-bit number and JSON would round it.
var world_seed: String = "0"
## What the player was holding: "keys" or "pad".
var device: String = "keys"

# ── How it ended ────────────────────────────────────────────────────────────
## "won", "died", "lost" — still standing when a rival won the race — or
## "left": walked away mid-climb, which is also an answer.
var outcome: String = "left"
## What took the last heart: an enemy's id, "bomb", "crush", "own_beam",
## "rival". Empty when nothing did.
var cause: String = ""
## Where the climber WAS when it ended — not the highest she got. Somebody who
## fell two levels before dying died two levels down, and that is the level
## the pit killed her on.
var level: int = 1
var level_count: int = 1
## How much of the climb was done at that moment, 0 at the floor and 1 at the
## surface.
var ascent: float = 0.0
var hearts: int = 0
var max_hearts: int = 1

# ── What happened on the way ────────────────────────────────────────────────
var score: int = 0
var kills: int = 0
var max_combo: int = 0
## How long it lasted, in physics ticks — the game's clock, not the wall's. A
## solo run's pauses are in it: the engine's tick counter does not stop for the
## pause menu or an upgrade menu.
var ticks: int = 0
## Upgrades taken, in the order they were taken.
var upgrades: PackedStringArray = []
## What was on the menu each time: `offered[i]` is everything the climber could
## have had when she took `upgrades[i]`. A menu of one is an upgrade that was
## handed over without asking. This is the half that makes the other mean
## something — "taken in 90% of runs" says nothing until it is known how often
## it was the only thing there to take.
var offered: Array[PackedStringArray] = []
## What hurt the climber, and how many times each.
var hurt_by: Dictionary[String, int] = {}

## Why this is not a report, or "" when it is. For logs and tests.
var problem: String = ""


## Read a report off the wire. Always returns an object; ask `is_valid()`.
static func parse(bytes: PackedByteArray) -> RunReport:
	var report := RunReport.new()
	report.problem = report._read(bytes)
	return report


func is_valid() -> bool:
	return problem == ""


## The report in its one canonical form: every field this build knows, and no
## other. What the client sends and what the server stores.
func to_dict() -> Dictionary:
	return {
		"format": FORMAT,
		"game": String(NetProtocol.GAME_ID),
		"build": build,
		"version": version,
		"content": content,
		"mode": mode,
		"players": players,
		"character": character,
		"seed": world_seed,
		"device": device,
		"outcome": outcome,
		"cause": cause,
		"level": level,
		"level_count": level_count,
		"ascent": snappedf(ascent, 0.001),
		"hearts": hearts,
		"max_hearts": max_hearts,
		"score": score,
		"kills": kills,
		"max_combo": max_combo,
		"ticks": ticks,
		"upgrades": Array(upgrades),
		"offered": offered.map(func(menu: PackedStringArray) -> Array: return Array(menu)),
		"hurt_by": hurt_by,
	}


func to_bytes() -> PackedByteArray:
	return JSON.stringify(to_dict()).to_utf8_buffer()


## Would the server accept this report as it stands? The client asks before it
## sends, so a bug in what the game collected is caught on the machine that
## made it and not as a silent refusal somewhere else.
func check() -> String:
	return RunReport.parse(to_bytes()).problem


func _read(bytes: PackedByteArray) -> String:
	if bytes.is_empty() or bytes.size() > MAX_BYTES:
		return "size"
	var json := JSON.new()
	if json.parse(bytes.get_string_from_utf8()) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return "not a json object"
	var data: Dictionary = json.data
	for part: Callable in [_read_build, _read_run, _read_ending, _read_numbers,
			_read_upgrades, _read_hurts]:
		var trouble: String = part.call(data)
		if trouble != "":
			return trouble
	return ""


func _read_build(data: Dictionary) -> String:
	if _whole(data.get("format"), 1, 1) != FORMAT:
		return "format"
	if typeof(data.get("game")) != TYPE_STRING or data["game"] != String(NetProtocol.GAME_ID):
		return "game"
	build = _whole(data.get("build"), 1, 1 << 30)
	if build < 1:
		return "build"
	if not _made_of(data.get("version"), _VERSION, 1, 32):
		return "version"
	version = data["version"]
	if not _made_of(data.get("content"), _HEX, 12, 12):
		return "content"
	content = data["content"]
	return ""


func _read_run(data: Dictionary) -> String:
	if typeof(data.get("mode")) != TYPE_STRING or not MODES.has(data["mode"]):
		return "mode"
	mode = data["mode"]
	players = _whole(data.get("players"), 1, 16)
	if players < 1:
		return "players"
	if not _made_of(data.get("character"), _ID, 1, 32):
		return "character"
	character = data["character"]
	if not _made_of(data.get("seed"), _DIGITS, 1, 20):
		return "seed"
	world_seed = data["seed"]
	if typeof(data.get("device")) != TYPE_STRING or not DEVICES.has(data["device"]):
		return "device"
	device = data["device"]
	return ""


func _read_ending(data: Dictionary) -> String:
	if typeof(data.get("outcome")) != TYPE_STRING or not OUTCOMES.has(data["outcome"]):
		return "outcome"
	outcome = data["outcome"]
	if not _made_of(data.get("cause"), _ID, 0, 32):
		return "cause"
	cause = data["cause"]
	level = _whole(data.get("level"), 1, 64)
	level_count = _whole(data.get("level_count"), 1, 64)
	if level < 1 or level_count < 1 or level > level_count:
		return "level"
	var climbed: Variant = data.get("ascent")
	if (typeof(climbed) != TYPE_FLOAT and typeof(climbed) != TYPE_INT) \
			or is_nan(float(climbed)) or float(climbed) < 0.0 or float(climbed) > 1.0:
		return "ascent"
	ascent = float(climbed)
	hearts = _whole(data.get("hearts"), 0, 32)
	max_hearts = _whole(data.get("max_hearts"), 1, 32)
	return "" if hearts >= 0 and max_hearts >= 1 and hearts <= max_hearts else "hearts"


func _read_numbers(data: Dictionary) -> String:
	score = _whole(data.get("score"), 0, 1000000000)
	kills = _whole(data.get("kills"), 0, 1000000)
	max_combo = _whole(data.get("max_combo"), 0, 1000000)
	# A day of play at 120 ticks a second. Longer than that is not a run.
	ticks = _whole(data.get("ticks"), 0, 120 * 86400)
	for field: String in ["score", "kills", "max_combo", "ticks"]:
		if int(get(field)) < 0:
			return field
	return ""


func _read_upgrades(data: Dictionary) -> String:
	var taken: Variant = data.get("upgrades")
	if typeof(taken) != TYPE_ARRAY or (taken as Array).size() > MAX_UPGRADES:
		return "upgrades"
	upgrades = PackedStringArray()
	for id: Variant in taken:
		if not _made_of(id, _ID, 1, 32):
			return "upgrades"
		upgrades.append(id)
	# One menu per upgrade taken, and what was taken was on it. Anything else
	# is not a record of choices, it is two unrelated lists.
	var menus: Variant = data.get("offered")
	if typeof(menus) != TYPE_ARRAY or (menus as Array).size() != upgrades.size():
		return "offered"
	offered = []
	for i in upgrades.size():
		var menu := _read_menu(menus[i])
		if not menu.has(upgrades[i]):
			return "offered"
		offered.append(menu)
	return ""


## One menu's choices, or an empty list when it is not one.
static func _read_menu(value: Variant) -> PackedStringArray:
	var menu := PackedStringArray()
	if typeof(value) != TYPE_ARRAY or (value as Array).size() > MAX_OFFERED:
		return menu
	for id: Variant in value:
		if not _made_of(id, _ID, 1, 32):
			return PackedStringArray()
		menu.append(id)
	return menu


func _read_hurts(data: Dictionary) -> String:
	var hurts: Variant = data.get("hurt_by")
	if typeof(hurts) != TYPE_DICTIONARY or (hurts as Dictionary).size() > MAX_CAUSES:
		return "hurt_by"
	hurt_by = {}
	for what: Variant in hurts:
		var times := _whole(hurts[what], 1, 100000)
		if not _made_of(what, _ID, 1, 32) or times < 1:
			return "hurt_by"
		hurt_by[String(what)] = times
	return ""


## A whole number inside [low, high], or -1. Godot reads every JSON number as a
## float, so "is it an integer" has to be asked rather than assumed.
static func _whole(value: Variant, low: int, high: int) -> int:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return -1
	var number := float(value)
	if is_nan(number) or is_inf(number) or number != floorf(number):
		return -1
	if number < float(low) or number > float(high):
		return -1
	return int(number)


## Is `value` a string of between `least` and `most` characters, every one of
## them from `alphabet`? This is the check that leaves nowhere for anything to
## ride along: no spaces, no punctuation, no letters outside the set.
static func _made_of(value: Variant, alphabet: String, least: int, most: int) -> bool:
	if typeof(value) != TYPE_STRING:
		return false
	var text: String = value
	if text.length() < least or text.length() > most:
		return false
	for i in text.length():
		if not alphabet.contains(text[i]):
			return false
	return true
