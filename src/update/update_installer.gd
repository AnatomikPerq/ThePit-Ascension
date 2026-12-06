class_name UpdateInstaller
extends RefCounted
## Puts a downloaded build where the engine loads the game from, and puts the
## previous one back.
##
## The game ships as a program and a pack beside it — `ThePitAscension.exe` and
## `ThePitAscension.pck`. The engine loads the pack with the program's name,
## from the program's folder, and there is no way to tell a release build to
## load a different one: official release templates are compiled without
## `--main-pack` (`disable_path_overrides`). The first design here kept the
## installed game untouched and started it again pointed at a pack in the user
## directory; it passed every test that did not involve an exported build and
## failed the one that did. So an update is installed the plain way: the pack
## beside the program is replaced.
##
## What makes that safe to do from inside the game is WHEN. `UpdateBoot` calls
## this from the first autoload's `_init`, before any other script, scene or
## sound has been asked for, and then starts the program again and leaves. The
## engine opens the pack per resource and closes it again, so at that moment
## nothing holds it — and the process whose pack was just pulled out from under
## it loads nothing more.
##
## The previous pack is kept beside the new one as `.old` until the new build
## has shown that it starts, so going back is one rename.

const NEW_SUFFIX := ".new"
const OLD_SUFFIX := ".old"
const BAD_SUFFIX := ".bad"

## The pack this game was loaded from, as a path the OS understands. Empty when
## the build has none beside it (a checkout, or an export with the pack inside
## the program) — such a build cannot update itself and is told so. A variable
## so a suite can aim it at a scratch file.
var target: String = installed_pack()


static func installed_pack() -> String:
	var path := OS.get_executable_path().get_basename() + ".pck"
	return path if FileAccess.file_exists(path) else ""


## Can a build be installed here at all? Needs a pack to replace and a folder
## that takes a write — a game unpacked somewhere protected has the first and
## not the second, and is sent to the download page instead of failing later.
func possible() -> bool:
	if target == "":
		return false
	var probe := target + ".write-test"
	var file := FileAccess.open(probe, FileAccess.WRITE)
	if file == null:
		return false
	file = null
	DirAccess.remove_absolute(probe)
	return true


## Replace the installed pack with `source`, which must hash to `sha256`.
##
## The copy is verified AFTER it is made, in the folder it will run from. The
## source sits in the user directory, where being verified a moment ago proves
## nothing about now; the copy sits beside the program, and anybody who can
## change files there could have changed the program.
func install(source: String, sha256: String) -> Error:
	if target == "":
		return ERR_UNAVAILABLE
	var incoming := target + NEW_SUFFIX
	_remove(incoming)
	var err := DirAccess.copy_absolute(ProjectSettings.globalize_path(source), incoming)
	if err == OK and UpdateVerifier.file_sha256(incoming) != sha256:
		err = ERR_FILE_CORRUPT
	if err == OK:
		_remove(target + OLD_SUFFIX)
		err = DirAccess.rename_absolute(target, target + OLD_SUFFIX)
	if err != OK:
		_remove(incoming)
		return err
	err = DirAccess.rename_absolute(incoming, target)
	if err != OK:
		# Half way is the one place not to stop: put the old pack back, so the
		# program still has something to load.
		DirAccess.rename_absolute(target + OLD_SUFFIX, target)
		_remove(incoming)
	return err


func can_roll_back() -> bool:
	return target != "" and FileAccess.file_exists(target + OLD_SUFFIX)


## Put the previous pack back in place of the one that is there.
func roll_back() -> Error:
	if not can_roll_back():
		return ERR_DOES_NOT_EXIST
	_remove(target + BAD_SUFFIX)
	var err := DirAccess.rename_absolute(target, target + BAD_SUFFIX)
	if err != OK:
		return err
	err = DirAccess.rename_absolute(target + OLD_SUFFIX, target)
	if err != OK:
		DirAccess.rename_absolute(target + BAD_SUFFIX, target)
		return err
	_remove(target + BAD_SUFFIX)
	return OK


## The new build has shown it starts: the way back is no longer needed.
func forget_previous() -> void:
	if target != "":
		_remove(target + OLD_SUFFIX)


func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
