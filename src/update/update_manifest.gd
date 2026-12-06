class_name UpdateManifest
extends RefCounted
## One published build, as the release script described it.
##
## It is a small JSON file and every field in it is checked, by type and by
## size, before it is believed — even though by the time anything parses a
## manifest its signature has already been verified. That order is deliberate
## (never parse what nobody vouched for), and the checking afterwards is not
## distrust of the author: it is that a manifest written by a script on a bad
## day should fail HERE, as "that is not a manifest", rather than three screens
## later as a download of zero bytes from an empty address.
##
## What it deliberately does not carry is any way to run something: a build is
## a version, a number, and for each platform one file with its size and its
## SHA-256. The game decides what to do with that; the manifest only describes.

## The shape of this file. A manifest saying anything else is from a newer tool
## than this build understands, and is refused rather than half-read.
const FORMAT := 1
## A manifest is a few hundred bytes. This is the ceiling on the download as
## well as on the parse.
const MAX_BYTES := 65536
const MAX_NOTES := 4000
const MAX_URL := 500
## Two gigabytes. Not a prediction — a number above which "size" is a typo.
const MAX_PACK_BYTES := 2147483648


## One platform's file.
class Pack:
	extends RefCounted
	var url: String = ""
	var size: int = 0
	var sha256: String = ""


## What a player would call the build: "1.2.0".
var version: String = ""
## The number that only goes up. The only thing "is it newer" is decided by.
var build: int = 0
## The engine the pack was exported for, "4.7.1". A pack is resources for one
## engine build; a different one needs the whole game downloaded again.
var engine: String = ""
## Where a person can get the full download and read about the release.
var page: String = ""
## Release notes by language code.
var notes: Dictionary[String, String] = {}
## platform ("windows", "linux") -> Pack.
var packs: Dictionary[String, Pack] = {}
## Why this is not a manifest, or "" when it is. For logs and tests; a player
## is told one thing ("the update could not be read") whatever it says.
var problem: String = ""


## Read a manifest. Always returns an object; ask `is_valid()`.
static func parse(bytes: PackedByteArray) -> UpdateManifest:
	var manifest := UpdateManifest.new()
	manifest.problem = manifest._read(bytes)
	return manifest


func is_valid() -> bool:
	return problem == ""


func pack_for(platform_name: String) -> Pack:
	return packs.get(platform_name)


## Notes in the player's language, falling back to English, then to nothing.
func notes_for(locale: String) -> String:
	var language := locale.get_slice("_", 0)
	if notes.has(language):
		return notes[language]
	return notes.get("en", "")


## This machine's platform, in the manifest's spelling.
static func platform() -> String:
	return OS.get_name().to_lower()


## The engine this process is, in the manifest's spelling.
static func running_engine() -> String:
	var info := Engine.get_version_info()
	return "%d.%d.%d" % [info["major"], info["minor"], info["patch"]]


## Fills the fields in; answers with the first thing that is wrong, or "".
func _read(bytes: PackedByteArray) -> String:
	if bytes.is_empty() or bytes.size() > MAX_BYTES:
		return "size"
	var json := JSON.new()
	if json.parse(bytes.get_string_from_utf8()) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return "not a json object"
	var data: Dictionary = json.data
	for part: Callable in [_read_identity, _read_notes, _read_packs]:
		var trouble: String = part.call(data)
		if trouble != "":
			return trouble
	return ""


func _read_identity(data: Dictionary) -> String:
	if _whole(data.get("format")) != FORMAT:
		return "format"
	# A key shared between two projects must not let one's release be replayed
	# at the other's players.
	if _text(data.get("game"), 64) != String(NetProtocol.GAME_ID):
		return "game"
	version = _text(data.get("version"), 32)
	if version == "":
		return "version"
	build = _whole(data.get("build"))
	if build <= 0:
		return "build"
	engine = _text(data.get("engine"), 16)
	page = _text(data.get("page"), MAX_URL)
	return "" if _looks_like_engine(engine) else "engine"


func _read_notes(data: Dictionary) -> String:
	var raw: Variant = data.get("notes", {})
	if typeof(raw) != TYPE_DICTIONARY:
		return "notes"
	for language: Variant in raw:
		var words := _text(raw[language], MAX_NOTES)
		if typeof(language) != TYPE_STRING or String(language).length() > 8 or words == "":
			return "notes"
		notes[String(language)] = words
	return ""


func _read_packs(data: Dictionary) -> String:
	var raw: Variant = data.get("packs")
	if typeof(raw) != TYPE_DICTIONARY or (raw as Dictionary).is_empty():
		return "packs"
	for platform_name: Variant in raw:
		var pack := _read_pack(platform_name, raw[platform_name])
		if pack == null:
			return "packs"
		packs[String(platform_name)] = pack
	return ""


## One platform's entry, or null when any part of it is not what it should be.
static func _read_pack(platform_name: Variant, entry: Variant) -> Pack:
	if typeof(platform_name) != TYPE_STRING or String(platform_name).length() > 16 \
			or typeof(entry) != TYPE_DICTIONARY:
		return null
	var pack := Pack.new()
	pack.url = _text(entry.get("url"), MAX_URL)
	pack.size = _whole(entry.get("size"))
	pack.sha256 = _text(entry.get("sha256"), 64)
	if pack.url == "" or pack.size <= 0 or pack.size > MAX_PACK_BYTES \
			or not _looks_like_sha256(pack.sha256):
		return null
	return pack


## A JSON number that is a whole number, or -1. Godot reads every JSON number as
## a float, so "is it an integer" has to be asked rather than assumed.
static func _whole(value: Variant) -> int:
	if typeof(value) == TYPE_INT:
		return value
	if typeof(value) != TYPE_FLOAT:
		return -1
	var number: float = value
	if is_nan(number) or is_inf(number) or number != floorf(number) or absf(number) > 9.0e15:
		return -1
	return int(number)


## A string no longer than `limit`, or "".
static func _text(value: Variant, limit: int) -> String:
	if typeof(value) != TYPE_STRING:
		return ""
	var text: String = value
	return text if text.length() <= limit else ""


static func _looks_like_engine(text: String) -> bool:
	var parts := text.split(".")
	if parts.size() < 2 or parts.size() > 3:
		return false
	for part in parts:
		if part == "" or not part.is_valid_int() or part.begins_with("-") or part.begins_with("+"):
			return false
	return true


static func _looks_like_sha256(text: String) -> bool:
	if text.length() != 64:
		return false
	for i in 64:
		var c := text.unicode_at(i)
		if not ((c >= 48 and c <= 57) or (c >= 97 and c <= 102)):
			return false
	return true
