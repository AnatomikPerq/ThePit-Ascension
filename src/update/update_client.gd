class_name UpdateClient
extends Node
## Asks whether there is a newer build, and fetches it when told to.
##
## It does three things and decides nothing about when: `check()`, `download()`,
## `restart()`. Whoever owns the screen calls them — the main menu's chip, the
## "your build is older than this server" line — so a download never starts
## because a check found something. The player is asked.
##
## The order inside `check()` is the part that matters, and it is: fetch the
## manifest, fetch its signature, VERIFY, and only then parse. Nothing that
## came off the network is interpreted before the key shipped inside this build
## has vouched for it. The pack is then held to the size and SHA-256 that the
## signed manifest names, and it is only moved into place once it matches.
##
## It never runs on its own in a checkout, a test or a probe —
## `wanted_here()` is what a screen asks first. That is how "single-player
## never opens a socket" stays true where it is tested: the solo GAME opens
## none, and the one request the menu of a released build makes can be switched
## off in settings.

signal changed(state: State)
## Bytes received and bytes expected, while a download is running.
signal progressed(received: int, total: int)

enum State {
	IDLE,
	CHECKING,
	UP_TO_DATE,   ## Nothing newer is published.
	AVAILABLE,    ## A newer build this game can fetch and run. Ask the player.
	MANUAL,       ## A newer build exists but needs the full download: a new
	              ## engine, or a game that cannot replace its own pack here.
	DOWNLOADING,
	VERIFYING,
	STAGED,       ## Downloaded and verified. The next start installs it.
	FAILED,       ## See `problem`.
}

## Why a FAILED happened. A screen turns these into words.
const OFFLINE := &"offline"            ## no answer, or not the answer
const BAD_SIGNATURE := &"bad_signature" ## not signed by this build's key
const BAD_MANIFEST := &"bad_manifest"   ## signed, and still not a manifest
const BAD_PACK := &"bad_pack"           ## not the file the manifest promised
const STALLED := &"stalled"             ## the download stopped arriving
const DISK := &"disk"                   ## could not write it down
const NOT_CONFIGURED := &"not_configured"

var channel: UpdateChannel = UpdateBoot.channel()
var store := UpdateStore.new()
var state: State = State.IDLE
## The newest published build, once a check has got that far.
var manifest: UpdateManifest
var problem: StringName = &""

## What "newer" and "runnable" are measured against. Variables so a probe can
## pretend to be an older build on another engine without being one.
var own_build: int = BuildInfo.build()
var engine: String = UpdateManifest.running_engine()
var platform: String = UpdateManifest.platform()
## Can a downloaded build be put in place here? A game with no pack beside it,
## or in a folder it may not write, is sent to the download page rather than
## left holding a build it can never install.
var installable: bool = UpdateInstaller.new().possible()

## Seconds a check may take, and seconds a download may go without a byte.
var check_timeout: float = 10.0
var stall_seconds: float = 30.0

var _fetch: HTTPRequest
var _download: HTTPRequest
var _stall: Timer
var _fetching: StringName = &""
var _manifest_bytes := PackedByteArray()
var _signature_bytes := PackedByteArray()
var _received: int = 0


## Should a screen check for updates here at all, unasked?
##
## The two arguments are facts about the build, and exist so a test can say
## "even a released build with a channel" and still be told no — a suite is a
## checkout with no channel, so without them it would pass for three reasons at
## once and prove none.
static func wanted_here(released: bool = is_released(), channelled: bool = has_channel()) -> bool:
	if Harness.running() or ServerBoot.wanted() or ServerBoot.directory_wanted():
		return false
	# A game with no display has no player to offer anything to — it is the
	# release script reading an artifact's log, and that must not depend on
	# whether the internet is there.
	if DisplayServer.get_name() == "headless":
		return false
	return released and channelled


static func is_released() -> bool:
	return OS.has_feature("template") and BuildInfo.is_release()


static func has_channel() -> bool:
	var shipped := UpdateBoot.channel()
	return shipped != null and shipped.configured()


func _ready() -> void:
	# Built here rather than authored in a scene for the reason DirectoryClient
	# and ServerFinder do it: this is plumbing with no layout, and it has to work
	# from a probe that has no scene to put it in.
	_fetch = HTTPRequest.new()
	_fetch.body_size_limit = UpdateManifest.MAX_BYTES
	_fetch.request_completed.connect(_on_fetched)
	add_child(_fetch)
	_download = HTTPRequest.new()
	# NOT threaded, and that is load-bearing. A threaded HTTPRequest reads in
	# blocking mode, and `cancel_request()` waits for the thread — so against a
	# server that has gone quiet, cancelling the download freezes the game for
	# as long as the server stays quiet. Polled on the main thread a read never
	# waits, and the chunk size is what keeps that from being slow: a megabyte a
	# frame is more than any connection will deliver.
	_download.use_threads = false
	_download.download_chunk_size = 1048576
	_download.request_completed.connect(_on_downloaded)
	add_child(_download)
	_stall = Timer.new()
	_stall.one_shot = true
	_stall.timeout.connect(_on_stalled)
	add_child(_stall)
	set_process(false)


func busy() -> bool:
	return state == State.CHECKING or state == State.DOWNLOADING or state == State.VERIFYING


# ── Asking ──────────────────────────────────────────────────────────────────
func check() -> void:
	if busy():
		return
	manifest = null
	problem = &""
	if channel == null or not channel.configured() or not channel.allows(channel.manifest_url) \
			or not channel.allows(channel.signature_location()) or channel.key() == null:
		_fail(NOT_CONFIGURED)
		return
	_go(State.CHECKING)
	_fetch.timeout = check_timeout
	_ask(&"manifest", channel.manifest_url)


