class_name RunHud
extends Control
## In-run HUD. The layout is authored in HUD.tscn; this script only feeds it
## data. World calls update() every frame and the event hooks on change.
##
## Four corners, each answering one question while the pit is still moving:
##
##   top left     how much can I still take, and how is the run going
##   top right    where am I
##   right edge   how far is there to go — and, in a session, where is everyone
##   bottom left  what can I do, and is it ready
##
## Nothing here asks which climber is being played. An ability gets a chip by
## being an upgrade with an icon; a chip reports whatever
## `Player.cooldown_left(effect)` says; the charge gauge appears for anything
## carried that has charges.

const HEART_SCENE: PackedScene = preload("res://scenes/ui/Heart.tscn")
const CHIP_SCENE: PackedScene = preload("res://scenes/ui/AbilityChip.tscn")
const TICK_SCENE: PackedScene = preload("res://scenes/ui/AscentTick.tscn")
const MARKER_SCENE: PackedScene = preload("res://scenes/ui/AscentMarker.tscn")

## A level boundary on the ascent bar is a quieter mark than an upgrade.
const LEVEL_TICK_COLOR := Color(0.75, 0.62, 0.5, 0.55)

@onready var hp_bar: HBoxContainer = $TopLeft/HPBar
@onready var score_label: Label = $TopLeft/ScoreRow/ScoreLabel
@onready var combo_box: Control = $TopLeft/Combo
@onready var combo_label: Label = $TopLeft/Combo/ComboLabel
## How long is left to land the next kill before the chain is lost.
@onready var combo_bar: ProgressBar = $TopLeft/Combo/ComboBar
@onready var level_label: Label = $TopRight/LevelLabel
@onready var level_title: Label = $TopRight/LevelTitle
@onready var depth_label: Label = $TopRight/DepthRow/DepthLabel
@onready var fps_label: Label = $TopRight/FPSLabel
@onready var flight_label: Label = $FlightLabel
@onready var notif_label: Label = $NotificationLabel
@onready var notify_anim: AnimationPlayer = $NotifyAnim
@onready var banner: LevelBanner = $Banner
@onready var ascent_bar: ProgressBar = $Track/AscentBar
@onready var ticks: Control = $Track/Ticks
@onready var rivals: Control = $Track/Rivals
@onready var chips: HBoxContainer = $AbilityIcons
## The railgun's charge meter. Shown only for an avatar carrying something that
## HAS charges — the HUD asks the weapon, never the character.
@onready var rail_gauge: RailGauge = $AbilityIcons/RailGauge
@onready var spectator_bar: Label = $SpectatorBar
## The red at the edges: a flash when a heart goes, a slow pulse on the last.
@onready var danger_anim: AnimationPlayer = $DangerAnim

var _max_health: int = 0
var _health: int = 0
## The level line's two numbers, kept to format it again in another language.
var _level: int = 0
var _level_total: int = 0
var _score_tween: Tween
var _combo_tween: Tween
## The chips that report a cooldown, i.e. everything but the built-in dive.
var _ability_chips: Array[AbilityChip] = []
## peer id -> its mark on the ascent bar.
var _markers: Dictionary[int, Control] = {}
## The widgets that are about an avatar. A spectator has none, so rather than
## every one of them learning about spectating they are simply switched off
## together.
@onready var _avatar_widgets: Array[Control] = [
	$TopLeft, $TopRight, $Track, $AbilityIcons, $Banner,
]


# ── Hearts ──────────────────────────────────────────────────────────────────
## (Re)build the heart row. Called on spawn and when max HP grows.
func build_hp_bar(max_health: int, health: int) -> void:
	# Freed at once rather than queued: nothing is mid-signal on a heart, and a
	# row that briefly holds both generations is a row that counts wrong.
	for child in hp_bar.get_children():
		child.free()
	for i in range(max_health):
		var heart: HudHeart = HEART_SCENE.instantiate()
		heart.full = i < health
		hp_bar.add_child(heart)
	_max_health = max_health
	_health = health
	_refresh_danger()


func update_hp(health: int) -> void:
	var hearts := hp_bar.get_children()
	for i in range(hearts.size()):
		(hearts[i] as HudHeart).full = i < health
	var lost := health < _health
	_health = health
	if lost and Settings.flashes > 0.0:
		danger_anim.stop()
		danger_anim.play(&"hurt")
		if _on_last_heart():
			danger_anim.queue(&"pulse")
	else:
		_refresh_danger()


