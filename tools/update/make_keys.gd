extends SceneTree
## One-shot generator: the key pair this project's releases are signed with.
##
##   bash tools/update/make_keys.sh <where-to-keep-the-private-key>.key
##
## It writes the PRIVATE half to the path you give — outside the repository,
## it refuses anything inside — and the PUBLIC half into
## data/update/channel.tres, which is committed and ships in every build.
##
## Run it once, for the life of the project. Every installed copy of the game
## trusts exactly the public key it shipped with, so:
##
##   * lose the private key, and no copy already installed will ever accept an
##     update again — everyone downloads the game by hand once more;
##   * replace the key, and the same thing happens, which is why this refuses to
##     overwrite a channel that already has one unless told `--replace`;
##   * leak it, and whoever has it can publish a build every installed copy will
##     run. Keep it where the source is not, and back it up somewhere offline.
##
## Like the other one-shot generators it is not part of the build.

const CHANNEL_PATH := "res://data/update/channel.tres"
## 4096 bits. Signing happens once per release and verifying once per check, so
## there is no reason to pick the smaller size.
const BITS := 4096


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var target := ""
	for arg in args:
		if not arg.begins_with("--"):
			target = arg
	var channel := load(CHANNEL_PATH) as UpdateChannel
	var trouble := _objection(target, args.has("--replace"), channel)
	if trouble == "":
		trouble = _generate(target, channel)
	if trouble != "":
		printerr("make_keys: %s" % trouble)
		quit(1)
		return
	print("make_keys: private key  -> %s" % target)
	print("make_keys: public key   -> %s (commit this)" % CHANNEL_PATH)
	print("make_keys: now set PIT_UPDATE_KEY to that path for tools/release.sh,")
	print("make_keys: and put a copy of the private key somewhere that is not this machine.")
	quit(0)


## Why this must not go ahead, or "".
func _objection(target: String, replace: bool, channel: UpdateChannel) -> String:
	if target == "" or not target.is_absolute_path() or target.get_extension() != "key":
		return "give an absolute path ending in .key for the private key"
	if _inside_project(target):
		return "the private key must live OUTSIDE the repository: %s" % target
	if FileAccess.file_exists(target):
		return "%s already exists — this never overwrites a key" % target
	if channel == null:
		return "%s is missing" % CHANNEL_PATH
	if channel.public_key.strip_edges() != "" and not replace:
		return ("the channel already has a public key. Replacing it cuts off every copy of "
			+ "the game already installed. Pass --replace if that is what you mean.")
	return ""


func _generate(target: String, channel: UpdateChannel) -> String:
	print("make_keys: generating a %d-bit key, this takes a moment…" % BITS)
	var key := Crypto.new().generate_rsa(BITS)
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	if key.save(target, false) != OK:
		return "could not write %s" % target
	# Read it back before the public half is committed to anything: a key that
	# cannot be loaded again is a key that can never sign.
	var reread := CryptoKey.new()
	if reread.load(target, false) != OK:
		return "wrote %s but could not read it back" % target
	channel.public_key = key.save_to_string(true)
	if ResourceSaver.save(channel, CHANNEL_PATH) != OK:
		return "could not write %s" % CHANNEL_PATH
	return ""


func _inside_project(path: String) -> bool:
	var project := ProjectSettings.globalize_path("res://").simplify_path().to_lower()
	return path.simplify_path().to_lower().begins_with(project)
