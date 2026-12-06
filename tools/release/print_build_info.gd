extends SceneTree
## Prints the version and build number a PACK carries, as the game will read them.
##
##   godot --headless --main-pack ThePitAscension-windows-b46.pck -s <abs path>/print_build_info.gd
##
## tools/release.sh runs it on every pack it exports. Stamping project.godot in
## the copy is only half of it; this is the other half — proof that the stamp
## reached the file a player gets, read through the same two settings
## BuildInfo uses. It reads the settings directly rather than through BuildInfo
## so that it works on a pack built before BuildInfo existed.


func _initialize() -> void:
	print("PIT_BUILD_INFO version=%s build=%s" % [
		ProjectSettings.get_setting("application/config/version", ""),
		ProjectSettings.get_setting("application/config/build", 0),
	])
	quit(0)
