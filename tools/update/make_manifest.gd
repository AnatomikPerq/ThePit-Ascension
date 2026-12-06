extends SceneTree
## Writes and signs the manifest of one release.
##
##   bash tools/update/make_manifest.sh --version 1.2.0 --build 412 --out <dir> \
##        --pack windows=<file.pck> --pack linux=<file.pck> \
##        [--notes-en <file>] [--notes-ru <file>] [--key <private.key>]
##
## `tools/release.sh` calls it; it can be run by hand. It produces two files in
## `--out`: `manifest.json`, describing the build and each platform's pack by
## size and SHA-256, and `manifest.json.sig`, the signature over those exact
## bytes. Both are uploaded to the release next to the packs — the game asks
## for them by name (data/update/channel.tres).
##
## The private key comes from `--key` or the PIT_UPDATE_KEY environment
## variable, and is never copied anywhere.
##
## Before it reports success it does what a player's game will do: verifies the
## signature against the PUBLIC key in the channel, parses the manifest with the
## game's own parser, and checks every address is one the game will fetch. A
## release signed with the wrong key, or described in a way the game refuses,
## fails here and not on somebody's main menu.

const CHANNEL_PATH := "res://data/update/channel.tres"

var _options: Dictionary = {}
var _channel: UpdateChannel
var _key: CryptoKey
var _packs: Dictionary = {}


func _init() -> void:
	_options = _read_options(OS.get_cmdline_user_args())
	for step: Callable in [_check_request, _load_keys, _describe_packs, _write_manifest]:
		var trouble: String = step.call()
		if trouble != "":
			printerr("make_manifest: %s" % trouble)
			quit(1)
			return
	quit(0)


func _check_request() -> String:
	var files: Dictionary = _options["pack"]
	if _options.get("version", "") == "" or int(_options.get("build", "0")) <= 0 \
			or _options.get("out", "") == "" or files.is_empty():
		return "need --version, --build (> 0), --out and at least one --pack name=file"
	return ""


func _load_keys() -> String:
	_channel = load(CHANNEL_PATH) as UpdateChannel
	if _channel == null or not _channel.configured():
		return "the channel has no public key yet — run tools/update/make_keys.sh once"
	var key_path: String = _options.get("key", OS.get_environment("PIT_UPDATE_KEY"))
	if key_path == "":
		return "no private key: pass --key or set PIT_UPDATE_KEY"
	_key = CryptoKey.new()
	if _key.load(key_path, false) != OK:
		return "could not read the private key at %s" % key_path
	return ""


func _describe_packs() -> String:
	var base := _channel.download_base.replace("{version}", _options["version"])
	var files: Dictionary = _options["pack"]
	for platform_name: String in files:
		var path: String = files[platform_name]
		var pack := FileAccess.open(path, FileAccess.READ)
		if pack == null:
			return "cannot read the %s pack at %s" % [platform_name, path]
		_packs[platform_name] = {
			"url": base + path.get_file(),
			"size": pack.get_length(),
			"sha256": UpdateVerifier.file_sha256(path),
		}
	return ""


func _write_manifest() -> String:
	var version: String = _options["version"]
	var notes := {}
	for language: String in ["en", "ru"]:
		var notes_path: String = _options.get("notes-" + language, "")
		if notes_path != "":
			notes[language] = FileAccess.get_file_as_string(notes_path).strip_edges()
	var manifest := {
		"format": UpdateManifest.FORMAT,
		"game": String(NetProtocol.GAME_ID),
		"version": version,
		"build": int(_options["build"]),
		"engine": _options.get("engine", UpdateManifest.running_engine()),
		"page": "%s/tag/v%s" % [ProjectLinks.RELEASES, version],
		"notes": notes,
		"packs": _packs,
	}
	var bytes := (JSON.stringify(manifest, "\t") + "\n").to_utf8_buffer()
	var signature := UpdateVerifier.sign(bytes, _key)
	var trouble := _as_a_player_would(bytes, signature)
	if trouble != "":
		return trouble

	var out_dir: String = _options["out"]
	DirAccess.make_dir_recursive_absolute(out_dir)
	var manifest_path := out_dir.path_join("manifest.json")
	var signature_text := (UpdateVerifier.signature_to_text(signature) + "\n").to_ascii_buffer()
	if not _write(manifest_path, bytes) or not _write(manifest_path + ".sig", signature_text):
		return "could not write into %s" % out_dir
	print("make_manifest: build %d (v%s) for %s -> %s" % [
		manifest["build"], version, ", ".join(_packs.keys()), manifest_path])
	return ""


## Everything the game checks, in the order the game checks it.
func _as_a_player_would(bytes: PackedByteArray, signature: PackedByteArray) -> String:
	if not UpdateVerifier.signed_by(bytes, signature, _channel.key()):
		return ("the signature does not verify against the public key in %s — that private "
			+ "key is not the one this project's builds trust") % CHANNEL_PATH
	var read := UpdateManifest.parse(bytes)
	if not read.is_valid():
		return "the game would refuse this manifest (%s)" % read.problem
	for platform_name: String in read.packs:
		if not _channel.allows(read.packs[platform_name].url):
			return "the game would not fetch %s" % read.packs[platform_name].url
	return ""


## `--name value` pairs; `--pack name=file` may repeat and collects into a table.
func _read_options(args: PackedStringArray) -> Dictionary:
	var out := {"pack": {}}
	var i := 0
	while i + 1 < args.size():
		var name := args[i].trim_prefix("--")
		var value := args[i + 1]
		if name == "pack":
			out["pack"][value.get_slice("=", 0)] = value.substr(value.find("=") + 1)
		else:
			out[name] = value
		i += 2
	return out


func _write(path: String, bytes: PackedByteArray) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(bytes)
	return file.get_error() == OK
