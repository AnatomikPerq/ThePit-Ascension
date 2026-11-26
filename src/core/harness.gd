class_name Harness
extends Object
## Is this process the game being played, or something exercising it?
##
## It matters for exactly one thing: what gets written to the player's disk.
## The save and the settings both write themselves the moment they change — no
## Apply button, no "save on exit" — which is right for a player and wrong for a
## probe. A suite that ends a run puts a run on somebody's records; a probe that
## presses `M` to check the key is reachable turns the developer's music off for
## good. Both happened: after one afternoon of verification the real save said
## Cyn had won five times, at exactly the score a probe gets by being teleported
## to the surface, and the real settings said the music was off.
##
## So anything that is not the game itself keeps its own files. "Not the game
## itself" is read off the command line, because that is where the difference
## actually is:
##
## - `-s <script>` — every GdUnit run, the smoke test, the one-shot generators;
## - a scene under `tools/` given as the scene to run — every probe.
##
## A player's launch has neither: an exported build takes no scene argument, and
## neither does `godot --path .` or F5 in the editor. A dedicated server and the
## directory read no save at all.

## Appended to a file's base name: `thepit_save.cfg` -> `thepit_save.harness.cfg`.
const SUFFIX := ".harness"


static func running() -> bool:
	for arg in OS.get_cmdline_args():
		if arg == "-s" or arg == "--script":
			return true
		if arg.ends_with(".tscn") and (arg.begins_with("tools/") \
				or arg.begins_with("res://tools/")):
			return true
	return false


## The path a file should really be kept at: itself for a player, a sibling with
## SUFFIX before the extension for a harness.
static func path_for(player_path: String) -> String:
	if not running():
		return player_path
	return "%s%s.%s" % [player_path.get_basename(), SUFFIX, player_path.get_extension()]
