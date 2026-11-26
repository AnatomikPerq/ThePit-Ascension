extends GdUnitTestSuite
## The HUD's logic — the part of it that can be wrong without looking wrong.
##
## What it draws is checked by eye (tools/ui_check.tscn). What is here is the
## wiring: a heart row that matches the health it was given, a chip for every
## upgrade that has something to show and none for one that does not, a
## cooldown that is the avatar's own answer rather than a second clock, an
## ascent bar marked where the profile says the milestones are.
##
## And one check on data rather than code, because the HUD is only as honest as
## the upgrades it is handed: anything on a button must say which button.

const HUD_SCENE: PackedScene = preload("res://scenes/ui/HUD.tscn")
const PLAYER_SCENE: PackedScene = preload("res://scenes/Player.tscn")
const ROSTER: CharacterRoster = preload("res://data/characters/roster.tres")

## Effects that are used by pressing something. The rest are always on.
const ON_A_BUTTON: Array[int] = [
	UpgradeDef.Effect.ATTACK, UpgradeDef.Effect.SHOCKWAVE,
	UpgradeDef.Effect.RANGED, UpgradeDef.Effect.AIR_DASH,
]

var _root: Node2D
var _hud: RunHud


func before_test() -> void:
	Game.new_run()
	_root = Node2D.new()
	add_child(_root)
	_hud = HUD_SCENE.instantiate()
	add_child(_hud)


func after_test() -> void:
	if is_instance_valid(_hud):
		_hud.free()
	if is_instance_valid(_root):
		_root.free()


func _avatar(id: StringName = &"cyn") -> CharacterBody2D:
	var avatar: CharacterBody2D = PLAYER_SCENE.instantiate()
	avatar.character = ROSTER.by_id(id)
	avatar.position = Vector2(0, 8000)
	_root.add_child(avatar)
	return avatar


func _upgrade(id: StringName, effect: UpgradeDef.Effect) -> UpgradeDef:
	for def in ROSTER.by_id(id).upgrades:
		if def.effect == effect:
			return def
	return null


func _full_hearts() -> int:
	var count := 0
	for heart: HudHeart in _hud.hp_bar.get_children():
		if heart.full:
			count += 1
	return count


# ── Hearts ──────────────────────────────────────────────────────────────────
func test_the_heart_row_is_the_health_it_was_given() -> void:
	_hud.build_hp_bar(5, 3)
	assert_int(_hud.hp_bar.get_child_count()).is_equal(5)
	assert_int(_full_hearts()).is_equal(3)
	_hud.update_hp(1)
	assert_int(_full_hearts()).is_equal(1)
	_hud.update_hp(4)
	assert_int(_full_hearts()).is_equal(4)


func test_a_bigger_heart_row_replaces_the_old_one() -> void:
	_hud.build_hp_bar(3, 3)
	_hud.build_hp_bar(4, 4)
	assert_int(_hud.hp_bar.get_child_count()).is_equal(4)
	assert_int(_full_hearts()).is_equal(4)


## The alarm at the edges is for a climber who HAD hearts to lose. Tessa has
## one and always did, and a screen pulsing red for her whole run is noise.
func test_the_last_heart_alarm_is_not_for_a_climber_with_one_heart() -> void:
	_hud.build_hp_bar(5, 1)
	assert_bool(_hud._on_last_heart()).is_true()
	_hud.build_hp_bar(1, 1)
	assert_bool(_hud._on_last_heart()).override_failure_message(
		"a one-heart climber is always on her last heart — that is not an alarm").is_false()
	_hud.build_hp_bar(5, 2)
	assert_bool(_hud._on_last_heart()).is_false()


# ── Ability chips ───────────────────────────────────────────────────────────
func test_an_upgrade_on_a_button_gets_a_chip_with_its_key() -> void:
	var strike := _upgrade(&"cyn", UpgradeDef.Effect.ATTACK)
	_hud.ability_unlocked(strike)
	assert_int(_hud._ability_chips.size()).is_equal(1)
	var chip: AbilityChip = _hud._ability_chips[0]
	assert_object(chip.icon.texture).is_same(strike.icon)
	assert_str(chip.key_label.text).is_equal(strike.key_hint)
	assert_bool(chip.key_cap.visible).is_true()
	assert_int(chip.effect).is_equal(UpgradeDef.Effect.ATTACK)


func test_a_passive_upgrade_gets_a_chip_with_no_key() -> void:
	_hud.ability_unlocked(_upgrade(&"cyn", UpgradeDef.Effect.EXTRA_JUMP))
	assert_int(_hud._ability_chips.size()).is_equal(1)
	assert_bool(_hud._ability_chips[0].key_cap.visible).override_failure_message(
		"an extra jump is on no button of its own; a blank key cap says otherwise") \
		.is_false()


## A heart is already on the heart row. A chip for it would be the same fact
## in a second place.
func test_a_heart_gets_no_chip() -> void:
	_hud.ability_unlocked(_upgrade(&"cyn", UpgradeDef.Effect.MAX_HP))
	assert_int(_hud._ability_chips.size()).is_equal(0)


