class_name UpdateStore
extends RefCounted
## What the updater keeps in the user directory: the downloaded build waiting
## to be installed, and three small notes about how the last install went.
##
##   manifest.json   the signed description, byte for byte as it was downloaded
##   manifest.sig    its signature
##   pack_<n>.pck    the build itself
##   installed.txt   "the pack in the install folder is build n, and it has been
##                   started k times without yet proving it starts"
##   rejected.txt    a build that was rolled back, so it is not offered again
##   note.txt        one word for the menu to say once
##
## Nothing here is trusted because it is on disk. `staged()` verifies the
## signature again, against the key inside THIS build, and checks the pack
## against the manifest again, every time it is asked — so a file truncated by a
## full disk, or put there by something else, is simply not an update. That is
## also why the manifest is kept as the bytes that were signed rather than as
## fields: there is nothing to re-serialise and get subtly different.
##
## What that does and does not buy. The signature defends the NETWORK: nobody
## who can answer for the download address can get a build accepted. It does
## not defend against somebody who can already write this folder as the player
## — they can do anything the player can. The installer narrows even that: it
## verifies the copy it has just made in the install folder, so what ends up
## running is a file that was checked where it now lives (see UpdateInstaller).

const DIR := "user://update"
const MANIFEST := "manifest.json"
const SIGNATURE := "manifest.sig"
const PART := "incoming.part"
const PROBATION := "installed.txt"
const REJECTED := "rejected.txt"
const NOTE := "note.txt"

## Where the files are. A variable so a suite can point it at a scratch folder;
## every path additionally goes through Harness, so a probe never touches a
## player's real update even when it forgets to.
var root: String = DIR


func file(name: String) -> String:
	return Harness.path_for(root.path_join(name))


func part_path() -> String:
	return file(PART)


func pack_path(build: int) -> String:
	return file("pack_%d.pck" % build)


## Make the folder and clear a download that was abandoned half way.
func prepare() -> Error:
	var err := DirAccess.make_dir_recursive_absolute(root)
	if err != OK:
		return err
	_remove(part_path())
	return OK


## Turn a finished, verified download into the staged build.
##
## The manifest is written LAST. Its presence is what says "there is an update
## here", so a crash between any two of these steps leaves a pack nobody points
## at rather than a manifest pointing at half a pack.
func commit(build: int, manifest_bytes: PackedByteArray, signature_bytes: PackedByteArray) -> Error:
	_remove(file(MANIFEST))
	var target := pack_path(build)
	_remove(target)
	var err := DirAccess.rename_absolute(part_path(), target)
	if err != OK:
		return err
	err = _write(file(SIGNATURE), signature_bytes)
	if err != OK:
		return err
	return _write(file(MANIFEST), manifest_bytes)


## The staged build, verified, or null when there is none worth the name.
##
## `deep` hashes the whole pack. The launcher asks for it, because it is about
## to run the thing; a menu asking "is one already waiting" does not need to
## read sixty megabytes to say so.
func staged(channel: UpdateChannel, deep: bool) -> UpdateManifest:
	var manifest := _signed_manifest(channel)
	if manifest == null or not _pack_is_whole(manifest, deep):
		return null
	return manifest


## The manifest on disk, if this build's key says the author wrote it.
func _signed_manifest(channel: UpdateChannel) -> UpdateManifest:
	if channel == null or not channel.configured():
		return null
	var manifest_bytes := _read(file(MANIFEST), UpdateManifest.MAX_BYTES)
	var signature_bytes := _read(file(SIGNATURE), UpdateVerifier.MAX_SIGNATURE_TEXT)
	if not UpdateVerifier.signed_by(manifest_bytes, signature_bytes, channel.key()):
		return null
	var manifest := UpdateManifest.parse(manifest_bytes)
	return manifest if manifest.is_valid() else null


