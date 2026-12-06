class_name FeedbackPanel
extends MenuPanel
## Which build this is, and the three things a player needs to tell somebody it
## broke: a prefilled bug report, the folder the log is in, and the build facts
## on the clipboard.
##
## The report is built by pure static functions — `system_facts()` reads the
## machine once, `issue_url()` and `report_text()` only format what they are
## given — so the suite can check exactly what would be sent without sending it.
## Nothing here opens a browser or a file manager in a harness run (see
## `_launch`): a test that pops a window on the developer's desktop is a test
## nobody runs twice.
##
## What a report carries is what a developer needs to reproduce a rendering or
## platform bug and NOTHING about the person: build, OS, video adapter and
## driver, renderer, language. Never a path — anything under the home directory
## has the account name in it — and never a user, machine or network name.
## `scrub()` takes those out again even if a driver string ever contained one.

## Comfortably under the ~2000 characters the most conservative browsers and
## proxies still truncate at; GitHub itself takes far more.
const URL_LIMIT := 1800
## How long one fact may be before it is cut. Halved until the URL fits.
const FACT_LIMIT := 120
## The order the facts are printed in, and the label each one gets. English on
## purpose: the reader is whoever triages the issue, not the player.
const FACT_LABELS := {
	"build": "Build",
	"os": "OS",
	"adapter": "Video adapter",
	"driver": "Driver",
	"renderer": "Renderer",
	"language": "Language",
}
## Where the issue body starts. Plain questions rather than a form, so a player
## who writes one sentence under the first still sends a useful report.
const BODY_PROMPT := "**What happened?**\n\n\n**What did you expect instead?**\n\n\n" \
		+ "**How can it be made to happen again?**\n\n\n---\n"

@onready var build_label: Label = $Frame/Box/Build
@onready var status_label: Label = $Frame/Box/Status
@onready var report_btn: Button = $Frame/Box/Buttons/ReportBtn
@onready var logs_btn: Button = $Frame/Box/Buttons/LogsBtn
@onready var copy_btn: Button = $Frame/Box/Buttons/CopyBtn
@onready var back_btn: Button = $Frame/Box/BackBtn


func _ready() -> void:
	report_btn.pressed.connect(_on_report)
	logs_btn.pressed.connect(_on_logs)
	copy_btn.pressed.connect(_on_copy)
	back_btn.pressed.connect(_on_back)


func open() -> void:
	build_label.text = BuildInfo.label()
	status_label.text = ""
	super.open()


# ---------------------------------------------------------------- the report

## The machine, read once. Everything else formats what this returns.
static func system_facts() -> Dictionary:
	var driver_info := OS.get_video_adapter_driver_info()
	var adapter := RenderingServer.get_video_adapter_name()
	var vendor := RenderingServer.get_video_adapter_vendor()
	if vendor != "" and not adapter.contains(vendor):
		adapter = "%s (%s)" % [adapter, vendor]
	var renderer := "%s, %s" % [RenderingServer.get_current_rendering_method(),
			RenderingServer.get_current_rendering_driver_name()]
	var api := RenderingServer.get_video_adapter_api_version()
	if api != "":
		renderer += " " + api
	var facts := {
		"build": BuildInfo.label(),
		"os": _os_line(),
		"adapter": adapter,
		"driver": " ".join(driver_info),
		"renderer": renderer,
		"language": "%s (system %s)" % [TranslationServer.get_locale(), OS.get_locale_language()],
	}
	var secrets := private_strings()
	for key: String in facts:
		facts[key] = scrub(str(facts[key]), secrets)
	return facts


## "Windows 11 (build 26100)", "Ubuntu 24.04". The distribution name is what a
## person calls the system; the version alias is the marketing number where the
## platform has one and the plain version where it does not.
static func _os_line() -> String:
	var name := OS.get_distribution_name()
	if name == "":
		name = OS.get_name()
	var version := OS.get_version_alias()
	if version == "":
		version = OS.get_version()
	return ("%s %s" % [name, version]).strip_edges()


