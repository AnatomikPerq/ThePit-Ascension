class_name RunStats
extends RefCounted
## What a pile of run reports says about the pit: the arithmetic behind
## `tools/telemetry_report.gd`, and the reader behind the directory's `runs`
## command.
##
## It is a class rather than the body of the tool so that a suite can feed it a
## fixture and check the numbers without starting a process — a balancing
## report that is wrong reads exactly like one that is right.
##
## **It reads stored lines as hostile, like the directory read the reports.**
## A line is believed only if `RunReport.parse` accepts it and it carries a day.
## Anything else — the half-line a crash left at the end of a file, a line
## somebody edited by hand, a format a later build writes — is counted as
## skipped and otherwise ignored, so one bad line never costs the rest of the
## file.
##
## **The stage 1 gate.** The roadmap's gate is "no upgrade taken in more than
## 60% or fewer than 5% of OFFERS". A report carries every menu a climber took
## something from (`offered`), so the share is measured directly: of the times
## an id was on a menu with something else beside it, how often it was the one
## taken. A menu of ONE is the game handing over the last upgrade left; nobody
## chose it, so it is counted apart and kept out of the share — otherwise the
## upgrade everybody leaves for last would look like the one everybody wants.
## An id offered fewer than `MIN_OFFERS` times is not flagged either way: a
## share of three offers is noise, and the report names what it left unjudged.

## The one outcome that did not end at a level. Every other outcome is read
## from RunReport.OUTCOMES, so a new one needs no change here.
const SURFACE := "won"

const BAND_LOW := 0.05
const BAND_HIGH := 0.60
## Fewer choices than this and a share is not flagged. At 20 offers one pick
## moves the share by 5 points — exactly the width of the low band, which is
## as coarse as a verdict can sensibly be.
const MIN_OFFERS := 20

const OFFERS_NOTE := [
	"OFFERED counts menus with a real choice on them; a menu of one (the last",
	"upgrade, handed over) is AUTO and is kept out of the share. TAKEN % is the",
	"stage 1 number: of the times it was offered, how often it was picked. What",
	"this cannot say: a menu the climber never answered (she died or left with",
	"it open) is not in any report, and the share is per climber, so air_dash is",
	"three numbers, not one. FIRST counts the first upgrade of a run, auto or not.",
]

## Filters. 0 / "" means "any".
var build_filter: int = 0
var content_filter: String = ""
var mode_filter: String = ""

var files: int = 0
## Lines that were read and believed, after filtering.
var runs: int = 0
## Lines that were not a report.
var skipped: int = 0
## Good reports the filters left out.
var filtered_out: int = 0

var outcomes: Dictionary[String, int] = {}
## Final level -> {"runs": int, <outcome>: int ..., "causes": {id: int}}.
## Won runs are not here; they ended at the surface and are `outcomes[SURFACE]`.
var endings: Dictionary[int, Dictionary] = {}
## Character -> {"runs": int, "wins": int, "levels": Array}.
var characters: Dictionary[String, Dictionary] = {}
## Character -> {"runs": int (that took anything), "offered": {id: int},
## "taken": {id: int}, "auto": {id: int}, "first": {id: int}}. `offered` and
## `taken` count only menus of more than one; `auto` is menus of one.
var upgrades: Dictionary[String, Dictionary] = {}
var hurts: Dictionary[String, int] = {}
## Device -> the same shape as `characters`.
var devices: Dictionary[String, Dictionary] = {}


