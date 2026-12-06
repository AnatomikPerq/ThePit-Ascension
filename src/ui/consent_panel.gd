class_name ConsentPanel
extends MenuPanel
## The one time the game asks whether it may send a report of each finished run.
##
## What it says is written from RunReport, field by field, and has to stay true
## of it: a category of thing the report carries and this panel does not name is
## a report the player did not agree to. Change one, read the other.
##
## The two answers weigh the same — same size, same style — and the focus opens
## on the one that declines, so a player mashing accept through a menu they did
## not read has sent nothing. Leaving any other way (back, escape, the pad's B)
## is a NO and is written down: an answer nobody gave is not consent, and a
## question that comes back every launch until it gets the answer it wants is
## not a question. The settings row is where a change of mind goes.

@onready var yes_btn: Button = $Frame/Box/Buttons/YesBtn
@onready var no_btn: Button = $Frame/Box/Buttons/NoBtn


func _ready() -> void:
	yes_btn.pressed.connect(_answer.bind(RunTelemetry.YES))
	no_btn.pressed.connect(_answer.bind(RunTelemetry.NO))


## Whether the main menu should put the question up now. Every fact it depends on
## is an argument, so a suite can ask about a released build without being one.
## The main menu is the only caller, and it is never under a run — which is the
## whole of "not during a run".
static func should_ask(available: bool, answer: String, other_panel_open: bool) -> bool:
	return available and answer == RunTelemetry.UNASKED and not other_panel_open


## Closing without choosing is choosing no. Recorded before the panel goes, so
## whoever listens for `closed` already sees an answer.
func close() -> void:
	if visible and Settings.share_runs == RunTelemetry.UNASKED:
		Settings.share_runs = RunTelemetry.NO
	super.close()


func _answer(value: String) -> void:
	Audio.play(&"ui_click")
	Settings.share_runs = value
	close()