## The pulse belongs to a climber who HAD hearts to lose. Tessa has one and
## always did; for her "the last heart" is not news, it is the character.
func _on_last_heart() -> bool:
	return _health == 1 and _max_health > 1


func _refresh_danger() -> void:
	if _on_last_heart() and Settings.flashes > 0.0:
		if danger_anim.current_animation != &"pulse":
			danger_anim.play(&"pulse")
	else:
		danger_anim.play(&"RESET")


# ── Words in the middle of the screen ───────────────────────────────────────
## `text` is English or already translated: a plain line is looked up by the
## label itself, and a caller that formats a number into one translates the
## pattern first.
func show_notification(text: String) -> void:
	notif_label.text = text
	notify_anim.stop()
	notify_anim.play(&"notify")


## The level line is the one corner formatted here that stays on screen; the
## language can change under the pause overlay, so it is formatted again. The
## level's name is English in the theme and its label translates it.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready() and _level_total > 0:
		level_label.text = tr("LEVEL %d / %d") % [_level, _level_total]


## The local climber has crossed into a level. `title` is that level's name from
## the WorldTheme and may be empty. World calls this once at the start of a run
## (level 1) and again at every divider.
func show_level_banner(level: int, total: int, title: String) -> void:
	_level = level
	_level_total = total
	level_label.text = tr("LEVEL %d / %d") % [level, total]
	level_title.text = title
	level_title.visible = title != ""
	banner.announce(level, total, title)


# ── Abilities ───────────────────────────────────────────────────────────────
## The local climber has just been given `def`. Called once per upgrade, in the
## order they were taken. A heart is already on the heart row and gets no chip;
## anything else with a drawing gets one, with a key cap if it has a key.
func ability_unlocked(def: UpgradeDef) -> void:
	if def == null or def.icon == null or def.effect == UpgradeDef.Effect.MAX_HP:
		return
	var chip: AbilityChip = CHIP_SCENE.instantiate()
	chip.icon_texture = def.icon
	chip.key_text = def.key_hint
	chip.action = def.action # so the cap follows the device in the player's hands
	chip.effect = def.effect
	chips.add_child(chip)
	# Before the charge gauge, which is wide and reads as the end of the row.
	chips.move_child(chip, rail_gauge.get_index())
	_ability_chips.append(chip)
	chip.pop()


# ── The ascent bar ──────────────────────────────────────────────────────────
## Mark the bar once: where the upgrades are, and where each level ends.
## `upgrade_fractions` are fractions of the pit's DEPTH, the way WorldProfile
## holds them — 0 is the surface, which is the top of the bar.
func setup_track(upgrade_fractions: Array[float], level_count: int) -> void:
	for child in ticks.get_children():
		child.free()
	for level in range(1, level_count):
		_add_tick(float(level) / float(level_count), LEVEL_TICK_COLOR, 8.0)
	for fraction in upgrade_fractions:
		_add_tick(fraction, Color.WHITE, 14.0)


func _add_tick(depth_fraction: float, tint: Color, width: float) -> void:
	var tick: Control = TICK_SCENE.instantiate()
	ticks.add_child(tick)
	tick.modulate = tint
	tick.size.x = width
	# Hard against the bar's left edge, centred on its own height.
	tick.position = Vector2(
		ascent_bar.position.x - width - 2.0,
		_track_y(depth_fraction) - tick.size.y * 0.5)


## Where everybody else is on the climb. Only called in a session; solo, the
## bar is the one climber's own and has no marks to move.
func update_rivals(players: Dictionary, max_depth: float) -> void:
	for peer_id: int in players:
		if peer_id == Game.local_peer_id:
			continue
		var avatar: Node2D = players[peer_id]
		if not is_instance_valid(avatar):
			continue
		var marker: Control = _markers.get(peer_id)
		if marker == null:
			marker = MARKER_SCENE.instantiate()
			rivals.add_child(marker)
			_markers[peer_id] = marker
			var def: CharacterDef = avatar.get(&"character")
			if def != null:
				marker.self_modulate = def.accent
		marker.modulate.a = 0.4 if avatar.get(&"is_downed") == true else 1.0
		marker.position = Vector2(
			ascent_bar.position.x + (ascent_bar.size.x - marker.size.x) * 0.5,
			_track_y(clampf(avatar.global_position.y / max_depth, 0.0, 1.0))
				- marker.size.y * 0.5)
	for peer_id: int in _markers.keys():
		if not players.has(peer_id) or not is_instance_valid(players[peer_id]):
			_markers[peer_id].free()
			_markers.erase(peer_id)


