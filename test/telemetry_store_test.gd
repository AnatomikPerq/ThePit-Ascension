extends GdUnitTestSuite
## The receiving end of run telemetry: what the directory writes down when a
## report arrives, what it refuses, and what the report tool makes of the pile.
##
## The privacy promises in RunReport's header are made by the client and kept
## here, so this is where they are checked: a stored line has exactly the
## canonical fields plus the day, and the address a report came from appears in
## neither the file nor the log — not on the way in, not on a refusal.
##
## The directory is a real PitDirectory driven through `_handle`, the function
## HttpListener calls; it is never added to the tree, so no port is opened and
## no console is started. The real-process version is tools/run_directory_probe.sh.

const DIR := "user://test_runs"
const SENDER := "203.0.113.77"
const DAY := "2026-12-07"

var _base: String = ""
var _dir: PitDirectory
var _logged: Array[String] = []


func before_test() -> void:
	_base = ProjectSettings.globalize_path(DIR)
	_wipe()
	DirAccess.make_dir_recursive_absolute(_base)
	_dir = PitDirectory.new()
	_dir.logger.level = ServerLog.Level.TRACE
	_dir.logger.colour = false
	_dir.logger.line_written.connect(func(entry: Dictionary) -> void:
		_logged.append(str(entry.get("message", ""))))
	_logged.clear()
	_dir.runs.open(_base)
	_dir._apply_limits()


func after_test() -> void:
	_dir.free()
	_wipe()


func _wipe() -> void:
	var runs := _base.path_join(RunStore.FOLDER)
	if not DirAccess.dir_exists_absolute(runs):
		return
	for name in DirAccess.get_files_at(runs):
		DirAccess.remove_absolute(runs.path_join(name))
	DirAccess.remove_absolute(runs)


func _report(character: String = "tessa", outcome: String = "died", level: int = 6) -> RunReport:
	var report := RunReport.new()
	report.build = 412
	report.version = "1.2.0"
	report.content = "0123456789ab"
	report.mode = "coop"
	report.players = 3
	report.character = character
	report.world_seed = "20260728"
	report.device = "pad"
	report.outcome = outcome
	report.cause = "spitter" if outcome == "died" else ""
	report.level = level
	report.level_count = 8
	report.ascent = 0.71
	report.hearts = 1 if outcome == "won" else 0
	report.max_hearts = 1
	report.score = 4250
	report.kills = 31
	report.max_combo = 7
	report.ticks = 54000
	report.upgrades = PackedStringArray(["tessa_sword", "air_dash"])
	report.offered = [PackedStringArray(["tessa_sword", "tessa_gun", "air_dash"]),
		PackedStringArray(["air_dash", "tessa_gun"])]
	report.hurt_by = {"spitter": 1}
	return report


func _post(body: String, address: String = SENDER) -> Array:
	return _dir._handle({"method": "POST", "path": RunTelemetry.PATH, "query": {},
		"headers": {"x-forwarded-for": address}, "body": body, "address": address})


func _stored_lines() -> PackedStringArray:
	var out := PackedStringArray()
	for path in _dir.runs.files():
		for line in FileAccess.get_file_as_string(path).split("\n", false):
			out.append(line)
	return out


func _stored_text() -> String:
	return "\n".join(_stored_lines())


func _assert_address_nowhere() -> void:
	assert_str(_stored_text()).override_failure_message(
		"the sender's address was written into the report file").not_contains(SENDER)
	for line in _logged:
		assert_str(line).override_failure_message(
			"a log line names the sender: %s" % line).not_contains(SENDER)


# ── What is stored ──────────────────────────────────────────────────────────
func test_a_valid_report_is_stored_as_exactly_the_canonical_form_and_the_day() -> void:
	var answer := _post(_report().to_bytes().get_string_from_utf8())
	assert_int(int(answer[0])).is_equal(200)
	var lines := _stored_lines()
	assert_int(lines.size()).is_equal(1)
	var row: Dictionary = JSON.parse_string(lines[0])
	var keys: Array = row.keys()
	keys.sort()
	var wanted: Array = _report().to_dict().keys()
	wanted.append("day")
	wanted.sort()
	assert_array(keys).is_equal(wanted)
	assert_bool(row.has("offered")).is_true()
	assert_array(row["offered"]).is_equal([["tessa_sword", "tessa_gun", "air_dash"],
		["air_dash", "tessa_gun"]])
	assert_bool(RunStats.is_day(str(row["day"]))).is_true()
	assert_str(str(row["day"])).is_equal(RunStore.today())
	_assert_address_nowhere()


