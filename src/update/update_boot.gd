class_name UpdateBoot
extends Node
## Boot — the first autoload. Before anything else exists it decides whether
## the build that was just started is the one that should be running, and if a
## newer verified one is waiting, puts it in place and starts again.
##
## An update arrives in two halves on purpose. The MENU downloads a build into
## the user directory and verifies it (UpdateClient) — that half can take as
## long as it likes and can fail without consequence. THIS installs it, at the
## one moment that is safe: the very first line of game code, when nothing has
## been loaded that the swap could pull out from under (UpdateInstaller says
## why it has to be a swap). Then the program is started again and this
## process leaves without loading another byte.
##
## A build that does not start does not stay. The build that was just put in
## place is on probation: each start is counted, and the count is cleared once
## it has run for a moment. A start that finds the count already at its limit
## means the build never got that far — the previous pack is put back, the
## build is remembered as rejected so the menu does not offer it again, and the
## menu says so once. If the count cannot even be written down, the same thing
## happens at once: the count is the only thing that makes a broken build's
## restarts finite, and a build that cannot be counted is not given the chance.
##
## What it cannot do is change the ENGINE. A pack is resources for one engine
## build, so a release that moves to a new Godot is a full download, and the
## manifest says so (`UpdateManifest.engine`).
##
## None of it happens in a checkout, a test, a probe, or a server: `decide`
## says RUN before it looks at anything else.

const CHANNEL_PATH := "res://data/update/channel.tres"
## Starts a newly installed build may fail to report back from.
const MAX_ATTEMPTS := 2
## Frames a newly installed build must live before it counts as having started.
## Every autoload and the first scene are up long before this.
const CONFIRM_FRAMES := 30

enum Action {
	RUN,        ## This build is the one to run.
	INSTALL,    ## A newer verified build is waiting: put it in place, start again.
	DROP,       ## What is waiting, or what the notes say, is no use: forget it, run.
	ROLL_BACK,  ## This build was just installed and does not start: put the old one back.
}


## Everything the decision depends on, gathered once. A plain object so that
## `decide` is a pure function a test can drive through every case without a
## disk, a process or an exported build.
class Facts:
	extends RefCounted
	## An exported build that the release script stamped. A checkout is never
	## replaced by a download: it is somebody's working tree.
	var release_build: bool = false
	var harness: bool = false
	## `--server` or `--directory`. An operator updates those on purpose.
	var console_program: bool = false
	var own_build: int = 0
	## 0 when nothing verified is waiting.
	var staged_build: int = 0
	var staged_engine: String = ""
	var running_engine: String = ""
	## There is a pack beside the program and its folder takes a write.
	var installable: bool = false
	## The build the notes say was just installed, 0 when none is on probation.
	var probation_build: int = 0
	## Starts it has had without reporting back, not counting this one.
	var attempts: int = 0
	## This start was counted. False when the count could not be written.
	var counted: bool = true
	var can_roll_back: bool = false


## True while this process is a newly installed build that has not yet shown it
## starts.
var on_probation: bool = false
## Why a build that was waiting or installed is gone: &"failed" (it would not
## start, or could not be put in place) or &"stale" (the game here is already
## newer, or its engine changed). The menu says the first one once.
var dropped: StringName = &""

var _store := UpdateStore.new()
var _installer := UpdateInstaller.new()


static func decide(facts: Facts) -> Action:
	if not facts.release_build or facts.harness or facts.console_program:
		return Action.RUN
	if facts.probation_build > 0:
		return _decide_on_probation(facts)
	if facts.staged_build <= 0:
		return Action.RUN
	if facts.staged_build <= facts.own_build or facts.staged_engine != facts.running_engine:
		return Action.DROP
	return Action.INSTALL if facts.installable else Action.RUN


static func _decide_on_probation(facts: Facts) -> Action:
	# The notes are about a build that is not the one here: the swap did not
	# take, or somebody unpacked another build over this one. Either way they
	# describe nothing, and acting on them — installing again — is how a
	# restart loop would begin.
	if facts.probation_build != facts.own_build:
		return Action.DROP
	if facts.can_roll_back and (facts.attempts >= MAX_ATTEMPTS or not facts.counted):
		return Action.ROLL_BACK
	return Action.RUN