func _track_y(depth_fraction: float) -> float:
	return ascent_bar.position.y + ascent_bar.size.y * depth_fraction


# ── Every frame ─────────────────────────────────────────────────────────────
## Per-frame refresh, driven by World while the run plays.
func update(player: CharacterBody2D, max_depth: float, _delta: float) -> void:
	depth_label.text = "%d" % int(player.global_position.y)
	flight_label.text = "FLIGHT MODE ACTIVE" if player.flying else ""

	var ascent := clampf(1.0 - player.global_position.y / max_depth, 0.0, 1.0)
	ascent_bar.value = ascent * 100.0

	for chip in _ability_chips:
		chip.show_cooldown(player.cooldown_left(chip.effect))
	_update_weapon(player.weapon)
	_update_combo()

	fps_label.visible = Settings.show_fps
	if fps_label.visible:
		fps_label.text = "FPS %d" % Engine.get_frames_per_second()


## The bar under the multiplier drains with the chain's own clock, which lives
## in the ledger. Read, never kept: the HUD has no opinion about when a combo
## ends.
func _update_combo() -> void:
	if not combo_box.visible:
		return
	var mine := Game.local_run()
	combo_bar.value = clampf(mine.combo_time / RunLedger.COMBO_WINDOW, 0.0, 1.0) \
			if mine != null else 0.0


## A carried weapon, if it is the kind that holds charges.
##
## The question asked is "does this thing have a fill and is it armed", never
## "is this Uzi" — a second charged weapon later lights the same meter up with no
## change here. `carried.armed()` is what keeps the gun off the bar until the
## upgrade that grants it has actually been taken.
func _update_weapon(carried: Node) -> void:
	var charged := carried != null and carried.has_method(&"fill") \
		and bool(carried.call(&"armed"))
	rail_gauge.visible = charged
	if not charged:
		rail_gauge.forget()
		return
	# `meter()`, not `fill()`: what can be fired right now plus what is being
	# earned, rather than what the gun holds. See Railgun.meter(). `capacity()` is
	# what a full gun holds — the scale the marks along the top divide up.
	rail_gauge.show_charge(float(carried.call(&"meter")), int(carried.get(&"charges")),
		int(carried.call(&"capacity")))


# ── Spectating ──────────────────────────────────────────────────────────────
## Everything about an avatar goes away; one line along the bottom says what the
## keys do. Called by World when this machine stops having a body to follow.
func enter_spectator() -> void:
	for widget in _avatar_widgets:
		widget.visible = false
	danger_anim.play(&"RESET")
	spectator_bar.visible = true


func exit_spectator() -> void:
	for widget in _avatar_widgets:
		widget.visible = true
	spectator_bar.visible = false


func update_spectator(text: String) -> void:
	spectator_bar.text = text


# ── Score ───────────────────────────────────────────────────────────────────
## Connected to the world's RunLedger, which reports every peer in the room;
## the HUD only ever shows the local player's run.
func on_score_changed(peer_id: int, score: int, combo: int) -> void:
	if peer_id != Game.local_peer_id:
		return
	var text := "%06d" % score
	if score_label.text != text:
		score_label.text = text
		_score_tween = _pop(score_label, _score_tween, 1.12)
	if combo >= 2:
		combo_box.visible = true
		combo_label.text = "x%d" % combo
		var heat := clampf((combo - 2) / 8.0, 0.0, 1.0)
		combo_label.add_theme_color_override(
			"font_color", Color(1.0, lerpf(1.0, 0.45, heat), lerpf(1.0, 0.1, heat)))
		_combo_tween = _pop(combo_label, _combo_tween, 1.35)
	else:
		combo_box.visible = false


## A label jumping for a moment because its number just changed.
func _pop(label: Label, running: Tween, peak: float) -> Tween:
	if running and running.is_valid():
		running.kill()
	label.scale = Vector2(peak, peak)
	var tween := create_tween()
	tween.tween_property(label, "scale", Vector2.ONE, 0.2)\
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return tween