func test_the_file_is_named_for_the_month() -> void:
	_post(_report().to_bytes().get_string_from_utf8())
	var files := _dir.runs.files()
	assert_int(files.size()).is_equal(1)
	assert_str(files[0].get_file()).is_equal("runs-%s.jsonl" % RunStore.today().substr(0, 7))


func test_an_unknown_field_is_not_stored() -> void:
	var data := _report().to_dict()
	data["player_name"] = "somebody"
	data["address"] = SENDER
	data["at"] = "2026-12-07T13:45:10"
	assert_int(int(_post(JSON.stringify(data))[0])).is_equal(200)
	var text := _stored_text()
	assert_str(text).not_contains("player_name")
	assert_str(text).not_contains("somebody")
	assert_str(text).not_contains("13:45")
	_assert_address_nowhere()


func test_an_invalid_report_stores_nothing() -> void:
	var data := _report().to_dict()
	data["level"] = 99
	for body: String in ["", "not json", "[1,2]", JSON.stringify(data)]:
		var answer := _post(body)
		assert_int(int(answer[0])).is_equal(400)
	assert_int(_stored_lines().size()).is_equal(0)
	assert_int(_dir.runs.files().size()).is_equal(0)
	_assert_address_nowhere()


## A client learns nothing from WHICH refusal it got.
func test_every_refusal_reads_the_same() -> void:
	var invalid := _post("{}")
	_dir.settings.set_from_text("runs/max_disk_mb", "1")
	_dir._apply_limits()
	_dir.runs.max_bytes = 10
	var full := _post(_report().to_bytes().get_string_from_utf8(), "198.51.100.1")
	assert_array(full).is_equal(invalid)


# ── Limits ──────────────────────────────────────────────────────────────────
func test_the_rate_limit_refuses() -> void:
	_dir.settings.set_from_text("runs/per_minute", "2")
	_dir._apply_limits()
	var body := _report().to_bytes().get_string_from_utf8()
	assert_int(int(_post(body)[0])).is_equal(200)
	assert_int(int(_post(body)[0])).is_equal(200)
	assert_int(int(_post(body)[0])).is_equal(400)
	# Somebody else is not held to the first sender's allowance.
	assert_int(int(_post(body, "198.51.100.1")[0])).is_equal(200)
	assert_int(_stored_lines().size()).is_equal(3)
	assert_int(int(_dir.run_refusals.get("rate", 0))).is_equal(1)
	_assert_address_nowhere()


func test_the_disk_ceiling_refuses_and_is_logged_once() -> void:
	var body := _report().to_bytes().get_string_from_utf8()
	_dir.settings.set_from_text("runs/per_minute", "600")
	_dir._apply_limits()
	assert_int(int(_post(body)[0])).is_equal(200)
	# Room for exactly what is there and not one line more.
	_dir.runs.max_bytes = _dir.runs.bytes_used() + 10
	for i in 3:
		assert_int(int(_post(body)[0])).is_equal(400)
	assert_int(_stored_lines().size()).is_equal(1)
	assert_int(int(_dir.run_refusals.get("full", 0))).is_equal(3)
	var warnings := _logged.filter(func(line: String) -> bool:
		return line.contains("max_disk_mb"))
	assert_int(warnings.size()).override_failure_message(
		"the ceiling should be logged once, not once per report").is_equal(1)
	_assert_address_nowhere()


func test_disabled_stores_nothing_and_looks_like_no_endpoint() -> void:
	_dir.settings.set_from_text("runs/accept", "false")
	var answer := _post(_report().to_bytes().get_string_from_utf8())
	var nothing: Array = _dir._handle({"method": "POST", "path": "/v1/nothing-here",
		"query": {}, "headers": {}, "body": "", "address": SENDER})
	assert_int(int(answer[0])).is_equal(404)
	assert_array(answer).is_equal(nothing)
	assert_int(_dir.runs.files().size()).is_equal(0)
	assert_array(nothing[1]["endpoints"]).not_contains([RunTelemetry.PATH])


