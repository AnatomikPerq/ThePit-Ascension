extends GdUnitTestSuite
## Asking whether a finished run may be reported, and holding the answer.
##
## - Nobody has answered until somebody does: the default is UNASKED, and a
##   value the file cannot vouch for reads as UNASKED, never as YES.
## - The question is asked in a build that could send, while unanswered, and
##   over nothing else — decided by a pure function, so a suite can ask about a
##   released build without being one.
## - Each answer is recorded and saved and ends the asking; closing without one
##   is NO. The focus opens on the answer that declines, and the two answers
##   look the same, so neither is the one the screen leans towards.
## - The settings row turns it on and off, and touching it is an answer.
##
## The settings file is redirected for every case: an answer given here must
## never become this machine's.

const SETTINGS_FILE := "user://thepit_consent_test.cfg"
const CONSENT_PANEL: PackedScene = preload("res://scenes/ui/ConsentPanel.tscn")
const SETTINGS_PANEL: PackedScene = preload("res://scenes/ui/SettingsPanel.tscn")
const MAIN_MENU: PackedScene = preload("res://scenes/MainMenu.tscn")
const SIDES: Array[Side] = [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]

var _real_settings_path: String
var _spawned: Array[Node] = []


func before() -> void:
	_real_settings_path = Settings.save_path


func after() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))
	Settings.save_path = _real_settings_path
	Settings.load_settings()
	TranslationServer.set_locale("en")


func before_test() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))
	Settings.save_path = SETTINGS_FILE
	Settings.load_settings()


func after_test() -> void:
	for node in _spawned:
		if is_instance_valid(node):
			node.free()
	_spawned.clear()
	get_viewport().gui_release_focus()
	TranslationServer.set_locale("en")


func _add(node: Node) -> Node:
	add_child(node)
	_spawned.append(node)
	return node


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		get_viewport().push_input(event)


## What the file on disk says, read cold — not what the autoload remembers.
func _saved() -> Variant:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_FILE) != OK:
		return null
	return cf.get_value(Settings.SECTION, "share_runs", null)


func _open_panel() -> ConsentPanel:
	var panel: ConsentPanel = _add(CONSENT_PANEL.instantiate())
	panel.open()
	return panel


# ── The setting ─────────────────────────────────────────────────────────────
func test_nobody_has_answered_until_somebody_does() -> void:
	assert_str(Settings.share_runs).is_equal(RunTelemetry.UNASKED)
	assert_array(Settings.KEYS).contains([&"share_runs"])


func test_a_junk_value_in_the_file_is_unasked_and_never_yes() -> void:
	for junk: Variant in ["maybe", "YES", "", 1, true]:
		var cf := ConfigFile.new()
		cf.set_value(Settings.SECTION, "share_runs", junk)
		cf.save(SETTINGS_FILE)
		Settings.load_settings()
		assert_str(Settings.share_runs).override_failure_message(
			"%s in the file was read as %s" % [var_to_str(junk), Settings.share_runs]) \
			.is_equal(RunTelemetry.UNASKED)
	Settings.share_runs = "sure, why not"
	assert_str(Settings.share_runs).is_equal(RunTelemetry.UNASKED)


func test_an_answer_survives_a_restart() -> void:
	for answer in [RunTelemetry.YES, RunTelemetry.NO]:
		Settings.share_runs = answer
		assert_str(str(_saved())).is_equal(answer)
		Settings.load_settings()
		assert_str(Settings.share_runs).is_equal(answer)


func test_a_reset_turns_sharing_off_without_asking_again() -> void:
	Settings.share_runs = RunTelemetry.YES
	Settings.reset_to_defaults()
	assert_str(Settings.share_runs).is_equal(RunTelemetry.NO)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))
	Settings.load_settings()
	Settings.reset_to_defaults()
	assert_str(Settings.share_runs).override_failure_message(
		"a reset is not an answer: unasked stays unasked").is_equal(RunTelemetry.UNASKED)


# ── When the question is asked ──────────────────────────────────────────────
func test_the_question_is_asked_only_unanswered_in_a_build_that_could_send() -> void:
	assert_bool(ConsentPanel.should_ask(true, RunTelemetry.UNASKED, false)).is_true()
	assert_bool(ConsentPanel.should_ask(false, RunTelemetry.UNASKED, false)).is_false()
	assert_bool(ConsentPanel.should_ask(true, RunTelemetry.YES, false)).is_false()
	assert_bool(ConsentPanel.should_ask(true, RunTelemetry.NO, false)).is_false()
	assert_bool(ConsentPanel.should_ask(true, RunTelemetry.UNASKED, true)).override_failure_message(
		"the question must never come up over another panel").is_false()


func test_this_process_could_never_send_so_the_menu_does_not_ask() -> void:
	assert_bool(RunTelemetry.available()).is_false()
	assert_bool(RunTelemetry.available(true, true)).override_failure_message(
		"a test run is not the game, released build or not").is_false()
	var menu: Control = _add(MAIN_MENU.instantiate())
	await _frames(3)
	assert_bool((menu.get_node(^"ConsentPanel") as Control).visible).is_false()
	assert_str(Settings.share_runs).is_equal(RunTelemetry.UNASKED)


