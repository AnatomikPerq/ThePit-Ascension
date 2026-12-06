extends Node
## The updater against a real HTTP server, on a loopback socket.
##
## `test/update_test.gd` pins the judgement: what counts as a manifest, a
## signature, a staged build. This pins the conversation — that a real
## `HTTPRequest` fetching real bytes off a real socket ends in the right state,
## and above all that every way a download can be WRONG ends in nothing being
## staged. A unit test cannot reach those: a body that is longer than was signed
## for, or that stops arriving half way, only exists on a wire.
##
## The server is in this process (`Shelf`, below): Godot has no HTTP server, the
## one in src/directory speaks JSON, and what is needed here is forty lines that
## can also misbehave on demand.
##
## What it cannot check is the install itself — that an exported game puts the
## downloaded pack in place and comes up as the new build. That needs an
## export, and is tools/update/install_test.sh.

const PORT := 25931
const BASE := "http://127.0.0.1:%d" % PORT
const SCRATCH := "user://update_probe"

var failures: int = 0

var _shelf := Shelf.new()
var _client: UpdateClient
var _key: CryptoKey
var _stranger: CryptoKey
var _pack := PackedByteArray()
var _progress_events: int = 0


## A static file server that can be told to lie.
##
## It never blocks. The client under test is polled on this same thread, so a
## server that waited for its whole answer to be taken would be waiting for a
## reader that cannot run until it returns.
class Shelf:
	extends RefCounted

	## One connection: what has been heard, and what is still owed.
	class Line:
		extends RefCounted
		var peer: StreamPeerTCP
		var heard: String = ""
		var owed := PackedByteArray()
		var sent: int = 0
		var answering: bool = false
		## Stop after `owed` and keep the socket open, saying nothing more.
		var hold: bool = false

	const SLICE := 65536

	var files: Dictionary[String, PackedByteArray] = {}
	## Send the headers and half of this path's body, then go quiet for ever.
	var stall: String = ""
	var _listener := TCPServer.new()
	var _lines: Array[Line] = []

	func listen(port: int) -> Error:
		return _listener.listen(port, "127.0.0.1")

	func stop() -> void:
		_listener.stop()
		_lines.clear()

	func poll() -> void:
		while _listener.is_connection_available():
			var line := Line.new()
			line.peer = _listener.take_connection()
			_lines.append(line)
		for i in range(_lines.size() - 1, -1, -1):
			if not _serve(_lines[i]):
				_lines.remove_at(i)

	## False when the connection is finished with.
	func _serve(line: Line) -> bool:
		line.peer.poll()
		if line.peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			return false
		if not line.answering:
			var waiting := line.peer.get_available_bytes()
			if waiting > 0:
				line.heard += line.peer.get_utf8_string(waiting)
			if line.heard.contains("\r\n\r\n"):
				_prepare(line, line.heard.get_slice(" ", 1))
			return true
		if line.sent < line.owed.size():
			var result := line.peer.put_partial_data(
				line.owed.slice(line.sent, line.sent + SLICE))
			if result[0] != OK:
				return false
			line.sent += int(result[1])
			return true
		if line.hold:
			return true
		line.peer.disconnect_from_host()
		return false

	func _prepare(line: Line, path: String) -> void:
		line.answering = true
		if not files.has(path):
			line.owed = ("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n"
				+ "Connection: close\r\n\r\n").to_ascii_buffer()
			return
		var body := files[path]
		line.owed = ("HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\n"
			+ "Content-Length: %d\r\nConnection: close\r\n\r\n" % body.size()).to_ascii_buffer()
		if path == stall:
			line.owed.append_array(body.slice(0, body.size() / 2))
			line.hold = true
		else:
			line.owed.append_array(body)


func _ready() -> void:
	_run.call_deferred()


func _process(_delta: float) -> void:
	_shelf.poll()


func _run() -> void:
	var crypto := Crypto.new()
	_key = crypto.generate_rsa(2048)
	_stranger = crypto.generate_rsa(2048)
	_pack = crypto.generate_random_bytes(400000)
	if not _check(_shelf.listen(PORT) == OK, "the probe's server is listening on %d" % PORT):
		_finish()
		return

	await _finds_fetches_and_stages()
	await _finds_it_already_staged()
	await _nothing_newer()
	await _an_older_release_cannot_displace_what_is_waiting()
	await _nothing_published()
	await _a_rolled_back_build_is_not_offered_again()
	await _a_game_that_cannot_install_here()
	await _a_login_page_instead_of_a_signature()
	await _wrong_pack()
	await _longer_than_signed()
	await _stops_arriving()
	await _signed_by_somebody_else()
	await _altered_after_signing()
	await _another_engine()
	await _no_pack_for_this_platform()
	await _pack_somewhere_it_may_not_fetch()
	await _nobody_answering()
	_finish()