func test_the_endpoint_is_listed_only_while_reports_are_taken() -> void:
	var lost: Array = _dir._handle({"method": "GET", "path": "/v1/nothing-here",
		"query": {}, "headers": {}, "body": "", "address": SENDER})
	assert_array(lost[1]["endpoints"]).contains([RunTelemetry.PATH])


func test_the_ceiling_counts_what_was_already_on_disk() -> void:
	_post(_report().to_bytes().get_string_from_utf8())
	var reopened := RunStore.new()
	reopened.open(_base)
	assert_int(reopened.bytes_used()).is_equal(_dir.runs.bytes_used())
	assert_int(reopened.bytes_used()).is_greater(0)


# ── Surviving a crash ───────────────────────────────────────────────────────
func test_a_torn_last_line_breaks_neither_the_next_append_nor_the_reader() -> void:
	var store := _dir.runs
	assert_str(store.append(_report("cyn", "won", 8), DAY)).is_empty()
	# What a crash mid-write leaves: the start of a line and no newline.
	var path := store.file_for(DAY)
	var file := FileAccess.open(path, FileAccess.READ_WRITE)
	file.seek_end()
	file.store_string(RunStore.line_for(_report(), DAY).substr(0, 40))
	file.close()
	assert_str(store.append(_report("uzi", "died", 3), DAY)).is_empty()

	var lines := FileAccess.get_file_as_string(path).split("\n", false)
	assert_int(lines.size()).is_equal(3)
	var stats := RunStats.new()
	stats.read_file(path)
	assert_int(stats.runs).is_equal(2)
	assert_int(stats.skipped).is_equal(1)
	assert_int(int(stats.characters["uzi"]["runs"])).is_equal(1)


func test_delete_all_removes_every_file() -> void:
	_dir.runs.append(_report(), "2026-11-30")
	_dir.runs.append(_report(), DAY)
	assert_int(_dir.runs.files().size()).is_equal(2)
	assert_int(_dir.runs.delete_all()).is_equal(2)
	assert_int(_dir.runs.files().size()).is_equal(0)
	assert_int(_dir.runs.bytes_used()).is_equal(0)


func test_the_runs_commands_answer() -> void:
	DirectoryCommands.install(_dir, _dir.commands)
	_dir.runs.append(_report(), RunStore.today())
	var shown := _dir.run_command(CommandCaller.for_console(), "runs")
	assert_bool(shown.failed).is_false()
	assert_str(shown.output()).contains("1 report(s)")
	var refused := _dir.run_command(CommandCaller.for_console(), "runs delete")
	assert_bool(refused.failed).is_true()
	var careless := _dir.run_command(CommandCaller.for_console(), "runs delete everything")
	assert_bool(careless.failed).is_true()
	assert_str(careless.output()).contains("whose it is")
	var deleted := _dir.run_command(CommandCaller.for_console(), "runs delete all")
	assert_bool(deleted.failed).is_false()
	assert_int(_dir.runs.files().size()).is_equal(0)


