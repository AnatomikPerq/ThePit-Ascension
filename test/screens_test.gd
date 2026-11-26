extends GdUnitTestSuite
## The screens around a run — the parts of them that can be wrong while looking
## fine in a screenshot.
##
## - A settings row is a window onto `Settings`, both ways: moving it writes the
##   setting, and the setting changing behind its back moves it.
## - The controls list reports the InputMap rather than repeating it, so the key
##   it shows is the key that is bound — including after it is re-bound.
## - The end screen is filled from a `RunSummary`, with the two cases a string
##   could never show apart: a record, and somebody who only watched.
## - What is typed into the seed box means what the box says it means.
## - Neither the save nor the settings of a process that is exercising the game
##   are the player's own files.
##
## The settings file is redirected for the whole suite and put back afterwards.

const SETTINGS_FILE := "user://thepit_screens_test.cfg"
const MENU_SCRIPT := preload("res://scripts/main_menu.gd")
const SETTINGS_PANEL: PackedScene = preload("res://scenes/ui/SettingsPanel.tscn")
const CONTROL_ROW: PackedScene = preload("res://scenes/ui/ControlRow.tscn")
const END_SCREEN: PackedScene = preload("res://scenes/ui/EndScreen.tscn")
const PAUSE_OVERLAY: PackedScene = preload("res://scenes/ui/PauseOverlay.tscn")

## An action this suite makes up, binds and removes, so that no real binding is
## ever touched.
const PROBE_ACTION: StringName = &"screens_test_probe"

var _real_settings_path: String
var _spawned: Array[Node] = []


func before() -> void:
	_real_settings_path = Settings.save_path


func after() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))
	Settings.save_path = _real_settings_path
	Settings.load_settings()


func before_test() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))
	Settings.save_path = SETTINGS_FILE
	Settings.load_settings()


func after_test() -> void:
	for node in _spawned:
		if is_instance_valid(node):
			node.free()
	_spawned.clear()
	if InputMap.has_action(PROBE_ACTION):
		InputMap.erase_action(PROBE_ACTION)


func _add(node: Node) -> Node:
	add_child(node)
	_spawned.append(node)
	return node


func _key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	return event


# ── Settings rows ───────────────────────────────────────────────────────────
func test_a_settings_row_shows_the_setting_and_writes_it() -> void:
	var panel: SettingsPanel = _add(SETTINGS_PANEL.instantiate())
	var row: OptionRow = panel.get_node(^"Frame/Box/Rows/Music")
	assert_float(row.slider.value).is_equal(Settings.music_volume)
	row.slider.value = 0.35
	assert_float(Settings.music_volume).override_failure_message(
		"moving the slider did not write the setting").is_equal_approx(0.35, 0.001)
	assert_str(row.value_label.text).is_equal("35%")


func test_a_settings_row_follows_the_setting_changing_behind_it() -> void:
	var panel: SettingsPanel = _add(SETTINGS_PANEL.instantiate())
	var shake: OptionRow = panel.get_node(^"Frame/Box/Rows/Shake")
	var fps: OptionRow = panel.get_node(^"Frame/Box/Rows/Fps")
	Settings.screen_shake = 0.2
	Settings.show_fps = true
	assert_float(shake.slider.value).is_equal_approx(0.2, 0.001)
	assert_bool(fps.toggle.button_pressed).is_true()
	# RESET is exactly this: the settings move and every row has to follow.
	panel.reset_btn.pressed.emit()
	assert_float(shake.slider.value).is_equal(1.0)
	assert_bool(fps.toggle.button_pressed).is_false()


## Every setting there is has a row, and every row edits a setting there is. A
## setting with no row cannot be changed; a row with a misspelt key edits
## nothing and says nothing.
func test_every_setting_has_exactly_one_row() -> void:
	var panel: SettingsPanel = _add(SETTINGS_PANEL.instantiate())
	var seen: Array[StringName] = []
	for row in panel.get_node(^"Frame/Box/Rows").get_children():
		if row is OptionRow:
			seen.append((row as OptionRow).key)
	var wanted: Array[StringName] = Settings.KEYS.duplicate()
	seen.sort()
	wanted.sort()
	assert_array(seen).is_equal(wanted)


