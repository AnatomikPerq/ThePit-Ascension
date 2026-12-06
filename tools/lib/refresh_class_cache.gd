extends SceneTree
## Registers new `class_name` scripts in Godot's global class cache without
## running the editor.
##
##   bash tools/lib/refresh_classes.sh
##
## Why this exists. A `class_name` only resolves once it is listed in
## `.godot/global_script_class_cache.cfg`, and only *editor* mode writes that
## file. But an editor-mode run of this project — `--import` included — loads
## the godot_mcp plugin, which adds three autoloads and calls
## `ProjectSettings.save()`, twice: it rewrites `project.godot` from the copy it
## read at startup. With one person working that is invisible. With several
## agents editing `project.godot` at the same time it silently discards whatever
## was written during the run.
##
## So while more than one writer is in the tree, nobody runs the editor, and a
## new class gets into the cache this way instead: the scripts are scanned for
## their declarations and the missing entries are merged in. It only ever adds
## an entry, moves one whose file moved, or drops one whose file is gone — it
## never rebuilds the list — so the worst a mistake here can do is leave one
## class unresolved until the next real `--import`, which regenerates the whole
## file and makes this one's output irrelevant.

const CACHE := "res://.godot/global_script_class_cache.cfg"
## How far into a file a declaration is looked for. `class_name` and `extends`
## sit above the first member; nothing in this repo puts sixty lines of
## annotations before them.
const HEAD_LINES := 60

var _class_decl := RegEx.create_from_string(
	"^class_name\\s+([A-Za-z_][A-Za-z0-9_]*)(?:\\s+extends\\s+([A-Za-z_][A-Za-z0-9_.]*))?")
var _extends_decl := RegEx.create_from_string("^extends\\s+([A-Za-z_][A-Za-z0-9_.]*)")
var _icon_decl := RegEx.create_from_string("^@icon\\(\"([^\"]+)\"\\)")


func _init() -> void:
	var cf := ConfigFile.new()
	if cf.load(CACHE) != OK:
		printerr("class cache: %s is missing — run `bash tools/setup_claude.sh` once" % CACHE)
		quit(1)
		return
	var list: Array[Dictionary] = []
	list.assign(cf.get_value("", "list", []))

	var index_of: Dictionary[String, int] = {}
	for i in list.size():
		index_of[String(list[i]["class"])] = i

	var added: Array[String] = []
	var moved: Array[String] = []
	for path in _scripts_under("res://"):
		var decl := _declaration(path)
		if decl.is_empty():
			continue
		var name: String = decl["class"]
		if not index_of.has(name):
			index_of[name] = list.size()
			list.append(decl)
			added.append(name)
		elif String(list[index_of[name]]["path"]) != path:
			# Only follow the move when the old file is really gone: two scripts
			# claiming one name is a bug for a person to look at, not to paper over.
			if not FileAccess.file_exists(String(list[index_of[name]]["path"])):
				list[index_of[name]] = decl
				moved.append(name)

	var gone: Array[String] = []
	var kept: Array[Dictionary] = []
	for entry in list:
		if FileAccess.file_exists(String(entry["path"])):
			kept.append(entry)
		else:
			gone.append(String(entry["class"]))

	if added.is_empty() and moved.is_empty() and gone.is_empty():
		print("class cache: up to date (%d classes)" % kept.size())
		quit(0)
		return
	cf.set_value("", "list", kept)
	if cf.save(CACHE) != OK:
		printerr("class cache: could not write %s" % CACHE)
		quit(1)
		return
	print("class cache: %d classes; added %s, moved %s, dropped %s" % [
		kept.size(), added, moved, gone])
	quit(0)


## Every `.gd` under `root`. Hidden folders are skipped by DirAccess itself,
## which is what keeps `.godot` and `.venv` out. `build` is skipped because an
## export leaves copies of scripts there, and `addons` because their classes
## were registered by the import that installed them — and GdUnit keeps a script
## TEMPLATE in a string literal whose first line reads like a declaration.
func _scripts_under(root: String) -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(root)
	if dir == null:
		return out
	for sub in dir.get_directories():
		if root == "res://" and (sub == "build" or sub == "addons"):
			continue
		out.append_array(_scripts_under(root.path_join(sub)))
	for file in dir.get_files():
		if file.ends_with(".gd"):
			out.append(root.path_join(file))
	return out


## The cache entry a script asks for, or empty when it declares no class.
func _declaration(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var name := ""
	var base := ""
	var icon := ""
	var is_tool := false
	var is_abstract := false
	var seen := 0
	while not file.eof_reached() and seen < HEAD_LINES:
		var line := file.get_line().strip_edges(false, true)
		seen += 1
		if line.begins_with("@tool"):
			is_tool = true
		elif line.begins_with("@abstract"):
			is_abstract = true
		var found := _class_decl.search(line)
		if found != null:
			name = found.get_string(1)
			if found.get_string(2) != "":
				base = found.get_string(2)
			continue
		found = _extends_decl.search(line)
		if found != null and base == "":
			base = found.get_string(1)
			continue
		found = _icon_decl.search(line)
		if found != null:
			icon = found.get_string(1)
	if name == "":
		return {}
	return {
		"base": StringName(base if base != "" else "RefCounted"),
		"class": StringName(name),
		"icon": icon,
		"is_abstract": is_abstract,
		"is_tool": is_tool,
		"language": &"GDScript",
		"path": path,
	}