# ── The report tool's arithmetic ────────────────────────────────────────────
func _fixture() -> String:
	var rows := PackedStringArray()
	# The last of cyn_won's menus has one thing on it: handed over, not chosen.
	var cyn_won := _report("cyn", "won", 8)
	_took(cyn_won, [["cyn_strike", "cyn_strike", "air_dash", "cyn_shockwave", "cyn_double_jump"],
		["air_dash", "cyn_shockwave"], ["cyn_shockwave"]])
	cyn_won.hurt_by = {"golem": 2, "slime": 1}
	cyn_won.device = "keys"
	var cyn_golem := _report("cyn", "died", 3)
	cyn_golem.cause = "golem"
	_took(cyn_golem, [["air_dash", "cyn_strike"]])
	cyn_golem.hurt_by = {"golem": 3}
	cyn_golem.device = "keys"
	var cyn_bomb := _report("cyn", "died", 3)
	cyn_bomb.cause = "bomb"
	_took(cyn_bomb, [["cyn_strike", "air_dash"]])
	cyn_bomb.hurt_by = {"bomb": 1}
	var cyn_left := _report("cyn", "left", 2)
	_took(cyn_left, [])
	cyn_left.hurt_by = {}
	var tessa := _report("tessa", "died", 5)
	var race := _report("uzi", "died", 1)
	race.mode = "race"
	race.cause = "rival"
	_took(race, [["uzi_railgun", "uzi_double_jump"]])
	race.hurt_by = {"rival": 1}
	# Still on her feet at level 4 when a rival reached the surface.
	var lost := _report("tessa", "lost", 4)
	lost.mode = "race"
	lost.cause = ""
	lost.hearts = 1
	for report: RunReport in [cyn_won, cyn_golem, cyn_bomb, cyn_left, tessa, race, lost]:
		rows.append(RunStore.line_for(report, DAY))
	rows.append("{\"format\": 1, \"game\"")  # torn
	rows.append("{\"not\": \"a report\", \"day\": \"2026-12-07\"}")
	return "\n".join(rows) + "\n"


## Set what a run took and what each menu showed: the first entry of each menu
## is the one taken.
static func _took(report: RunReport, menus: Array) -> void:
	var taken := PackedStringArray()
	var shown: Array[PackedStringArray] = []
	for menu: Array in menus:
		taken.append(str(menu[0]))
		shown.append(PackedStringArray(menu))
	report.upgrades = taken
	report.offered = shown


func test_the_report_arithmetic_on_a_fixture() -> void:
	var stats := RunStats.new()
	stats.read_text(_fixture())
	assert_int(stats.runs).is_equal(7)
	assert_int(stats.skipped).is_equal(2)
	assert_int(stats.outcomes["died"]).is_equal(4)
	assert_int(stats.outcomes["won"]).is_equal(1)
	assert_int(stats.outcomes["left"]).is_equal(1)
	assert_int(stats.outcomes["lost"]).is_equal(1)
	# A lost race ended where she stood, like a run that was left.
	var four: Dictionary = stats.endings[4]
	assert_int(int(four["lost"])).is_equal(1)
	assert_int((four["causes"] as Dictionary).size()).is_equal(0)
	# Level 3 ended two runs, one golem and one bomb: a tie, broken by name.
	var three: Dictionary = stats.endings[3]
	assert_int(int(three["runs"])).is_equal(2)
	assert_array(RunStats.ranked(three["causes"])).is_equal(["bomb", "golem"])
	assert_bool(stats.endings.has(8)).override_failure_message(
		"a won run is not a run that ended at a level").is_false()
	# Cyn: levels 8, 3, 3, 2 -> median 3; one win in four.
	var cyn: Dictionary = stats.characters["cyn"]
	assert_int(int(cyn["runs"])).is_equal(4)
	assert_int(int(cyn["wins"])).is_equal(1)
	assert_float(RunStats.median(cyn["levels"])).is_equal(3.0)
	# Upgrades: three of Cyn's runs took something; air_dash and cyn_strike tie
	# on taken, and are told apart by how often they were offered.
	var mine: Dictionary = stats.upgrades["cyn"]
	assert_int(int(mine["runs"])).is_equal(3)
	assert_int(int(mine["taken"]["air_dash"])).is_equal(2)
	assert_int(int(mine["taken"]["cyn_strike"])).is_equal(2)
	assert_array(RunStats.ranked(mine["taken"])).is_equal(["air_dash", "cyn_strike"])
	# cyn_strike was on its first menu twice by name: still one offer.
	assert_int(int(mine["offered"]["cyn_strike"])).is_equal(3)
	assert_int(int(mine["offered"]["air_dash"])).is_equal(4)
	assert_int(int(mine["offered"]["cyn_double_jump"])).is_equal(1)
	# The menu of one is an automatic grant: counted apart, not as an offer or a
	# pick, so cyn_shockwave stands at 0 of 2 rather than 1 of 3.
	assert_int(int(mine["auto"]["cyn_shockwave"])).is_equal(1)
	assert_int(int(mine["offered"]["cyn_shockwave"])).is_equal(2)
	assert_int(int(mine["taken"].get("cyn_shockwave", 0))).is_equal(0)
	assert_int(int(mine["first"]["cyn_strike"])).is_equal(2)
	assert_int(int(mine["first"].get("air_dash", 0))).is_equal(1)
	assert_int(stats.hurts["golem"]).is_equal(5)
	assert_int(int(stats.devices["keys"]["runs"])).is_equal(2)
	assert_int(int(stats.devices["pad"]["runs"])).is_equal(5)
	var text := stats.render()
	assert_str(text).contains("malformed line(s) skipped")
	# Every outcome the schema knows has its line, read from RunReport.OUTCOMES.
	for outcome in RunReport.OUTCOMES:
		assert_str(text).contains("  %s " % outcome)
	assert_str(text).contains("died 0, lost 1, left 0")
	# Everything here is under the threshold, so nothing is flagged and the
	# report says what it left unjudged.
	assert_str(text).not_contains("<- taken")
	assert_str(text).contains("cyn/cyn_double_jump")