# ── The cases ───────────────────────────────────────────────────────────────
func _finds_fetches_and_stages() -> void:
	_fresh_client()
	_publish(200, _key, {})
	await _checked()
	if not _check(_client.state == UpdateClient.State.AVAILABLE,
			"a newer signed build is offered, not fetched unasked (%s)" % _state()):
		return
	_check(_client.manifest.version == "9.0.0", "the offer names the version")
	_client.download()
	await _settled()
	_check(_client.state == UpdateClient.State.STAGED, "it is fetched and staged (%s)" % _state())
	_check(_progress_events > 0, "progress was reported while it arrived")
	var staged := _client.store.staged(_client.channel, true)
	_check(staged != null and staged.build == 200, "what is on disk verifies as build 200")
	_check(not FileAccess.file_exists(_client.store.part_path()), "no half-download is left")


func _finds_it_already_staged() -> void:
	# Deliberately not a fresh store: this is the second visit to the menu.
	var before := _client.store
	_new_client(before)
	await _checked()
	_check(_client.state == UpdateClient.State.STAGED,
		"a second check finds it waiting instead of fetching it again (%s)" % _state())


func _nothing_newer() -> void:
	_fresh_client()
	_client.own_build = 200
	_publish(200, _key, {})
	await _checked()
	_check(_client.state == UpdateClient.State.UP_TO_DATE,
		"the same build is not an update (%s)" % _state())
	_client.own_build = 300
	await _checked()
	_check(_client.state == UpdateClient.State.UP_TO_DATE,
		"an OLDER signed build is not an update — a replayed release cannot downgrade (%s)"
		% _state())


func _an_older_release_cannot_displace_what_is_waiting() -> void:
	# Build 200 is already downloaded. Somebody replays the signed release 150.
	_fresh_client()
	_publish(200, _key, {})
	await _checked()
	_client.download()
	await _settled()
	var waiting := _client.store
	_new_client(waiting)
	_publish(150, _key, {})
	await _checked()
	_check(_client.state == UpdateClient.State.STAGED and _client.manifest.build == 200,
		"a replayed older release does not displace the newer one waiting (%s)" % _state())


func _a_rolled_back_build_is_not_offered_again() -> void:
	_fresh_client()
	_client.store.reject(200)
	_publish(200, _key, {})
	await _checked()
	_check(_client.state == UpdateClient.State.UP_TO_DATE,
		"a build that was rolled back here is not offered again (%s)" % _state())
	_publish(201, _key, {})
	await _checked()
	_check(_client.state == UpdateClient.State.AVAILABLE,
		"… but the next build is (%s)" % _state())


func _a_game_that_cannot_install_here() -> void:
	_fresh_client()
	_client.installable = false
	_publish(200, _key, {})
	await _checked()
	_check(_client.state == UpdateClient.State.MANUAL,
		"a game that cannot replace its own pack is sent to the page (%s)" % _state())


func _a_login_page_instead_of_a_signature() -> void:
	_fresh_client()
	_publish(200, _key, {})
	var page := "<html><body>Sign in to the hotel Wi-Fi</body></html>".to_utf8_buffer()
	_shelf.files["/manifest.json"] = page
	_shelf.files["/manifest.json.sig"] = page
	await _checked()
	_refused(UpdateClient.OFFLINE, "a login page answering for the release")


func _nothing_published() -> void:
	_fresh_client()
	_shelf.files.clear()
	await _checked()
	_check(_client.state == UpdateClient.State.UP_TO_DATE,
		"no release published yet reads as up to date, not as an error (%s)" % _state())


func _wrong_pack() -> void:
	_fresh_client()
	_publish(200, _key, {})
	# Same length, one byte different: only the hash can tell.
	var forged := _pack.duplicate()
	forged[1000] ^= 0xFF
	_shelf.files["/pack.pck"] = forged
	await _checked()
	_client.download()
	await _settled()
	_refused(UpdateClient.BAD_PACK, "a pack that is not the signed one")


func _longer_than_signed() -> void:
	_fresh_client()
	_publish(200, _key, {})
	var padded := _pack.duplicate()
	padded.append_array(Crypto.new().generate_random_bytes(50000))
	_shelf.files["/pack.pck"] = padded
	await _checked()
	_client.download()
	await _settled()
	_refused(UpdateClient.BAD_PACK, "a server sending more than was signed for")


func _stops_arriving() -> void:
	_fresh_client()
	_client.stall_seconds = 1.0
	_publish(200, _key, {})
	_shelf.stall = "/pack.pck"
	await _checked()
	_client.download()
	await _settled()
	_shelf.stall = ""
	_refused(UpdateClient.STALLED, "a download that stops arriving")


func _signed_by_somebody_else() -> void:
	_fresh_client()
	_publish(200, _stranger, {})
	await _checked()
	_refused(UpdateClient.BAD_SIGNATURE, "a release signed with another key")


