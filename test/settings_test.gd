extends GdUnitTestSuite
## What a player's settings do, and that they are still there next time.
##
## The file is redirected for the whole suite, and everything it touched —
## bus levels, the two Fx scales, the music switch — is put back afterwards.
## These are this machine's real settings and a suite has no business leaving
## the developer's game quieter than it found it.
##
## Fullscreen is the one setting not exercised: under a headless display there
## is no window, and `Settings` skips it there on purpose.

const TEST_FILE := "user://thepit_settings_test.cfg"

var _real_path: String


func before() -> void:
	_real_path = Settings.save_path


func after() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_FILE))
	Settings.save_path = _real_path
	Settings.load_settings()
	Fx.shake_scale = 1.0
	Fx.flash_scale = 1.0


func before_test() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_FILE))
	Settings.save_path = TEST_FILE
	Settings.load_settings() # no file: every default
	# Whatever an earlier suite left the camera doing. A case that asserts "the
	# camera does not move" must start from a camera that is not already moving.
	Fx._trauma = 0.0


func _bus_db(bus: String) -> float:
	return AudioServer.get_bus_volume_db(AudioServer.get_bus_index(bus))


func test_with_no_file_everything_is_as_authored() -> void:
	assert_float(Settings.master_volume).is_equal(1.0)
	assert_float(Settings.screen_shake).is_equal(1.0)
	assert_float(Settings.flashes).is_equal(1.0)
	assert_bool(Settings.music_enabled).is_true()
	assert_bool(Settings.show_fps).is_false()
	assert_float(Fx.shake_scale).is_equal(1.0)


## A slider sits ON TOP of the bus layout. The layout authors Music well under
## the effects, and a player's 100% has to still mean that mix.
func test_full_volume_is_the_mix_the_layout_authored() -> void:
	var layout: AudioBusLayout = load("res://default_bus_layout.tres")
	assert_object(layout).is_not_null()
	assert_float(_bus_db("Music")).override_failure_message(
		"at 100% the Music bus must sit where default_bus_layout.tres put it") \
		.is_equal_approx(Settings.bus_db(&"Music", 1.0), 0.01)
	assert_float(Settings.bus_db(&"Music", 1.0)) \
		.is_less(Settings.bus_db(&"SFX", 1.0))


func test_a_slider_turns_its_own_bus_down_and_no_other() -> void:
	var sfx_before := _bus_db("SFX")
	var music_before := _bus_db("Music")
	Settings.music_volume = 0.5
	assert_float(_bus_db("Music")).override_failure_message(
		"half volume is about six decibels down").is_equal_approx(music_before - 6.02, 0.1)
	assert_float(_bus_db("SFX")).is_equal_approx(sfx_before, 0.001)


func test_zero_mutes_and_anything_above_it_unmutes() -> void:
	var index := AudioServer.get_bus_index("SFX")
	Settings.sfx_volume = 0.0
	assert_bool(AudioServer.is_bus_mute(index)).is_true()
	Settings.sfx_volume = 0.3
	assert_bool(AudioServer.is_bus_mute(index)).is_false()


func test_values_are_clamped_rather_than_trusted() -> void:
	Settings.master_volume = 7.0
	assert_float(Settings.master_volume).is_equal(1.0)
	Settings.screen_shake = -2.0
	assert_float(Settings.screen_shake).is_equal(0.0)


# ── Shake and flashes ───────────────────────────────────────────────────────
func test_shake_turned_off_never_reaches_the_camera() -> void:
	Settings.screen_shake = 0.0
	Fx.shake(1.0)
	var worst := 0.0
	for i in 8:
		worst = maxf(worst, Fx.get_shake_offset().length())
	assert_float(worst).override_failure_message(
		"with shake at zero the camera must not move for anything").is_equal(0.0)


func test_shake_turned_down_is_weaker_not_gone() -> void:
	Settings.screen_shake = 0.5
	assert_float(Fx.shake_scale).is_equal(0.5)
	Fx.shake(1.0)
	var worst := 0.0
	# A fresh random sample each call inside a decaying envelope, so the peak
	# over a handful is what gets asserted — see CLAUDE.md §5.
	for i in 40:
		worst = maxf(worst, Fx.get_shake_offset().length())
	assert_float(worst).is_greater(0.0)
	# Trauma 0.5 squared is a quarter of the full offset on each axis.
	assert_float(worst).is_less(Fx.SHAKE_MAX_OFFSET * 0.25 * 1.5)


func test_flashes_scale_is_handed_to_fx() -> void:
	Settings.flashes = 0.0
	assert_float(Fx.flash_scale).is_equal(0.0)
	Settings.flashes = 1.0
	assert_float(Fx.flash_scale).is_equal(1.0)


# ── Music ───────────────────────────────────────────────────────────────────
## The M key and the settings screen are one switch, whichever is flipped.
func test_the_music_key_and_the_setting_are_the_same_switch() -> void:
	Settings.music_enabled = false
	assert_bool(Audio.music_enabled).is_false()
	Audio.toggle_music()
	assert_bool(Settings.music_enabled).override_failure_message(
		"pressing M must be remembered as the setting").is_true()


# ── The file ────────────────────────────────────────────────────────────────
func test_a_change_is_on_disk_at_once_and_comes_back() -> void:
	Settings.music_volume = 0.25
	Settings.screen_shake = 0.4
	Settings.show_fps = true
	# No Apply button and no "save on exit": it is in the file already.
	var written := ConfigFile.new()
	assert_int(written.load(TEST_FILE)).is_equal(OK)
	assert_float(float(written.get_value(Settings.SECTION, "music_volume", -1.0))) \
		.is_equal_approx(0.25, 0.001)
	assert_float(float(written.get_value(Settings.SECTION, "screen_shake", -1.0))) \
		.is_equal_approx(0.4, 0.001)

	# What starting the game again does: whatever was applied is gone, and the
	# file is all there is.
	Fx.shake_scale = 1.0
	Settings.load_settings()
	assert_float(Settings.music_volume).is_equal_approx(0.25, 0.001)
	assert_float(Settings.screen_shake).is_equal_approx(0.4, 0.001)
	assert_bool(Settings.show_fps).is_true()
	assert_float(Fx.shake_scale).override_failure_message(
		"a loaded setting has to be applied, not merely held").is_equal_approx(0.4, 0.001)


func test_every_key_survives_a_round_trip() -> void:
	Settings.master_volume = 0.9
	Settings.sfx_volume = 0.8
	Settings.music_volume = 0.7
	Settings.ui_volume = 0.6
	Settings.screen_shake = 0.5
	Settings.flashes = 0.4
	Settings.show_fps = true
	var on_disk := ConfigFile.new()
	on_disk.load(TEST_FILE)
	for key in Settings.KEYS:
		assert_bool(on_disk.has_section_key(Settings.SECTION, String(key))) \
			.override_failure_message("'%s' was never written" % key).is_true()
	Settings.reset_to_defaults()
	assert_float(Settings.master_volume).is_equal(1.0)
	assert_float(Settings.flashes).is_equal(1.0)
	assert_bool(Settings.show_fps).is_false()


## A file from a build that had fewer settings loads, and what it does not
## mention is simply the default.
func test_an_older_file_still_loads() -> void:
	var old := ConfigFile.new()
	old.set_value(Settings.SECTION, "music_volume", 0.1)
	old.save(TEST_FILE)
	Settings.load_settings()
	assert_float(Settings.music_volume).is_equal_approx(0.1, 0.001)
	assert_float(Settings.screen_shake).is_equal(1.0)