# ── Reading ─────────────────────────────────────────────────────────────────
## Read one `runs-*.jsonl` file, a line at a time — a month of reports is not
## something to hold as one string.
func read_file(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	files += 1
	while file.get_position() < file.get_length():
		add_line(file.get_line())


func read_text(text: String) -> void:
	for line in text.split("\n"):
		add_line(line)


## Every `runs-*.jsonl` in a folder, oldest month first.
static func files_in(folder: String) -> PackedStringArray:
	var out := PackedStringArray()
	# No folder is the normal state before the first report, not an error.
	if not DirAccess.dir_exists_absolute(folder):
		return out
	for name in DirAccess.get_files_at(folder):
		if name.begins_with(RunStore.PREFIX) and name.ends_with(RunStore.SUFFIX):
			out.append(folder.path_join(name))
	out.sort()
	return out


func read_folder(folder: String) -> void:
	for path in files_in(folder):
		read_file(path)


func add_line(line: String) -> void:
	var text := line.strip_edges()
	if text == "":
		return
	var row := read_row(text)
	if row.is_empty():
		skipped += 1
		return
	if not _wanted(row):
		filtered_out += 1
		return
	_count(row)


## One stored line as a dictionary, or {} if it is not one. The canonical form
## plus `day` — anything else on the line is dropped, exactly as it would have
## been on arrival.
static func read_row(text: String) -> Dictionary:
	if text.length() > RunReport.MAX_BYTES + 32:
		return {}
	# An instance rather than JSON.parse_string, which prints an engine error for
	# every torn line — and a skipped line is reported once, as a count.
	var json := JSON.new()
	if json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return {}
	var parsed: Dictionary = json.data
	var day := str(parsed.get("day", ""))
	if not is_day(day):
		return {}
	var report := RunReport.parse(text.to_utf8_buffer())
	if not report.is_valid():
		return {}
	var row := report.to_dict()
	row["day"] = day
	return row


static func is_day(text: String) -> bool:
	if text.length() != 10 or text[4] != "-" or text[7] != "-":
		return false
	return (text.substr(0, 4) + text.substr(5, 2) + text.substr(8, 2)).is_valid_int()


func _wanted(row: Dictionary) -> bool:
	if build_filter != 0 and int(row["build"]) != build_filter:
		return false
	if content_filter != "" and str(row["content"]) != content_filter:
		return false
	return mode_filter == "" or str(row["mode"]) == mode_filter


# ── Counting ────────────────────────────────────────────────────────────────
func _count(row: Dictionary) -> void:
	runs += 1
	var outcome := str(row["outcome"])
	var won := outcome == SURFACE
	var level := int(row["level"])
	_bump(outcomes, outcome)
	_tally(characters, str(row["character"]), won, level)
	_tally(devices, str(row["device"]), won, level)
	if not won:
		var ending: Dictionary = endings.get(level, {"runs": 0, "causes": {}})
		ending["runs"] += 1
		ending[outcome] = int(ending.get(outcome, 0)) + 1
		# A cause is whatever took the last heart; only runs where something did
		# carry one, whatever the outcome is called.
		if str(row["cause"]) != "":
			_bump(ending["causes"], str(row["cause"]))
		endings[level] = ending
	for what: String in row["hurt_by"]:
		hurts[what] = int(hurts.get(what, 0)) + int(row["hurt_by"][what])
	_count_upgrades(str(row["character"]), row["upgrades"], row["offered"])


## `taken[i]` was picked from `menus[i]` — RunReport guarantees both the
## pairing and that the pick was on its menu.
func _count_upgrades(character: String, taken: Array, menus: Array) -> void:
	if taken.is_empty():
		return
	var mine: Dictionary = upgrades.get(character, {"runs": 0, "offered": {}, "taken": {},
		"auto": {}, "first": {}})
	mine["runs"] += 1
	_bump(mine["first"], str(taken[0]))
	for i in taken.size():
		# The schema does not forbid a name twice on one menu; it is still one
		# offer, or the share could pass 100%.
		var choices := {}
		for id: String in menus[i]:
			choices[id] = true
		if choices.size() <= 1:
			_bump(mine["auto"], str(taken[i]))
			continue
		for id: String in choices:
			_bump(mine["offered"], id)
		_bump(mine["taken"], str(taken[i]))
	upgrades[character] = mine


static func _tally(table: Dictionary, key: String, won: bool, level: int) -> void:
	var entry: Dictionary = table.get(key, {"runs": 0, "wins": 0, "levels": []})
	entry["runs"] += 1
	if won:
		entry["wins"] += 1
	(entry["levels"] as Array).append(level)
	table[key] = entry


static func _bump(table: Dictionary, key: String) -> void:
	table[key] = int(table.get(key, 0)) + 1


# ── Arithmetic ──────────────────────────────────────────────────────────────
## The middle value; the mean of the two middle ones for an even count; 0 for
## none.
static func median(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	var middle := sorted.size() / 2
	if sorted.size() % 2 == 1:
		return float(sorted[middle])
	return (float(sorted[middle - 1]) + float(sorted[middle])) / 2.0


## A table's keys, biggest count first; ties in name order, so the same data
## always prints the same report.
static func ranked(table: Dictionary) -> Array:
	var keys := table.keys()
	keys.sort_custom(func(a: Variant, b: Variant) -> bool:
		if int(table[a]) != int(table[b]):
			return int(table[a]) > int(table[b])
		return str(a) < str(b))
	return keys


static func percent(part: int, whole: int) -> String:
	if whole <= 0:
		return "—"
	return "%d%%" % roundi(100.0 * part / whole)


# ── The report ──────────────────────────────────────────────────────────────
func render() -> String:
	var out := PackedStringArray(["The PIT — run reports", ""])
	out.append("  %d file(s) · %d run(s) · %d malformed line(s) skipped" % [
		files, runs, skipped])
	if build_filter != 0 or content_filter != "" or mode_filter != "":
		out.append("  filter: build %s · content %s · mode %s · %d run(s) left out" % [
			str(build_filter) if build_filter != 0 else "any",
			content_filter if content_filter != "" else "any",
			mode_filter if mode_filter != "" else "any", filtered_out])
	if runs == 0:
		out.append("")
		out.append("Nothing to report.")
		return "\n".join(out)
	_render_outcomes(out)
	_render_endings(out)
	_render_people(out, "Climbers", characters)
	_render_upgrades(out)
	_render_hurts(out)
	_render_people(out, "Keys against pad", devices)
	return "\n".join(out)


func _render_outcomes(out: PackedStringArray) -> void:
	out.append_array(["", "Outcomes"])
	# In the schema's order and every one of them, zeros included: a missing
	# line reads as a mistake, a 0 reads as an answer.
	for outcome in RunReport.OUTCOMES:
		var count := int(outcomes.get(outcome, 0))
		out.append("  %-8s %6d  %s" % [outcome, count, percent(count, runs)])


func _render_endings(out: PackedStringArray) -> void:
	out.append_array(["", "Where runs end (won runs reached the surface)"])
	var levels := endings.keys()
	levels.sort()
	for level: int in levels:
		var ending: Dictionary = endings[level]
		var causes := PackedStringArray()
		var by_cause: Dictionary = ending["causes"]
		for cause in ranked(by_cause).slice(0, 3):
			causes.append("%s %d" % [cause, by_cause[cause]])
		var how := PackedStringArray()
		for outcome in RunReport.OUTCOMES:
			if outcome != SURFACE:
				how.append("%s %d" % [outcome, int(ending.get(outcome, 0))])
		out.append("  level %-3d %5d run(s)  %s   %s" % [level, ending["runs"],
			", ".join(how), ", ".join(causes) if not causes.is_empty() else "—"])
	out.append("  surface   %5d run(s)" % int(outcomes.get(SURFACE, 0)))


func _render_people(out: PackedStringArray, title: String, table: Dictionary) -> void:
	out.append_array(["", title])
	for key in _by_runs(table):
		var entry: Dictionary = table[key]
		out.append("  %-10s %5d run(s)  %4d won (%s)  median level %s" % [key, entry["runs"],
			entry["wins"], percent(entry["wins"], entry["runs"]),
			_level_text(median(entry["levels"]))])


func _render_upgrades(out: PackedStringArray) -> void:
	out.append_array(["", "Upgrades — taken out of the times offered (stage 1 band %d–%d%%, "
		% [roundi(BAND_LOW * 100), roundi(BAND_HIGH * 100)]
		+ "judged from %d offers)" % MIN_OFFERS])
	if upgrades.is_empty():
		out.append("  no run took an upgrade")
	var unjudged := PackedStringArray()
	var names := upgrades.keys()
	names.sort()
	for character: String in names:
		var mine: Dictionary = upgrades[character]
		out.append("  %s (%d run(s) took at least one)" % [character, mine["runs"]])
		out.append("    %-18s %7s %6s %7s %5s %6s" % ["", "offered", "taken", "", "auto",
			"first"])
		for id in _upgrade_ids(mine):
			var verdict := verdict_for(int(mine["offered"].get(id, 0)),
				int(mine["taken"].get(id, 0)))
			if verdict == "too few offers":
				unjudged.append("%s/%s" % [character, id])
			# Only a verdict gets an arrow: "too few offers" is the absence of one.
			var note: String = {"in band": "", "too few offers": "(too few offers)"}.get(
				verdict, "<- " + verdict)
			out.append(("    %-18s %7d %6d %7s %5d %6d  %s" % [id,
				int(mine["offered"].get(id, 0)), int(mine["taken"].get(id, 0)),
				percent(int(mine["taken"].get(id, 0)), int(mine["offered"].get(id, 0))),
				int(mine["auto"].get(id, 0)), int(mine["first"].get(id, 0)),
				note]).strip_edges(false, true))
	if not unjudged.is_empty():
		out.append("")
		out.append("  Not judged, fewer than %d offers: %s" % [MIN_OFFERS, ", ".join(unjudged)])
	out.append("")
	for line: String in OFFERS_NOTE:
		out.append("  " + line)


## Every id that was offered, taken or handed over, most offered first.
static func _upgrade_ids(mine: Dictionary) -> Array:
	var seen := {}
	for table: String in ["offered", "taken", "auto"]:
		for id: String in mine[table]:
			seen[id] = int(mine["offered"].get(id, 0))
	return ranked(seen)


## "in band", "taken too often", "taken too rarely", or "too few offers" —
## the stage 1 verdict on one upgrade.
static func verdict_for(offered: int, taken: int) -> String:
	if offered < MIN_OFFERS:
		return "too few offers"
	var share := float(taken) / offered
	if share > BAND_HIGH:
		return "taken too often"
	if share < BAND_LOW:
		return "taken too rarely"
	return "in band"


func _render_hurts(out: PackedStringArray) -> void:
	out.append_array(["", "What hurts climbers (hits, all runs)"])
	if hurts.is_empty():
		out.append("  nothing was recorded")
	for what in ranked(hurts):
		out.append("  %-10s %6d" % [what, hurts[what]])


static func _by_runs(table: Dictionary) -> Array:
	var counts := {}
	for key: String in table:
		counts[key] = int(table[key]["runs"])
	return ranked(counts)


static func _level_text(value: float) -> String:
	return str(int(value)) if value == floorf(value) else "%.1f" % value
