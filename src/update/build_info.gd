class_name BuildInfo
extends Object
## Which build this is: the name a player reads and the number a machine compares.
##
## Two values, and they are different on purpose. `version()` is for people —
## it goes in the corner of the menu, in a bug report, in the release notes.
## `build()` is for the updater: it only ever goes up, so "is that newer than
## me" is one integer comparison and never a parse of somebody's idea of what
## comes after 1.9.
##
## Both are project settings rather than constants in a script. The release
## script stamps them into the copy of the project it exports from, so the
## number is derived from the commit being shipped and cannot be forgotten;
## a checkout nobody stamped is build 0, which is how the game knows it is
## running out of somebody's working tree and has no business updating itself.
##
## It lives under `src/update`, outside the content fingerprint, for the reason
## `src/ui` does: the version label changing has not changed the pit a server
## is running.

const VERSION_SETTING := "application/config/version"
const BUILD_SETTING := "application/config/build"


## What a player would call this build: "1.1.0". "dev" when nobody set one.
static func version() -> String:
	return str(ProjectSettings.get_setting(VERSION_SETTING, "dev"))


## A number that only goes up between releases. 0 means "not a release".
static func build() -> int:
	return int(ProjectSettings.get_setting(BUILD_SETTING, 0))


## Was this build made by the release script, as opposed to run from a checkout?
static func is_release() -> bool:
	return build() > 0


## One line for a corner of the screen, a log, or the top of a bug report.
static func label() -> String:
	if is_release():
		return "v%s (build %d)" % [version(), build()]
	return "v%s (dev)" % version()