## Strings that identify the person or the machine and must never leave it:
## the account name, the home and data directories, the executable's path, the
## machine's name. Short ones are dropped — scrubbing every "a" out of a report
## because somebody's login is one letter would make it unreadable.
static func private_strings() -> PackedStringArray:
	var out := PackedStringArray()
	for value in [
		OS.get_environment("USERNAME"), OS.get_environment("USER"),
		OS.get_environment("LOGNAME"), OS.get_environment("HOME"),
		OS.get_environment("USERPROFILE"), OS.get_environment("COMPUTERNAME"),
		OS.get_environment("HOSTNAME"), OS.get_user_data_dir(),
		OS.get_executable_path(), OS.get_executable_path().get_base_dir(),
	]:
		var s := str(value)
		if s.length() >= 3 and not out.has(s):
			out.append(s)
	return out


## `text` with every occurrence of every secret replaced. Longest first, so a
## home directory goes before the user name inside it.
static func scrub(text: String, secrets: PackedStringArray) -> String:
	var sorted := Array(secrets)
	sorted.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	for secret: String in sorted:
		if secret.length() < 3:
			continue
		text = text.replacen(secret, "-")
		# The same path spelled with the other slash.
		text = text.replacen(secret.replace("/", "\\"), "-")
	return text


## The facts as lines for a person: what COPY BUILD INFO puts on the clipboard
## and what closes the issue body. Each value is cut at `limit` characters.
static func report_text(facts: Dictionary, limit: int = FACT_LIMIT) -> String:
	var lines := PackedStringArray(["The PIT: Ascension"])
	for key: String in FACT_LABELS:
		var value := str(facts.get(key, "")).strip_edges()
		if value == "":
			value = "unknown"
		if value.length() > limit:
			value = value.left(limit - 3) + "..."
		lines.append("%s: %s" % [FACT_LABELS[key], value])
	return "\n".join(lines)


## A GitHub "new issue" link with the body filled in, percent-encoded, and no
## longer than URL_LIMIT. If long facts push it over, they are cut shorter until
## it fits; the questions at the top are never the thing that goes.
static func issue_url(facts: Dictionary) -> String:
	var limit := FACT_LIMIT
	var url := ""
	while true:
		var body := BODY_PROMPT + report_text(facts, limit)
		url = "%s?body=%s" % [ProjectLinks.NEW_ISSUE, body.uri_encode()]
		if url.length() <= URL_LIMIT or limit <= 8:
			break
		limit = maxi(8, limit / 2)
	return url


## The folder Godot writes its log into. `debug/file_logging/log_path` is the
## file; the folder is what a player can find and attach from.
static func log_folder() -> String:
	var path := str(ProjectSettings.get_setting("debug/file_logging/log_path",
			"user://logs/godot.log"))
	return ProjectSettings.globalize_path(path).get_base_dir()


# ---------------------------------------------------------------- the buttons

func _on_report() -> void:
	Audio.play(&"ui_click")
	if _launch(issue_url(system_facts())) == OK:
		status_label.text = tr("OPENED IN YOUR BROWSER")
	else:
		status_label.text = tr("NO BROWSER OPENED. COPY THE BUILD INFO INSTEAD")


func _on_logs() -> void:
	Audio.play(&"ui_click")
	var folder := log_folder()
	DirAccess.make_dir_recursive_absolute(folder)
	if _launch(folder) == OK:
		status_label.text = tr("ATTACH THE NEWEST GODOT.LOG TO YOUR REPORT")
	else:
		status_label.text = tr("COULD NOT OPEN THE LOG FOLDER")


func _on_copy() -> void:
	Audio.play(&"ui_click")
	DisplayServer.clipboard_set(report_text(system_facts()))
	status_label.text = tr("COPIED TO THE CLIPBOARD")


func _on_back() -> void:
	Audio.play(&"ui_click")
	close()


## The one place this panel reaches outside the game. A harness run never does:
## it reports success and opens nothing.
static func _launch(target: String) -> Error:
	if Harness.running():
		return OK
	return OS.shell_open(target)
