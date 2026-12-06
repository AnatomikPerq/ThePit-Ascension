class_name EndScreen
extends ColorRect
## End-of-run screen. One scene serves both outcomes: World.tscn instances it
## twice with the title, colors and background overridden per instance.
##
## What the run came to arrives as a `RunSummary` and is laid out in the card:
## the five numbers, how far up she got against the best she has ever managed,
## whether it is a record, and which pit it was. It used to arrive as one block
## of text, which was everything the screen knew and all it could show.
##
## The two buttons are the only way out that does not need a hotkey. Which of
## them appear depends on the session: a shared run restarts for everyone or
## not at all, and that is the host's call.

signal restart_pressed
signal menu_pressed

const RECORD_COLOR := Color(0.98, 0.8, 0.3)
const PLAIN_COLOR := Color(0.82, 0.76, 0.72)

@onready var headline: Label = $Headline
@onready var card: PanelContainer = $Card
@onready var score_value: Label = $Card/Box/Stats/Score/Text/Value
@onready var kills_value: Label = $Card/Box/Stats/Kills/Text/Value
@onready var chain_value: Label = $Card/Box/Stats/Chain/Text/Value
@onready var time_value: Label = $Card/Box/Stats/Time/Text/Value
@onready var depth_value: Label = $Card/Box/Stats/Depth/Text/Value
@onready var reached: Label = $Card/Box/Reached
@onready var climb_bar: ProgressBar = $Card/Box/Climb/Bar
## A mark on the bar where her best ever is, counting this run.
@onready var best_mark: Control = $Card/Box/Climb/BestMark
@onready var climb_text: Label = $Card/Box/ClimbText
@onready var record: Label = $Card/Box/Record
@onready var seed_label: Label = $Card/Box/Seed
## Plain text in the card's place: a watcher has no run to put in a card.
@onready var stats: Label = $Stats
@onready var restart_btn: Button = $Buttons/RestartBtn
@onready var menu_btn: Button = $Buttons/MenuBtn
@onready var hint: Label = $Hint

## What is on the card, kept so it can be laid out again in another language.
var _summary: RunSummary


func _ready() -> void:
	restart_btn.pressed.connect(restart_pressed.emit)
	menu_btn.pressed.connect(menu_pressed.emit)


## The card is formatted here, so a change of language lays it out again. The
## buttons, the title and the hint are plain English and translate themselves.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready() and visible \
			and _summary != null:
		show_summary(_summary)


## The run is over; this is what it came to.
func show_summary(summary: RunSummary) -> void:
	_summary = summary
	# tr() of a headline World already translated is the headline itself; of a
	# plain English one, it is the translation.
	headline.text = tr(summary.headline)
	headline.visible = summary.headline != ""
	if summary.watching:
		# Somebody who joined to watch has a clock and nothing else.
		card.visible = false
		stats.text = tr("TIME %s") % summary.time_text
		stats.visible = true
	else:
		card.visible = true
		stats.visible = false
		_fill_card(summary)
	_offer_ways_out()


## Plain text and nothing else — the screen as it was before it had a card.
## Kept for whoever has a sentence rather than a run to show.
func show_with(text: String) -> void:
	_summary = null
	headline.visible = false
	card.visible = false
	stats.text = tr(text)
	stats.visible = true
	_offer_ways_out()


func _fill_card(summary: RunSummary) -> void:
	score_value.text = "%d" % summary.score
	kills_value.text = "%d" % summary.kills
	chain_value.text = "x%d" % summary.max_combo
	time_value.text = summary.time_text
	depth_value.text = "%d" % summary.depth

	reached.text = tr("LEVEL %d / %d") % [summary.level, summary.level_count]
	if summary.level_title != "":
		reached.text += "  —  " + tr(summary.level_title)
	climb_bar.value = summary.ascent
	# Anchored rather than positioned: the bar has no size yet the first time
	# this runs, and an anchor is a fraction of whatever it turns out to be.
	var best := clampf(maxf(summary.best_ascent, summary.ascent), 0.0, 1.0)
	best_mark.anchor_left = best
	best_mark.anchor_right = best
	climb_text.text = tr("%d%% OF THE CLIMB      BEST %d%%") % [
		roundi(summary.ascent * 100.0), roundi(best * 100.0)]

	record.text = tr("NEW RECORD!") if summary.new_record \
			else tr("BEST %d") % summary.best_score
	record.add_theme_color_override(&"font_color",
		RECORD_COLOR if summary.new_record else PLAIN_COLOR)
	seed_label.text = tr("SEED %d") % summary.world_seed
	seed_label.visible = summary.world_seed != 0


func _offer_ways_out() -> void:
	# On a dedicated server the button is always offered: whether this player may
	# actually restart the room is `rooms/who_may_restart`, which only the server
	# knows, and it answers with a notice rather than the client guessing.
	var may_restart := not Net.active or Net.is_host() or Hub.on_server()
	restart_btn.visible = may_restart
	restart_btn.text = "RESTART FOR EVERYONE" if Net.active else "RESTART"
	menu_btn.text = _leave_text()
	hint.text = _hint_text(may_restart)
	# No button takes focus, on purpose. Somebody who dies with a thumb still on
	# the jump key would press whatever is focused — and in a session the only
	# button a client has is the one that leaves it. A direction pressed is a
	# deliberate act, and that is what hands the focus over (_unhandled_input).
	for button: Button in [restart_btn, menu_btn]:
		button.release_focus()
	visible = true


func _unhandled_input(event: InputEvent) -> void:
	if visible and not event.is_echo():
		UIFocus.recover(event, $Buttons, restart_btn)


## On a server you leave the ROOM and go back to the browser; the connection and
## the conversation survive it. Anywhere else, leaving is leaving.
func _leave_text() -> String:
	if Hub.on_server():
		return "BACK TO THE ROOMS"
	return "LEAVE SESSION" if Net.active else "MAIN MENU"


func _hint_text(may_restart: bool) -> String:
	if not Net.active:
		return "SPACE — restart      ESC — main menu"
	if Hub.on_server():
		return "R — restart the room      ESC — back to the rooms"
	if may_restart:
		return "R — restart for everyone      ESC — leave session"
	return "ESC — leave session      (only the host can restart)"