func test_chips_stand_before_the_charge_gauge() -> void:
	_hud.ability_unlocked(_upgrade(&"cyn", UpgradeDef.Effect.ATTACK))
	_hud.ability_unlocked(_upgrade(&"cyn", UpgradeDef.Effect.AIR_DASH))
	var gauge_at := _hud.rail_gauge.get_index()
	for chip in _hud._ability_chips:
		assert_int(chip.get_index()).is_less(gauge_at)


## The shade on a chip is the avatar's own cooldown, asked for every frame —
## not a second timer started alongside it that can fall out of step.
func test_a_chip_shows_the_avatars_own_cooldown() -> void:
	var avatar := _avatar()
	avatar.has_air_dash = true
	_hud.ability_unlocked(_upgrade(&"cyn", UpgradeDef.Effect.AIR_DASH))
	var chip: AbilityChip = _hud._ability_chips[0]
	_hud.update(avatar, 16000.0, 0.016)
	assert_float(chip.cooldown.value).is_equal(0.0)
	avatar.air_dash_cd_timer.start()
	_hud.update(avatar, 16000.0, 0.016)
	assert_float(chip.cooldown.value).is_greater(0.9)
	avatar.air_dash_cd_timer.stop()
	_hud.update(avatar, 16000.0, 0.016)
	assert_float(chip.cooldown.value).is_equal(0.0)


# ── Where am I ──────────────────────────────────────────────────────────────
func test_the_banner_and_the_corner_both_name_the_level() -> void:
	_hud.show_level_banner(3, 8, "SCRAP HEAP")
	assert_str(_hud.level_label.text).is_equal("LEVEL 3 / 8")
	assert_str(_hud.level_title.text).is_equal("SCRAP HEAP")
	assert_str(_hud.banner.title_label.text).is_equal("SCRAP HEAP")
	# A level the theme has no name for is just a number.
	_hud.show_level_banner(9, 12, "")
	assert_bool(_hud.level_title.visible).is_false()
	assert_bool(_hud.banner.title_label.visible).is_false()


func test_the_ascent_bar_is_marked_at_every_level_and_every_upgrade() -> void:
	var fractions: Array[float] = [0.875, 0.625, 0.375, 0.125]
	_hud.setup_track(fractions, 8)
	assert_int(_hud.ticks.get_child_count()).override_failure_message(
		"seven level boundaries and four upgrades").is_equal(11)
	# Marking it twice does not double the marks.
	_hud.setup_track(fractions, 8)
	assert_int(_hud.ticks.get_child_count()).is_equal(11)


func test_the_bar_follows_the_climb() -> void:
	var avatar := _avatar()
	avatar.global_position.y = 4000.0
	_hud.update(avatar, 16000.0, 0.016)
	assert_float(_hud.ascent_bar.value).is_equal_approx(75.0, 0.01)
	assert_str(_hud.depth_label.text).is_equal("4000")


## In a session the bar carries everybody else too, and stops carrying somebody
## who has left.
func test_other_climbers_are_marked_on_the_bar_and_the_local_one_is_not() -> void:
	var mine := _avatar()
	var theirs := _avatar(&"tessa")
	var players := {Game.local_peer_id: mine, 77: theirs}
	_hud.update_rivals(players, 16000.0)
	assert_int(_hud.rivals.get_child_count()).is_equal(1)
	players.erase(77)
	_hud.update_rivals(players, 16000.0)
	assert_int(_hud.rivals.get_child_count()).is_equal(0)


# ── Score ───────────────────────────────────────────────────────────────────
func test_only_the_local_run_is_shown_and_a_chain_starts_at_two() -> void:
	_hud.on_score_changed(Game.local_peer_id, 1250, 1)
	assert_str(_hud.score_label.text).is_equal("001250")
	assert_bool(_hud.combo_box.visible).is_false()
	_hud.on_score_changed(Game.local_peer_id, 1500, 3)
	assert_bool(_hud.combo_box.visible).is_true()
	assert_str(_hud.combo_label.text).is_equal("x3")
	_hud.on_score_changed(4242, 99999, 9)
	assert_str(_hud.score_label.text).override_failure_message(
		"somebody else's score reached this machine's HUD").is_equal("001500")


# ── The data the HUD is handed ──────────────────────────────────────────────
## Every upgrade has a drawing, and says which button it is on if it is on one.
## A chip with no key for something that needs a key press is the HUD lying.
func test_every_upgrade_has_an_icon_and_names_its_button() -> void:
	for character: CharacterDef in ROSTER.characters:
		for def in character.upgrades:
			assert_object(def.icon).override_failure_message(
				"%s's '%s' has no icon" % [character.id, def.id]).is_not_null()
			if def.effect in ON_A_BUTTON:
				assert_str(def.key_hint).override_failure_message(
					"%s's '%s' is used with a button and does not say which"
					% [character.id, def.id]).is_not_empty()
			else:
				assert_str(def.key_hint).override_failure_message(
					"%s's '%s' is always on, but names a button"
					% [character.id, def.id]).is_empty()
