extends GdUnitTestSuite
## What a machine remembers about its climbers, and what an end screen is told.
##
## The save is redirected for the whole suite. `Game.finish_run()` writes to
## disk, and a test that finishes a run must never be able to overwrite the
## developer's real best score — which is exactly what the UI harness used to
## have to tiptoe around.

const TEST_SAVE := "user://thepit_records_test.cfg"

var _real_path: String
var _real_best: int
var _real_character: StringName


func before() -> void:
	_real_path = Game.save_path
	_real_best = Game.best_score
	_real_character = Game.selected_character


func after() -> void:
	Game.save_path = _real_path
	Game.load_save()
	Game.best_score = _real_best
	Game.selected_character = _real_character
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))


func before_test() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	Game.save_path = TEST_SAVE
	Game.load_save()
	Game.new_run()


func _score(points: int) -> void:
	Game.local_run().score = points


func test_a_climber_nobody_has_played_has_an_empty_book() -> void:
	var record := Game.record_of(&"cyn")
	assert_int(record.runs).is_equal(0)
	assert_int(record.best_score).is_equal(0)
	assert_float(record.best_ascent).is_equal(0.0)


func test_a_finished_run_goes_on_that_climbers_book_only() -> void:
	_score(1200)
	Game.finish_run(&"tessa", 0.4, false)
	assert_int(Game.record_of(&"tessa").runs).is_equal(1)
	assert_int(Game.record_of(&"tessa").best_score).is_equal(1200)
	assert_float(Game.record_of(&"tessa").best_ascent).is_equal_approx(0.4, 0.001)
	assert_int(Game.record_of(&"cyn").runs) \
		.override_failure_message("Tessa's run was written into Cyn's book").is_equal(0)


func test_records_only_ever_go_up() -> void:
	_score(900)
	Game.finish_run(&"cyn", 0.7, false)
	Game.new_run()
	_score(300)
	Game.finish_run(&"cyn", 0.2, false)
	var record := Game.record_of(&"cyn")
	assert_int(record.runs).is_equal(2)
	assert_int(record.best_score).is_equal(900)
	assert_float(record.best_ascent).is_equal_approx(0.7, 0.001)
	assert_int(record.wins).is_equal(0)


func test_a_win_is_counted_and_the_machine_best_is_reported_once() -> void:
	_score(5000)
	assert_bool(Game.finish_run(&"cyn", 1.0, true)) \
		.override_failure_message("the first score on a fresh save is a record").is_true()
	assert_int(Game.record_of(&"cyn").wins).is_equal(1)
	Game.new_run()
	_score(5000)
	assert_bool(Game.finish_run(&"cyn", 1.0, true)) \
		.override_failure_message("equalling the best is not beating it").is_false()
	assert_int(Game.best_score).is_equal(5000)


func test_the_book_survives_a_restart_of_the_game() -> void:
	_score(777)
	Game.finish_run(&"uzi", 0.55, true)
	# What starting the game again does.
	Game.records.clear()
	Game.best_score = 0
	Game.load_save()
	var record := Game.record_of(&"uzi")
	assert_int(record.best_score).is_equal(777)
	assert_int(record.runs).is_equal(1)
	assert_int(record.wins).is_equal(1)
	assert_float(record.best_ascent).is_equal_approx(0.55, 0.001)
	assert_int(Game.best_score).is_equal(777)


## A save written before records existed has only the two old keys.
func test_an_old_save_still_loads() -> void:
	var old := ConfigFile.new()
	old.set_value("run", "best_score", 4321)
	old.set_value("run", "character", "tessa")
	old.save(TEST_SAVE)
	Game.load_save()
	assert_int(Game.best_score).is_equal(4321)
	assert_bool(Game.records.is_empty()).is_true()


# ── What the end screen is told ─────────────────────────────────────────────
func test_a_summary_reads_as_the_end_screen_always_did() -> void:
	var summary := RunSummary.new()
	summary.score = 1500
	summary.kills = 7
	summary.max_combo = 3
	summary.depth = 9000
	summary.time_text = "2:05"
	summary.best_score = 4000
	var text := summary.as_text()
	assert_str(text).contains("SCORE 1500")
	assert_str(text).contains("KILLS 7")
	assert_str(text).contains("MAX COMBO x3")
	assert_str(text).contains("TIME 2:05")
	assert_str(text).contains("BEST 4000")
	summary.new_record = true
	assert_str(summary.as_text()).contains("NEW RECORD!")


func test_a_headline_leads_and_a_watcher_reports_only_the_time() -> void:
	var summary := RunSummary.new()
	summary.headline = "PLAYER 3 WON THE RACE"
	summary.watching = true
	summary.time_text = "1:00"
	assert_str(summary.as_text()).is_equal("PLAYER 3 WON THE RACE\n\nTIME 1:00")