# ── The controls list ───────────────────────────────────────────────────────
func test_a_control_row_shows_the_key_that_is_bound() -> void:
	InputMap.add_action(PROBE_ACTION)
	InputMap.action_add_event(PROBE_ACTION, _key(KEY_K))
	var row: ControlRow = CONTROL_ROW.instantiate()
	row.actions = [PROBE_ACTION] as Array[StringName]
	row.title = "PROBE"
	_add(row)
	assert_array(Array(row.shown_keys())).is_equal(["K"])

	# Bound to something else, and asked again: the row is a report, not a copy.
	InputMap.action_erase_events(PROBE_ACTION)
	InputMap.action_add_event(PROBE_ACTION, _key(KEY_ESCAPE))
	row.refresh()
	assert_array(Array(row.shown_keys())).is_equal(["ESC"])


func test_mouse_buttons_have_names_and_an_unbound_action_shows_nothing() -> void:
	InputMap.add_action(PROBE_ACTION)
	assert_array(Array(KeyNames.of_action(PROBE_ACTION))).is_empty()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	InputMap.action_add_event(PROBE_ACTION, click)
	assert_str(KeyNames.first(PROBE_ACTION)).is_equal("RMB")
	assert_str(KeyNames.first(&"no_such_action_anywhere")).is_empty()


## The real bindings, as the list will print them. This is the legend the main
## menu used to keep by hand, and got wrong.
func test_the_air_dash_and_the_second_weapon_are_where_the_list_says() -> void:
	assert_array(Array(KeyNames.of_action(&"air_dash"))).contains(["SHIFT"])
	assert_array(Array(KeyNames.of_action(&"attack_alt"))).contains(["RMB"])
	assert_array(Array(KeyNames.of_action(&"attack"))).contains(["LMB"])


# ── The end screen ──────────────────────────────────────────────────────────
func _summary() -> RunSummary:
	var summary := RunSummary.new()
	summary.score = 12480
	summary.kills = 37
	summary.max_combo = 6
	summary.depth = 6120
	summary.ascent = 0.62
	summary.best_ascent = 0.71
	summary.level = 5
	summary.level_count = 8
	summary.level_title = "COLD STORAGE"
	summary.time_text = "7:42"
	summary.best_score = 15300
	summary.world_seed = 424242
	return summary


func test_the_end_screen_is_filled_from_the_summary() -> void:
	var screen: EndScreen = _add(END_SCREEN.instantiate())
	screen.show_summary(_summary())
	assert_bool(screen.card.visible).is_true()
	assert_str(screen.score_value.text).is_equal("12480")
	assert_str(screen.kills_value.text).is_equal("37")
	assert_str(screen.chain_value.text).is_equal("x6")
	assert_str(screen.time_value.text).is_equal("7:42")
	assert_str(screen.reached.text).contains("LEVEL 5 / 8")
	assert_str(screen.reached.text).contains("COLD STORAGE")
	assert_float(screen.climb_bar.value).is_equal_approx(0.62, 0.001)
	assert_float(screen.best_mark.anchor_left).override_failure_message(
		"the mark on the bar is where her best ever is").is_equal_approx(0.71, 0.001)
	assert_str(screen.record.text).is_equal("BEST 15300")
	assert_str(screen.seed_label.text).is_equal("SEED 424242")
	assert_bool(screen.headline.visible).is_false()


func test_a_record_says_so_and_the_best_mark_never_trails_this_run() -> void:
	var summary := _summary()
	summary.new_record = true
	summary.ascent = 0.9
	summary.best_ascent = 0.71 # stale: this run just beat it
	var screen: EndScreen = _add(END_SCREEN.instantiate())
	screen.show_summary(summary)
	assert_str(screen.record.text).is_equal("NEW RECORD!")
	assert_float(screen.best_mark.anchor_left).is_equal_approx(0.9, 0.001)


## Somebody who joined to watch has a clock and nothing to put in a card.
func test_a_watcher_gets_the_headline_and_the_time_and_no_card() -> void:
	var summary := RunSummary.new()
	summary.watching = true
	summary.headline = "PLAYER 3 WON THE RACE"
	summary.time_text = "9:03"
	var screen: EndScreen = _add(END_SCREEN.instantiate())
	screen.show_summary(summary)
	assert_bool(screen.card.visible).is_false()
	assert_bool(screen.stats.visible).is_true()
	assert_str(screen.stats.text).is_equal("TIME 9:03")
	assert_bool(screen.headline.visible).is_true()
	assert_str(screen.headline.text).is_equal("PLAYER 3 WON THE RACE")


