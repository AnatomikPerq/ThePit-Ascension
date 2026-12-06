class_name RunTelemetry
extends Node
## Telemetry — the autoload that sends a finished run's report, for a player
## who said yes.
##
## Three things have to be true before a byte leaves the machine, and each is
## its own question so each can be tested on its own:
##
##   `available()`   this build could ever report: a released build, with a
##                   directory to report to, that is the game and not a test, a
##                   probe, a server or a build being checked with no display.
##   consent         the player was asked and answered yes
##                   (`Settings.share_runs`). Never assumed, never defaulted:
##                   until somebody answers, nothing is sent.
##   a valid report  `RunReport.check()` — the same reading the server will
##                   give it.
##
## It reports to the server directory the game already knows
## (`DirectoryDef`), on one more path. No new address is baked into the build,
## and a build shipped with the directory switched off — "this game never makes
## an HTTP request the player did not ask for" — reports nothing either.
##
## A report that cannot be delivered is dropped. There is no queue on disk and
## no retry: a pile of unsent reports is exactly the kind of record of a
## person's play that this is built not to keep.

## The path under the directory's address. The directory answers it; see
## PitDirectory.
const PATH := "/v1/runs"
## What `Settings.share_runs` holds. A string and not a bool because "nobody
## has asked yet" is a third state, and it is the one that decides whether the
## question is shown.
const UNASKED := "unasked"
const YES := "yes"
const NO := "no"


## Could this build ever send a report? Says nothing about consent.
##
## The two arguments are facts about the build; they exist so a test can say
## "even a released build with somewhere to report to" and still be told no.
static func available(released: bool = is_released(), reachable: bool = endpoint() != "") -> bool:
	if Harness.running() or ServerBoot.wanted() or ServerBoot.directory_wanted():
		return false
	if DisplayServer.get_name() == "headless":
		return false
	return released and reachable


static func is_released() -> bool:
	return OS.has_feature("template") and BuildInfo.is_release()


## Where a report goes, or "" when there is nowhere: no directory configured,
## the directory switched off, or an address that is not https. A report is
## about a person's play even with every name left out, and it does not travel
## in the clear.
static func endpoint() -> String:
	var directory := DirectoryDef.shipped()
	if not directory.enabled:
		return ""
	var base := DirectoryDef.resolve()
	if not base.begins_with("https://"):
		return ""
	return DirectoryDef.url_for(base, PATH)


# ── Sending ─────────────────────────────────────────────────────────────────
## Long enough for a directory on the far side of the world, short enough that
## a report never outlives the moment it was about.
const TIMEOUT_SECONDS: float = 8.0
## Reports allowed to wait while one is in flight. A run is minutes long, so
## more than this means the network is gone, and a pile of them is the record
## this is built not to keep: the next one is dropped instead.
const MAX_WAITING := 2

## Every report handed to `submit`, sent or not, and the last of them. For
## tests and nothing else — this is how a suite sees that a run reported once
## without there being a network to watch.
var offered: int = 0
var last_offered: RunReport = null

var _http: HTTPRequest = null
var _in_flight: bool = false
var _waiting: Array[PackedByteArray] = []


## The decision, with every input passed in so a test can make it without a
## network, a release build or a settings file. All three, or nothing.
static func would_send(report: RunReport, consent: String, can_report: bool) -> bool:
	return can_report and consent == YES and report != null and report.check() == ""


## What the player answered. Read defensively and at the moment of sending:
## anything that is not exactly YES — missing, unreadable, a value from a newer
## build — is no.
static func consent() -> String:
	var tree := Engine.get_main_loop() as SceneTree
	var settings: Node = tree.root.get_node_or_null(^"/root/Settings") if tree != null else null
	var answer: Variant = settings.get(&"share_runs") if settings != null else null
	return YES if answer is String and answer == YES else NO


## Send a finished run's report, if this build, this player and this report all
## allow it. Returns whether it was handed to the network (or queued behind one
## that was); false means it was dropped, and that is the whole of what happens
## to it.
func submit(report: RunReport) -> bool:
	offered += 1
	last_offered = report
	if not would_send(report, consent(), available()):
		return false
	return _post(report.to_bytes())


func _post(body: PackedByteArray) -> bool:
	if not is_inside_tree():
		return false # the game is closing; the report goes with it
	if _in_flight:
		if _waiting.size() >= MAX_WAITING:
			return false
		_waiting.append(body)
		return true
	if _http == null:
		_make_http()
	var err := _http.request_raw(endpoint(),
		PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST, body)
	if err != OK:
		return false
	_in_flight = true
	return true


## Built when first needed rather than in _ready: most processes that load this
## autoload — servers, probes, every dev run — never send anything, and should
## not carry a node for it. Not threaded, like every HTTPRequest here: a thread
## is a second clock in a game that keeps one (CLAUDE.md §4). It runs while the
## tree is paused, so a report sent as the upgrade menu opens is not held hostage
## by it.
func _make_http() -> void:
	_http = HTTPRequest.new()
	_http.name = "Http"
	_http.timeout = TIMEOUT_SECONDS
	_http.use_threads = false
	_http.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_http)
	_http.request_completed.connect(_on_answer)


## The answer is not the game's business — there is nothing to retry and
## nothing to show. A refusal is logged once, because a refused report is
## almost always this build collecting something the schema does not allow, and
## that is a bug somebody should see.
func _on_answer(result: int, code: int, _headers: PackedStringArray,
		_body: PackedByteArray) -> void:
	_in_flight = false
	if result == HTTPRequest.RESULT_SUCCESS and code >= 400:
		push_warning("Telemetry: the directory refused a run report (HTTP %d)" % code)
	if not _waiting.is_empty():
		_post(_waiting.pop_front())