func _altered_after_signing() -> void:
	_fresh_client()
	_publish(200, _key, {})
	var text := _shelf.files["/manifest.json"].get_string_from_utf8()
	_shelf.files["/manifest.json"] = text.replace("/pack.pck", "/other.pck").to_utf8_buffer()
	await _checked()
	_refused(UpdateClient.BAD_SIGNATURE, "a manifest edited after it was signed")


func _another_engine() -> void:
	_fresh_client()
	_publish(200, _key, {"engine": "10.0.0"})
	await _checked()
	_check(_client.state == UpdateClient.State.MANUAL,
		"a build for another engine is a full download, never a pack (%s)" % _state())
	_check(_client.manifest != null and _client.manifest.page != "",
		"and the player is still told where to get it")


func _no_pack_for_this_platform() -> void:
	_fresh_client()
	_client.platform = "amiga"
	_publish(200, _key, {})
	await _checked()
	_check(_client.state == UpdateClient.State.MANUAL,
		"no pack for this platform is a full download (%s)" % _state())


func _pack_somewhere_it_may_not_fetch() -> void:
	_fresh_client()
	_publish(200, _key, {"pack_url": "http://192.168.0.9/pack.pck"})
	await _checked()
	_check(_client.state == UpdateClient.State.MANUAL,
		"a signed manifest still cannot send the game to a plain-http address (%s)" % _state())


func _nobody_answering() -> void:
	_fresh_client()
	_shelf.stop()
	_client.check_timeout = 3.0
	await _checked()
	_refused(UpdateClient.OFFLINE, "nobody answering at all")


# ── Plumbing ────────────────────────────────────────────────────────────────
## Put a release on the shelf. `changes` may set "engine" or "pack_url".
func _publish(build: int, signer: CryptoKey, changes: Dictionary) -> void:
	var manifest := {
		"format": UpdateManifest.FORMAT,
		"game": String(NetProtocol.GAME_ID),
		"version": "9.0.0",
		"build": build,
		"engine": changes.get("engine", _client.engine),
		"page": "https://example.invalid/release",
		"notes": {"en": "Probe build."},
		"packs": {UpdateManifest.platform(): {
			"url": changes.get("pack_url", BASE + "/pack.pck"),
			"size": _pack.size(),
			"sha256": UpdateVerifier.digest(_pack).hex_encode(),
		}},
	}
	var bytes := JSON.stringify(manifest, "\t").to_utf8_buffer()
	_shelf.files = {
		"/manifest.json": bytes,
		"/manifest.json.sig": UpdateVerifier.signature_to_text(
			UpdateVerifier.sign(bytes, signer)).to_ascii_buffer(),
		"/pack.pck": _pack,
	}


func _fresh_client() -> void:
	_new_client(_empty_store())


## A store in the scratch folder with nothing in it — no download, no notes.
func _empty_store() -> UpdateStore:
	var store := UpdateStore.new()
	store.root = SCRATCH
	store.clear_staged()
	store.confirm()
	store.reject(0)
	return store


func _new_client(store: UpdateStore) -> void:
	if _client != null:
		_client.queue_free()
	var channel := UpdateChannel.new()
	channel.manifest_url = BASE + "/manifest.json"
	channel.public_key = _key.save_to_string(true)
	channel.allow_local_http = true
	_client = UpdateClient.new()
	_client.channel = channel
	_client.store = store
	# An older build on an engine no real release will ever name, so a manifest
	# from the real channel could never be mistaken for one of the probe's.
	_client.own_build = 100
	_client.engine = "9.9.9"
	# A probe has no pack beside it to replace; whether a game does is the
	# installer's question, and it has a case of its own.
	_client.installable = true
	_progress_events = 0
	_client.progressed.connect(func(_got: int, _total: int) -> void: _progress_events += 1)
	add_child(_client)


func _checked() -> void:
	_client.check()
	await _settled()


## Wait for the client to stop being busy. No clock here on purpose: every path
## through the client ends on its own (a check has a timeout, a download a
## stall timer), and the shell's `timeout` is the backstop if one does not.
func _settled() -> void:
	await get_tree().process_frame
	while _client.busy():
		await get_tree().process_frame


func _refused(why: StringName, what: String) -> void:
	_check(_client.state == UpdateClient.State.FAILED and _client.problem == why,
		"%s is refused as %s (%s)" % [what, why, _state()])
	_check(_client.store.staged(_client.channel, false) == null,
		"… and nothing is staged")
	_check(not FileAccess.file_exists(_client.store.part_path()),
		"… and no half-download is left")


func _state() -> String:
	var name: String = UpdateClient.State.keys()[_client.state]
	return name if _client.problem == &"" else "%s/%s" % [name, _client.problem]


func _check(ok: bool, what: String) -> bool:
	print("PROBE %s: %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		failures += 1
	return ok


func _finish() -> void:
	_shelf.stop()
	_empty_store()
	for name in DirAccess.get_files_at(SCRATCH):
		DirAccess.remove_absolute(SCRATCH.path_join(name))
	DirAccess.remove_absolute(SCRATCH)
	print("PROBE done — %d failure(s)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