## World.tscn instances this scene twice and overrides these two by path, and
## world.gd writes to them by name. They are part of the scene's contract.
func test_the_two_labels_the_world_reaches_for_are_still_there() -> void:
	var screen: EndScreen = _add(END_SCREEN.instantiate())
	assert_object(screen.get_node_or_null(^"Title") as Label).is_not_null()
	assert_object(screen.get_node_or_null(^"SubTitle") as Label).is_not_null()
	assert_int(screen.get_node(^"Title").get_index()).is_equal(0)
	assert_int(screen.get_node(^"SubTitle").get_index()).is_equal(1)


# ── The pause overlay ───────────────────────────────────────────────────────
func test_the_pause_overlay_names_the_pit_and_keeps_its_three_signals() -> void:
	var overlay: PauseOverlay = _add(PAUSE_OVERLAY.instantiate())
	overlay.set_seed(20260728)
	assert_str(overlay.seed_label.text).is_equal("SEED 20260728")
	assert_bool(overlay.seed_label.visible).is_true()
	var fired: Array[String] = []
	overlay.resume_pressed.connect(func() -> void: fired.append("resume"))
	overlay.restart_pressed.connect(func() -> void: fired.append("restart"))
	overlay.menu_pressed.connect(func() -> void: fired.append("menu"))
	overlay.resume_btn.pressed.emit()
	overlay.restart_btn.pressed.emit()
	overlay.menu_btn.pressed.emit()
	assert_array(fired).is_equal(["resume", "restart", "menu"])


func test_a_panel_opened_from_the_pause_overlay_closes_with_it() -> void:
	var overlay: PauseOverlay = _add(PAUSE_OVERLAY.instantiate())
	overlay.visible = true
	overlay.settings_btn.pressed.emit()
	assert_bool(overlay.settings_panel.visible).is_true()
	overlay.visible = false
	assert_bool(overlay.settings_panel.visible).override_failure_message(
		"a panel left open would still be up the next time the game is paused") \
		.is_false()


# ── The seed box ────────────────────────────────────────────────────────────
func test_an_empty_seed_box_rolls_a_fresh_pit() -> void:
	assert_int(MENU_SCRIPT.seed_from("")).is_equal(0)
	assert_int(MENU_SCRIPT.seed_from("   ")).is_equal(0)


func test_digits_are_that_pit_and_a_word_is_always_the_same_pit() -> void:
	assert_int(MENU_SCRIPT.seed_from("20260728")).is_equal(20260728)
	assert_int(MENU_SCRIPT.seed_from(" 42 ")).is_equal(42)
	var word: int = MENU_SCRIPT.seed_from("murder drones")
	assert_int(word).is_not_equal(0)
	assert_int(MENU_SCRIPT.seed_from("murder drones")).is_equal(word)
	assert_int(MENU_SCRIPT.seed_from("murder drone")).is_not_equal(word)


## 0 means "roll one". Something that was typed must never mean that.
func test_a_typed_seed_is_never_the_one_that_means_random() -> void:
	assert_int(MENU_SCRIPT.seed_from("0")).is_not_equal(0)
	assert_int(MENU_SCRIPT.seed_from("-17")).is_equal(17)


# ── Whose files these are ───────────────────────────────────────────────────
## This suite is itself a harness run, so the answer is known: not the player's.
func test_a_test_run_does_not_keep_the_players_files() -> void:
	assert_bool(Harness.running()).is_true()
	assert_str(Harness.path_for("user://thepit_save.cfg")) \
		.is_equal("user://thepit_save.harness.cfg")
	assert_str(_real_settings_path).override_failure_message(
		"a test run was about to write the player's own settings file") \
		.is_not_equal(Settings.SAVE_PATH)
	assert_str(Game.save_path).override_failure_message(
		"a test run was about to write the player's own save") \
		.is_not_equal(Game.SAVE_PATH)


func test_a_climbers_book_reads_in_one_line_and_in_three() -> void:
	var record: RefCounted = Game.record_of(&"nobody_has_played_this_one")
	assert_str(record.line()).is_empty()
	assert_str(record.summary()).is_equal("NO RUNS YET")
	record.runs = 4
	record.wins = 1
	record.best_score = 9000
	record.best_ascent = 0.625
	assert_str(record.line()).contains("9000")
	assert_str(record.line()).contains("63%")
	assert_str(record.summary()).contains("4 RUNS")