## The channel this build ships with, or null when there is none.
static func channel() -> UpdateChannel:
	if not ResourceLoader.exists(CHANNEL_PATH):
		return null
	return load(CHANNEL_PATH) as UpdateChannel


func _init() -> void:
	var facts := Facts.new()
	facts.release_build = OS.has_feature("template") and BuildInfo.is_release()
	facts.harness = Harness.running()
	facts.console_program = ServerBoot.wanted() or ServerBoot.directory_wanted()
	if not facts.release_build or facts.harness or facts.console_program:
		return # nothing below is this process's business, and none of it is free
	facts.own_build = BuildInfo.build()
	facts.running_engine = UpdateManifest.running_engine()
	facts.can_roll_back = _installer.can_roll_back()
	var waiting := _look(facts)

	match decide(facts):
		Action.INSTALL:
			_install(waiting)
		Action.ROLL_BACK:
			_roll_back(facts.own_build)
		Action.DROP:
			dropped = &"failed" if facts.probation_build > 0 else &"stale"
			print("update: forgot build %d (%s)" % [
				maxi(facts.probation_build, facts.staged_build), dropped])
			_store.confirm()
			_store.clear_staged()
			_installer.forget_previous()
		_:
			on_probation = facts.probation_build > 0
			dropped = _store.take_note()


## Read the notes and the waiting build into `facts`. Counts this start when
## the build here is the one on probation.
func _look(facts: Facts) -> UpdateManifest:
	var state := _store.probation()
	facts.probation_build = state.x
	facts.attempts = state.y
	if state.x > 0:
		if state.x == facts.own_build and state.y < MAX_ATTEMPTS:
			facts.counted = _store.note_attempt()
		return null
	# Looking means verifying a signature and hashing the whole pack; only a
	# build that is not itself on probation pays for it.
	var waiting := _store.staged(channel(), true)
	if waiting != null:
		facts.staged_build = waiting.build
		facts.staged_engine = waiting.engine
		facts.installable = _installer.possible()
	return waiting


func _ready() -> void:
	if not on_probation:
		return
	# Still here after this many frames: every autoload came up and the first
	# scene is drawing. That is all "it starts" has to mean.
	for i in CONFIRM_FRAMES:
		await get_tree().process_frame
	_store.confirm()
	_store.clear_staged()
	_installer.forget_previous()
	on_probation = false
	# One line in the log of the first run after an update, so a bug report
	# says which build it really was without anybody having to ask.
	print("update: build %d is installed and running" % BuildInfo.build())


func _install(waiting: UpdateManifest) -> void:
	var build := waiting.build
	# The note first, and only if it really was written: once the pack is
	# swapped the note is what guarantees a broken build gets taken out again.
	if not _store.begin_probation(build):
		print("update: build %d not installed — cannot keep notes in the user directory" % build)
		return
	var pack := waiting.pack_for(UpdateManifest.platform())
	var err := _installer.install(_store.pack_path(build), pack.sha256)
	if err != OK:
		print("update: build %d could not be put in place (error %d)" % [build, err])
		_store.confirm()
		return
	print("update: build %d is in place, starting again" % build)
	if not _start_again():
		# The pack on disk is no longer the one this process was loaded from.
		# Running on would be reading one build's resources at another's
		# offsets, so the swap is undone before anything else is loaded.
		_installer.roll_back()
		_store.confirm()


func _roll_back(build: int) -> void:
	if _installer.roll_back() != OK:
		return # nothing to go back to after all: this build runs, for better or worse
	print("update: build %d would not start — the previous build is back" % build)
	_store.reject(build)
	_store.confirm()
	_store.clear_staged()
	_store.leave_note(&"failed")
	_start_again()


## Start the program again and leave at once. False when it could not be
## started, in which case this process is still the one running.
func _start_again() -> bool:
	if OS.create_process(OS.get_executable_path(), OS.get_cmdline_args()) <= 0:
		return false
	# Nothing has been opened yet — no save, no settings, no audio — and letting
	# the other autoloads come up first would put a second window on screen and
	# a second mix in the speakers for a frame.
	if OS.kill(OS.get_process_id()) != OK:
		(Engine.get_main_loop() as SceneTree).quit()
	return true