# ── The panel ───────────────────────────────────────────────────────────────
func test_each_answer_is_recorded_saved_and_ends_the_asking() -> void:
	for pair in [["YesBtn", RunTelemetry.YES], ["NoBtn", RunTelemetry.NO]]:
		Settings.share_runs = RunTelemetry.UNASKED
		var panel := _open_panel()
		(panel.get_node("Frame/Box/Buttons/%s" % pair[0]) as Button).pressed.emit()
		assert_bool(panel.visible).is_false()
		assert_str(Settings.share_runs).is_equal(pair[1])
		assert_str(str(_saved())).is_equal(pair[1])
		assert_bool(ConsentPanel.should_ask(true, Settings.share_runs, false)).is_false()


func test_leaving_without_an_answer_is_no_and_is_remembered() -> void:
	var panel := _open_panel()
	await _frames(1)
	_key(KEY_ESCAPE)
	await _frames(2)
	assert_bool(panel.visible).is_false()
	assert_str(Settings.share_runs).is_equal(RunTelemetry.NO)
	assert_str(str(_saved())).is_equal(RunTelemetry.NO)
	assert_bool(ConsentPanel.should_ask(true, Settings.share_runs, false)).is_false()


func test_closing_after_an_answer_does_not_overwrite_it() -> void:
	Settings.share_runs = RunTelemetry.YES
	var panel := _open_panel()
	panel.close()
	assert_str(Settings.share_runs).is_equal(RunTelemetry.YES)


func test_the_focus_opens_on_no_and_the_answers_weigh_the_same() -> void:
	var panel := _open_panel()
	await _frames(2)
	assert_object(get_viewport().gui_get_focus_owner()).override_failure_message(
		"an accidental accept must decline").is_same(panel.no_btn)
	# Both buttons reachable with the four directions alone.
	var reached := _reachable(panel.no_btn, panel)
	assert_bool(reached.has(panel.yes_btn)).is_true()
	for locale in ["en", "ru"]:
		TranslationServer.set_locale(locale)
		await _frames(2)
		assert_vector(panel.yes_btn.size).override_failure_message(
			"in %s the two answers are different sizes" % locale) \
			.is_equal(panel.no_btn.size)
	assert_str(str(panel.yes_btn.theme_type_variation)) \
		.is_equal(str(panel.no_btn.theme_type_variation))
	for property in [&"flat", &"modulate", &"self_modulate"]:
		assert_that(panel.yes_btn.get(property)).is_equal(panel.no_btn.get(property))


func test_the_panel_fits_its_frame_in_both_languages() -> void:
	var panel := _open_panel()
	for locale in ["en", "ru"]:
		TranslationServer.set_locale(locale)
		await _frames(2)
		_assert_fits(panel.get_node(^"Frame") as Control, "consent panel (%s)" % locale)


# ── The settings row ────────────────────────────────────────────────────────
func test_the_settings_row_flips_it_both_ways_and_is_an_answer() -> void:
	var panel: SettingsPanel = _add(SETTINGS_PANEL.instantiate())
	var row: OptionRow = panel.get_node(^"Frame/Box/Rows/ShareRuns")
	assert_bool(row.toggle.button_pressed).override_failure_message(
		"an unanswered question has to look like the no it means").is_false()
	row.toggle.button_pressed = true
	assert_str(Settings.share_runs).is_equal(RunTelemetry.YES)
	assert_str(str(_saved())).is_equal(RunTelemetry.YES)
	row.toggle.button_pressed = false
	assert_str(Settings.share_runs).is_equal(RunTelemetry.NO)
	assert_str(str(_saved())).is_equal(RunTelemetry.NO)
	Settings.share_runs = RunTelemetry.YES
	assert_bool(row.toggle.button_pressed).override_failure_message(
		"the row follows the setting changing behind it").is_true()


func test_the_settings_frame_still_holds_every_row() -> void:
	var panel: SettingsPanel = _add(SETTINGS_PANEL.instantiate())
	panel.open()
	for locale in ["en", "ru"]:
		TranslationServer.set_locale(locale)
		await _frames(2)
		var frame := panel.get_node(^"Frame") as Control
		_assert_fits(frame, "settings panel (%s)" % locale)
		assert_float(frame.size.y).override_failure_message(
			"the settings frame is taller than a 1080 screen").is_less_equal(1080.0)


# ── Helpers ─────────────────────────────────────────────────────────────────
## A container grows past its authored rectangle when its children need more,
## and then it is no longer centred where the scene put it. Fitting means the
## authored size is still at least what the contents ask for.
func _assert_fits(frame: Control, what: String) -> void:
	var need := frame.get_combined_minimum_size()
	var authored := Vector2(frame.offset_right - frame.offset_left,
			frame.offset_bottom - frame.offset_top)
	assert_bool(need.x <= authored.x + 0.5 and need.y <= authored.y + 0.5) \
		.override_failure_message("%s needs %s and is authored at %s" % [what, need, authored]) \
		.is_true()


func _reachable(from: Control, root: Node) -> Array[Control]:
	var seen: Array[Control] = [from]
	var queue: Array[Control] = [from]
	while not queue.is_empty():
		var at: Control = queue.pop_front()
		for side in SIDES:
			var next := at.find_valid_focus_neighbor(side)
			if next != null and root.is_ancestor_of(next) and not seen.has(next):
				seen.append(next)
				queue.append(next)
	return seen
