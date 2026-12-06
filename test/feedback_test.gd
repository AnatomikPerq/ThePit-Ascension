extends GdUnitTestSuite
## The feedback panel: what a bug report would carry, without sending one.
##
## - The issue link is a GitHub "new issue" URL for the project's repository,
##   with the build label and the system facts in its body, percent-encoded.
## - It stays under the length cap however long the facts are.
## - It never carries anything about the person: not the account name, not the
##   data directory, not where the executable is — checked against the real
##   values of THIS machine, which is the only place they can be checked.
## - The panel instances, opens with the build on it, and closes with `closed`.
##
## Nothing here presses a button that leaves the game. The URL builder is a
## pure function so it can be read rather than opened.

const PANEL: PackedScene = preload("res://scenes/ui/FeedbackPanel.tscn")

var _spawned: Array[Node] = []


func after_test() -> void:
	for node in _spawned:
		if is_instance_valid(node):
			node.free()
	_spawned.clear()


func _fake_facts(length: int = 20) -> Dictionary:
	return {
		"build": "v9.9.9 (build 42)",
		"os": "Testix 7 & co",
		"adapter": "Card ".repeat(length / 5),
		"driver": "drv 1.2/3",
		"renderer": "forward_plus, vulkan",
		"language": "ru (system ru)",
	}


func test_url_points_at_a_new_issue_in_the_repository() -> void:
	var url := FeedbackPanel.issue_url(_fake_facts())
	assert_str(url).starts_with(ProjectLinks.NEW_ISSUE + "?body=")
	assert_str(ProjectLinks.NEW_ISSUE).starts_with(ProjectLinks.REPOSITORY)


func test_url_carries_the_build_and_the_system() -> void:
	var url := FeedbackPanel.issue_url(_fake_facts())
	var body := url.get_slice("?body=", 1).uri_decode()
	assert_str(body).contains("Build: v9.9.9 (build 42)")
	assert_str(body).contains("OS: Testix 7 & co")
	assert_str(body).contains("Driver: drv 1.2/3")
	assert_str(body).contains("Renderer: forward_plus, vulkan")
	assert_str(body).contains("Language: ru (system ru)")


func test_url_is_percent_encoded() -> void:
	var url := FeedbackPanel.issue_url(_fake_facts())
	var query := url.get_slice("?body=", 1)
	# A raw space, newline, ampersand or hash would end or split the parameter.
	for ch in [" ", "\n", "&", "#", "?"]:
		assert_bool(query.contains(ch)).override_failure_message(
				"unencoded %s in the query" % ch.c_escape()).is_false()
	assert_str(query).contains("%0A")


func test_url_stays_under_the_cap_with_absurd_facts() -> void:
	var facts := _fake_facts(5000)
	facts["os"] = "Ж".repeat(3000)
	var url := FeedbackPanel.issue_url(facts)
	assert_int(url.length()).is_less_equal(FeedbackPanel.URL_LIMIT)
	# Cut, not dropped: the build is still the first thing a reader sees.
	assert_str(url.uri_decode()).contains("Build: v9.9.9")


func test_real_report_names_nobody() -> void:
	var facts := FeedbackPanel.system_facts()
	var url := FeedbackPanel.issue_url(facts)
	var decoded := url.uri_decode()
	var text := FeedbackPanel.report_text(facts)
	assert_str(text).contains(BuildInfo.label())
	var forbidden := PackedStringArray([
		OS.get_user_data_dir(),
		OS.get_executable_path(),
		ProjectSettings.globalize_path("user://"),
		FeedbackPanel.log_folder(),
	])
	for name in [OS.get_environment("USERNAME"), OS.get_environment("USER")]:
		# A one- or two-letter login would match inside ordinary words.
		if str(name).length() >= 3:
			forbidden.append(str(name))
	for secret in forbidden:
		if secret == "":
			continue
		for haystack: String in [decoded, text]:
			assert_bool(haystack.containsn(secret)).override_failure_message(
					"the report contains a private string").is_false()


func test_scrub_removes_paths_and_names() -> void:
	var secrets := PackedStringArray(["C:/Users/Somebody", "Somebody"])
	var out := FeedbackPanel.scrub(
			"driver at C:\\Users\\Somebody\\x and somebody else", secrets)
	assert_bool(out.containsn("somebody")).is_false()


func test_log_folder_is_where_godot_writes() -> void:
	var expected := ProjectSettings.globalize_path(str(ProjectSettings.get_setting(
			"debug/file_logging/log_path", "user://logs/godot.log"))).get_base_dir()
	assert_str(FeedbackPanel.log_folder()).is_equal(expected)


func test_panel_opens_and_closes() -> void:
	var panel := PANEL.instantiate() as FeedbackPanel
	add_child(panel)
	_spawned.append(panel)
	assert_bool(panel.visible).is_false()
	panel.open()
	assert_bool(panel.visible).is_true()
	assert_str((panel.get_node("Frame/Box/Build") as Label).text).is_equal(BuildInfo.label())
	var closed := [false]
	panel.closed.connect(func() -> void: closed[0] = true)
	panel.close()
	assert_bool(panel.visible).is_false()
	assert_bool(closed[0]).is_true()


func test_copy_puts_the_report_on_the_clipboard() -> void:
	var panel := PANEL.instantiate() as FeedbackPanel
	add_child(panel)
	_spawned.append(panel)
	panel.open()
	(panel.get_node("Frame/Box/Buttons/CopyBtn") as Button).pressed.emit()
	assert_str((panel.get_node("Frame/Box/Status") as Label).text).is_not_empty()
	# The headless display keeps no clipboard; where one exists, it holds the report.
	if DisplayServer.get_name() != "headless":
		assert_str(DisplayServer.clipboard_get()).contains(BuildInfo.label())