## The stage 1 verdict on enough data: 30 runs where Cyn picks the strike over
## the shockwave every time, then is handed the shockwave as the last one left.
## The hand-overs must not rescue the shockwave from "taken too rarely".
func test_the_stage_one_band_is_judged_on_offers_not_on_hand_overs() -> void:
	var rows := PackedStringArray()
	for i in 30:
		var report := _report("cyn", "died", 4)
		_took(report, [["cyn_strike", "cyn_shockwave", "air_dash"] if i % 3 != 0
			else ["air_dash", "cyn_shockwave", "cyn_strike"], ["cyn_shockwave"]])
		rows.append(RunStore.line_for(report, DAY))
	var once := _report("cyn", "died", 2)
	_took(once, [["cyn_double_jump", "air_dash"]])
	rows.append(RunStore.line_for(once, DAY))
	var stats := RunStats.new()
	stats.read_text("\n".join(rows))
	var mine: Dictionary = stats.upgrades["cyn"]
	assert_int(int(mine["offered"]["cyn_shockwave"])).is_equal(30)
	assert_int(int(mine["taken"].get("cyn_shockwave", 0))).is_equal(0)
	assert_int(int(mine["auto"]["cyn_shockwave"])).is_equal(30)
	assert_str(RunStats.verdict_for(30, 0)).is_equal("taken too rarely")
	assert_str(RunStats.verdict_for(30, 20)).is_equal("taken too often")
	assert_str(RunStats.verdict_for(30, 18)).is_equal("in band")
	assert_str(RunStats.verdict_for(RunStats.MIN_OFFERS - 1, 0)).is_equal("too few offers")
	var text := stats.render()
	# Strike: 20 of 30 offers (67%) -> too often. Air dash: 10 of 31 (32%) -> in band.
	assert_int(int(mine["taken"]["cyn_strike"])).is_equal(20)
	assert_str(text).contains("<- taken too often")
	assert_str(text).contains("<- taken too rarely")
	assert_str(text).contains("Not judged, fewer than %d offers: cyn/cyn_double_jump"
		% RunStats.MIN_OFFERS)


func test_filters() -> void:
	var stats := RunStats.new()
	stats.mode_filter = "race"
	stats.read_text(_fixture())
	assert_int(stats.runs).is_equal(2)
	assert_int(stats.filtered_out).is_equal(5)
	var other_build := RunStats.new()
	other_build.build_filter = 999
	other_build.read_text(_fixture())
	assert_int(other_build.runs).is_equal(0)


func test_an_empty_month_reports_nothing_without_failing() -> void:
	var stats := RunStats.new()
	stats.read_text("")
	assert_int(stats.runs).is_equal(0)
	assert_str(stats.render()).contains("Nothing to report")
	var folder := RunStats.new()
	folder.read_folder(_base.path_join("no-such-folder"))
	assert_int(folder.files).is_equal(0)


func test_median_of_an_even_count_is_the_mean_of_the_middle_two() -> void:
	assert_float(RunStats.median([1, 4, 2, 3])).is_equal(2.5)
	assert_float(RunStats.median([])).is_equal(0.0)
	assert_float(RunStats.median([7])).is_equal(7.0)