## Is the pack that manifest names really here, and really that file?
func _pack_is_whole(manifest: UpdateManifest, deep: bool) -> bool:
	var pack := manifest.pack_for(UpdateManifest.platform())
	if pack == null:
		return false
	var path := pack_path(manifest.build)
	var on_disk := FileAccess.open(path, FileAccess.READ)
	if on_disk == null or on_disk.get_length() != pack.size:
		return false
	on_disk = null # close it before hashing opens it again
	return not deep or UpdateVerifier.file_sha256(path) == pack.sha256


## Forget the downloaded build. The notes about the last install stay.
func clear_staged() -> void:
	_remove(file(MANIFEST))
	_remove(file(SIGNATURE))
	_remove(part_path())
	prune(0)


## Delete every pack but `keep_build`'s. Failing to delete one is not an error:
## it will be gone the next time this is asked.
func prune(keep_build: int) -> void:
	var keep := pack_path(keep_build).get_file() if keep_build > 0 else ""
	if not DirAccess.dir_exists_absolute(root):
		return
	for name in DirAccess.get_files_at(root):
		if name.begins_with("pack_") and name.ends_with(".pck") and name != keep:
			_remove(root.path_join(name))


# ── Did the last install start? ─────────────────────────────────────────────
## A build that has just been put in place is on probation until it has run for
## a moment. Every start counts against it; a build that keeps being started
## without ever reporting back is one that crashes on the way up, and the
## launcher puts the previous build back (UpdateBoot).
##
## Every write here answers whether it REALLY happened, by reading the file
## back. The count is the only thing that makes a broken build's restarts
## finite, so "the disk was full and the count stayed at zero" must not look
## like "nothing has gone wrong yet".

## The build on probation and how often it has been started: (build, starts),
## or (0, 0) when nothing is.
func probation() -> Vector2i:
	var words := _read(file(PROBATION), 64).get_string_from_utf8().split(" ", false)
	if words.size() != 2 or not words[0].is_valid_int() or not words[1].is_valid_int():
		return Vector2i.ZERO
	return Vector2i(int(words[0]), int(words[1]))


func begin_probation(build: int) -> bool:
	return _note_probation(build, 0)


## Count one more start. False when it could not be written down.
func note_attempt() -> bool:
	var state := probation()
	return state.x > 0 and _note_probation(state.x, state.y + 1)


## The build on probation reached its menu. It is trusted from now on.
func confirm() -> void:
	_remove(file(PROBATION))


func _note_probation(build: int, starts: int) -> bool:
	DirAccess.make_dir_recursive_absolute(root)
	_write(file(PROBATION), ("%d %d" % [build, starts]).to_utf8_buffer())
	return probation() == Vector2i(build, starts)


## A build that was installed, would not start and was rolled back. The menu
## does not offer it again; a later build clears the way by being newer.
func rejected() -> int:
	var text := _read(file(REJECTED), 32).get_string_from_utf8().strip_edges()
	return int(text) if text.is_valid_int() else 0


func reject(build: int) -> void:
	DirAccess.make_dir_recursive_absolute(root)
	_write(file(REJECTED), str(build).to_utf8_buffer())


## One word from the launcher to the menu, across a restart: why a build that
## was waiting or installed is no longer there. Read once.
func leave_note(why: StringName) -> void:
	DirAccess.make_dir_recursive_absolute(root)
	_write(file(NOTE), String(why).to_utf8_buffer())


func take_note() -> StringName:
	var why := _read(file(NOTE), 32).get_string_from_utf8().strip_edges()
	_remove(file(NOTE))
	return StringName(why)


# ── Files ───────────────────────────────────────────────────────────────────
func _read(path: String, limit: int) -> PackedByteArray:
	var source := FileAccess.open(path, FileAccess.READ)
	if source == null or source.get_length() > limit:
		return PackedByteArray()
	return source.get_buffer(source.get_length())


func _write(path: String, bytes: PackedByteArray) -> Error:
	var target := FileAccess.open(path, FileAccess.WRITE)
	if target == null:
		return FileAccess.get_open_error()
	target.store_buffer(bytes)
	return target.get_error()


func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
