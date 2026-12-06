class_name RunSummary
extends RefCounted
## What a finished run has to say for itself — the numbers an end screen shows.
##
## World fills one in when a run ends and hands it to the screen. It is a value
## with named fields rather than a preformatted string, because the string was
## the only thing the end screen ever knew: it could not put the score in one
## place and the time in another, could not tell a record from a number, and a
## second screen that wanted the same facts had to parse them back out.
##
## Presentation only. Nothing here is simulation state and nothing replicates:
## every machine builds its own from its own run mirror.

## A line above the numbers when the ending needs explaining — "PLAYER 3 WON THE
## RACE". Empty for an ordinary death or an ordinary win.
var headline: String = ""
## Reached the surface (this machine's climber, or its team in co-op).
var won: bool = false
## This machine joined to watch. There is no run of its own to report, so only
## `time_text` and `headline` mean anything.
var watching: bool = false

var character: StringName = &""
var score: int = 0
var kills: int = 0
var max_combo: int = 0
## Where the climber was when it ended: pixels down, and the same as a fraction
## of the climb done (0 at the floor, 1 at the surface).
var depth: int = 0
var ascent: float = 0.0
var level: int = 1
var level_count: int = 1
var level_title: String = ""
var time_text: String = "0:00"
var world_seed: int = 0

## This run beat the machine's best score.
var new_record: bool = false
var best_score: int = 0
## The highest this climber has ever got, as a fraction of the climb, counting
## this run.
var best_ascent: float = 0.0


## Everything in one block of text, the way the end screen used to be handed it.
## In the current language: the patterns are translated as they are filled.
func as_text() -> String:
	if watching:
		return _with_headline(tr("TIME %s") % time_text)
	var text := tr("SCORE %d\nKILLS %d      MAX COMBO x%d\nDEPTH %d      TIME %s\n") % [
		score, kills, max_combo, depth, time_text,
	]
	text += tr("NEW RECORD!") if new_record else tr("BEST %d") % best_score
	return _with_headline(text)


func _with_headline(body: String) -> String:
	return body if headline == "" else "%s\n\n%s" % [headline, body]