func _ask(what: StringName, url: String) -> void:
	_fetching = what
	if _fetch.request(url) != OK:
		_fail(OFFLINE)


func _on_fetched(result: int, code: int, _headers: PackedStringArray,
		body: PackedByteArray) -> void:
	if state != State.CHECKING:
		return
	# Nothing published yet is not a failure. A fresh fork, or the hour before
	# the first release, answers 404 and that means "you have the newest".
	if result == HTTPRequest.RESULT_SUCCESS and code == 404 and _fetching == &"manifest":
		_go(State.UP_TO_DATE)
		return
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or body.is_empty():
		_fail(OFFLINE)
		return
	if _fetching == &"manifest":
		_manifest_bytes = body
		_ask(&"signature", channel.signature_location())
		return
	_signature_bytes = UpdateVerifier.signature_from_text(body.get_string_from_ascii())
	# A login page on hotel Wi-Fi answers 200 to everything. That is "could not
	# ask", not "somebody forged a release", and saying the second to a player
	# who is merely offline teaches them to ignore the day it is true.
	if _signature_bytes.is_empty():
		_fail(OFFLINE)
		return
	_judge()


## The manifest and its signature are both here. Believe them, or do not.
func _judge() -> void:
	if not UpdateVerifier.signed_by(_manifest_bytes, _signature_bytes, channel.key()):
		_fail(BAD_SIGNATURE)
		return
	var found := UpdateManifest.parse(_manifest_bytes)
	if not found.is_valid():
		push_warning("update: the manifest is signed but unreadable (%s)" % found.problem)
		_fail(BAD_MANIFEST)
		return
	# What is already downloaded counts as much as what is running: a signed
	# OLDER release replayed at a player who has a newer one waiting must not
	# be offered in its place.
	var waiting := store.staged(channel, false)
	if waiting != null and waiting.build > own_build and found.build <= waiting.build:
		manifest = waiting
		_go(State.STAGED)
		return
	# A build that was installed here, would not start and was taken out again
	# is not offered a second time. The next one is.
	if found.build <= own_build or found.build == store.rejected():
		_go(State.UP_TO_DATE)
		return
	manifest = found
	var pack := found.pack_for(platform)
	if found.engine != engine or pack == null or not channel.allows(pack.url) or not installable:
		_go(State.MANUAL)
		return
	_go(State.AVAILABLE)


# ── Fetching ────────────────────────────────────────────────────────────────
func download() -> void:
	if state != State.AVAILABLE:
		return
	var pack := manifest.pack_for(platform)
	if store.prepare() != OK:
		_fail(DISK)
		return
	_download.download_file = store.part_path()
	# The size is the signer's word. A server that keeps sending past it is not
	# sending the file that was signed, and is cut off rather than indulged.
	_download.body_size_limit = pack.size
	_download.timeout = 0.0
	if _download.request(pack.url) != OK:
		_fail(OFFLINE)
		return
	_received = 0
	_stall.start(stall_seconds)
	set_process(true)
	_go(State.DOWNLOADING)


func _process(_delta: float) -> void:
	if state != State.DOWNLOADING:
		return
	var got := _download.get_downloaded_bytes()
	if got == _received:
		return
	_received = got
	_stall.start(stall_seconds)
	progressed.emit(got, manifest.pack_for(platform).size)


func _on_stalled() -> void:
	if state != State.DOWNLOADING:
		return
	_download.cancel_request()
	store.prepare()
	_fail(STALLED)


func _on_downloaded(result: int, code: int, _headers: PackedStringArray,
		_body: PackedByteArray) -> void:
	if state != State.DOWNLOADING:
		return
	_stall.stop()
	set_process(false)
	if result == HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
		store.prepare()
		_fail(BAD_PACK)
		return
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		store.prepare()
		_fail(OFFLINE)
		return
	_go(State.VERIFYING)
	var pack := manifest.pack_for(platform)
	var part := store.part_path()
	var arrived := FileAccess.open(part, FileAccess.READ)
	var whole := arrived != null and arrived.get_length() == pack.size
	arrived = null # close it before it is hashed and moved
	if not whole or UpdateVerifier.file_sha256(part) != pack.sha256:
		store.prepare()
		_fail(BAD_PACK)
		return
	if store.commit(manifest.build, _manifest_bytes, _signature_bytes) != OK:
		_fail(DISK)
		return
	# A short download can finish between two frames; whoever draws the bar
	# still gets to see it full.
	progressed.emit(pack.size, pack.size)
	_go(State.STAGED)


## Give up on whatever is in flight and forget what was found.
func cancel() -> void:
	_fetch.cancel_request()
	_download.cancel_request()
	_stall.stop()
	set_process(false)
	if state == State.DOWNLOADING or state == State.VERIFYING:
		store.prepare()
	_go(State.IDLE)


# ── Applying ────────────────────────────────────────────────────────────────
## Start the game again. On its way up it finds what was staged and installs
## it (see UpdateBoot). False when the program could not be started, in which
## case nothing has changed and the update goes in on the next launch.
func restart() -> bool:
	if state != State.STAGED:
		return false
	if OS.create_process(OS.get_executable_path(), OS.get_cmdline_args()) <= 0:
		return false
	get_tree().quit()
	return true


func _fail(why: StringName) -> void:
	problem = why
	_go(State.FAILED)


func _go(next: State) -> void:
	state = next
	changed.emit(next)
