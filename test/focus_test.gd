extends GdUnitTestSuite
## Every menu works without a mouse.
##
## For each surface: it opens with the focus on something visible, every control
## on it can be reached from there with the four directions alone — which is all
## a d-pad has — and closing a panel hands the focus back to whatever opened it.
## Reachability is walked with `find_valid_focus_neighbor`, the same search the
## viewport runs on an arrow key, so a control the walk cannot reach is a
## control a pad cannot reach.
##
## Nothing here opens a socket: the server browser gets a finder that does not
## look for anything, and the screens that talk to a server are built cold.
## The settings file is redirected, because moving a slider saves it.

const SETTINGS_FILE := "user://thepit_focus_test.cfg"
const MAIN_MENU: PackedScene = preload("res://scenes/MainMenu.tscn")
const SETTINGS_PANEL: PackedScene = preload("res://scenes/ui/SettingsPanel.tscn")
const CONTROLS_PANEL: PackedScene = preload("res://scenes/ui/ControlsPanel.tscn")
const PAUSE_OVERLAY: PackedScene = preload("res://scenes/ui/PauseOverlay.tscn")
const UPGRADE_MENU: PackedScene = preload("res://scenes/ui/UpgradeMenu.tscn")
const END_SCREEN: PackedScene = preload("res://scenes/ui/EndScreen.tscn")
const MULTIPLAYER_MENU: PackedScene = preload("res://scenes/ui/MultiplayerMenu.tscn")
const SERVER_CONNECT: PackedScene = preload("res://scenes/ui/ServerConnect.tscn")
const SERVER_LOBBY: PackedScene = preload("res://scenes/ui/ServerLobby.tscn")
const LOBBY: PackedScene = preload("res://scenes/Lobby.tscn")
const ADMIN_PANEL: PackedScene = preload("res://scenes/ui/server/AdminPanel.tscn")
const SIDES: Array[Side] = [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]


## A finder that finds nothing and asks nobody: the browser is exercised with
## rows this suite hands it, and a unit test has no business on the LAN. Built
## from source here rather than as an inner class, which GdUnit's suite scanner
## does not read past.
const QUIET_FINDER := """extends ServerFinder
func _ready() -> void:
	pass
func _exit_tree() -> void:
	pass
func _process(_delta: float) -> void:
	pass
func refresh() -> void:
	pass
"""


var _real_settings_path: String
var _real_selected: StringName
var _real_rights: PackedStringArray
var _spawned: Array[Node] = []


func before() -> void:
	_real_settings_path = Settings.save_path
	_real_selected = Game.selected_character
	_real_rights = Hub.rights


func after() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))
	Settings.save_path = _real_settings_path
	Settings.load_settings()
	Game.selected_character = _real_selected
	Hub.rights = _real_rights


func before_test() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))
	Settings.save_path = SETTINGS_FILE
	Settings.load_settings()


func after_test() -> void:
	for node in _spawned:
		if is_instance_valid(node):
			node.free()
	_spawned.clear()
	Hub.rights = _real_rights
	get_viewport().gui_release_focus()


# ── Helpers ─────────────────────────────────────────────────────────────────
func _add(node: Node) -> Node:
	add_child(node)
	_spawned.append(node)
	return node


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _focus() -> Control:
	return get_viewport().gui_get_focus_owner()


## A named action, pressed and let go — what a pad button or a key bound to it
## sends. Buttons fire on the release.
func _press(action: StringName) -> void:
	for down in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = down
		get_viewport().push_input(event)


## A real key. LineEdit only listens to key events, so Escape and Enter on a text
## field have to arrive as keys.
func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		get_viewport().push_input(event)


func _assert_focus_in(root: Node, what: String) -> Control:
	var held := _focus()
	assert_object(held).override_failure_message("%s: nothing has the focus" % what) \
		.is_not_null()
	if held == null:
		return null
	assert_bool(held.is_visible_in_tree() and (root == held or root.is_ancestor_of(held))) \
		.override_failure_message("%s: the focus is on %s, which is not visibly on it" % [
			what, held.get_path()]).is_true()
	return held


## Every control under `root` a direction can land on.
func _focusables(root: Node) -> Array[Control]:
	var out: Array[Control] = []
	for node in root.find_children("*", "Control", true, false):
		if UIFocus.can_take(node as Control):
			out.append(node as Control)
	return out


## Breadth-first over the four directions from `from`, staying under `root`.
func _reachable(from: Control, root: Node) -> Array[Control]:
	var seen: Array[Control] = [from]
	var queue: Array[Control] = [from]
	while not queue.is_empty():
		var at: Control = queue.pop_front()
		for side in SIDES:
			var next := at.find_valid_focus_neighbor(side)
			if next != null and root.is_ancestor_of(next) and not seen.has(next):
				seen.append(next)
				queue.append(next)
	return seen


func _assert_all_reachable(root: Node, what: String) -> void:
	var from := _focus()
	if from == null:
		fail("%s: no focus to walk from" % what)
		return
	var reached := _reachable(from, root)
	var missed: Array[String] = []
	for control in _focusables(root):
		if not reached.has(control):
			missed.append(str(root.get_path_to(control)))
	assert_array(missed).override_failure_message(
		"%s: a pad cannot reach %s from %s" % [what, ", ".join(missed),
			root.get_path_to(from)]).is_empty()


# ── The main menu and its panels ────────────────────────────────────────────
func test_main_menu_opens_on_start_and_reaches_everything() -> void:
	var menu: Control = _add(MAIN_MENU.instantiate())
	await _frames(3)
	var held := _assert_focus_in(menu.get_node(^"UI"), "main menu")
	assert_str(str(held.name)).is_equal("StartBtn")
	_assert_all_reachable(menu.get_node(^"UI"), "main menu")


func test_a_main_menu_panel_hands_the_focus_back_to_its_button() -> void:
	var menu: Control = _add(MAIN_MENU.instantiate())
	await _frames(3)
	for pair in [["SettingsBtn", "SettingsPanel"], ["ControlsBtn", "ControlsPanel"]]:
		var opener: Button = menu.get_node("UI/%s" % pair[0])
		var panel: MenuPanel = menu.get_node(pair[1])
		opener.grab_focus()
		_press(&"ui_accept")
		await _frames(2)
		assert_bool(panel.visible).override_failure_message(
			"accept on %s did not open the panel" % pair[0]).is_true()
		_assert_focus_in(panel, pair[1])
		_assert_all_reachable(panel, pair[1])
		# Escape is both ui_cancel and pause; it closes the panel and nothing more.
		_key(KEY_ESCAPE)
		await _frames(2)
		assert_bool(panel.visible).is_false()
		assert_object(_focus()).override_failure_message(
			"closing %s did not hand the focus back to %s" % [pair[1], pair[0]]) \
			.is_same(opener)


func test_character_select_is_driven_by_the_focus() -> void:
	var menu: Control = _add(MAIN_MENU.instantiate())
	await _frames(3)
	var opener: Button = menu.get_node(^"UI/CharacterBtn")
	var select: CharacterSelect = menu.get_node(^"CharacterSelect")
	var before_pick := Game.selected_character
	opener.grab_focus()
	_press(&"ui_accept")
	await _frames(2)
	assert_bool(select.visible).is_true()
	var held := _assert_focus_in(select, "character select")
	assert_object(held).override_failure_message(
		"character select did not open on the climber already picked") \
		.is_same(select._stands[select._index])
	assert_object((held as CharacterStand).def.id).is_equal(before_pick)
	_assert_all_reachable(select, "character select")
	# Right moves the focus AND the pick, wrapping off the end of the row.
	var from_index := select._index
	_press(&"ui_right")
	await _frames(1)
	var expect := posmod(from_index + 1, select._stands.size())
	assert_int(select._index).is_equal(expect)
	assert_object(_focus()).is_same(select._stands[expect])
	# Backing out keeps the old pick and gives the button its focus back.
	_key(KEY_ESCAPE)
	await _frames(2)
	assert_bool(select.visible).is_false()
	assert_object(Game.selected_character).is_equal(before_pick)
	assert_object(_focus()).is_same(opener)


func test_settings_sliders_move_and_toggles_flip_from_the_keyboard() -> void:
	var panel: SettingsPanel = _add(SETTINGS_PANEL.instantiate())
	await _frames(2)
	panel.open()
	await _frames(2)
	var row: OptionRow = panel.get_node(^"Frame/Box/Rows/Master")
	assert_object(_focus()).is_same(row.slider)
	assert_str(str(row.title_label.theme_type_variation)).override_failure_message(
		"a focused slider row does not light its title").is_equal("FocusTitle")
	var was := row.slider.value
	row.slider.value = 0.5
	_press(&"ui_left")
	assert_float(row.slider.value).is_less(0.5)
	row.slider.value = was
	var toggle_row: OptionRow = panel.get_node(^"Frame/Box/Rows/Fps")
	toggle_row.toggle.grab_focus()
	assert_str(str(row.title_label.theme_type_variation)).is_equal("")
	var on := toggle_row.toggle.button_pressed
	_press(&"ui_accept")
	assert_bool(toggle_row.toggle.button_pressed).is_equal(not on)
	_press(&"ui_accept")
	assert_bool(toggle_row.toggle.button_pressed).is_equal(on)


func test_an_open_panel_keeps_the_focus_inside_it() -> void:
	var menu: Control = _add(MAIN_MENU.instantiate())
	await _frames(3)
	var panel: MenuPanel = menu.get_node(^"ControlsPanel")
	menu.get_node(^"UI/ControlsBtn").grab_focus()
	panel.open()
	await _frames(1)
	# Navigation searches the whole screen by geometry; the menu behind the dim
	# is switched off for focus while the panel is up, and back on after.
	var start: Button = menu.get_node(^"UI/StartBtn")
	assert_bool(UIFocus.can_take(start)).override_failure_message(
		"the main menu can still be walked onto from under an open panel").is_false()
	_assert_focus_in(panel, "controls panel")
	panel.close()
	assert_bool(UIFocus.can_take(start)).is_true()


func test_focus_lost_to_a_click_comes_back_on_a_direction() -> void:
	var menu: Control = _add(MAIN_MENU.instantiate())
	await _frames(3)
	get_viewport().gui_release_focus()
	_press(&"ui_down")
	await _frames(1)
	_assert_focus_in(menu.get_node(^"UI"), "main menu after the focus was lost")


# ── In a run ────────────────────────────────────────────────────────────────
func test_pause_overlay_focuses_resume_and_backs_out_to_the_run() -> void:
	var overlay: PauseOverlay = _add(PAUSE_OVERLAY.instantiate())
	overlay.visible = false
	await _frames(2)
	overlay.visible = true
	await _frames(2)
	assert_object(_focus()).is_same(overlay.resume_btn)
	_assert_all_reachable(overlay.get_node(^"VBox/Buttons"), "pause overlay")
	# A panel opened from the overlay gives the focus back to its own button.
	overlay.settings_btn.grab_focus()
	_press(&"ui_accept")
	await _frames(2)
	_assert_focus_in(overlay.settings_panel, "settings over the pause")
	_key(KEY_ESCAPE)
	await _frames(2)
	assert_object(_focus()).is_same(overlay.settings_btn)
	# A pad's back button on the overlay itself resumes.
	var resumed := [false]
	overlay.resume_pressed.connect(func() -> void: resumed[0] = true)
	_press(&"ui_cancel")
	assert_bool(resumed[0]).override_failure_message(
		"ui_cancel on the pause overlay did not resume").is_true()


func _some_upgrades() -> Array[UpgradeDef]:
	var out: Array[UpgradeDef] = []
	for character in Game.roster.characters:
		for upgrade in character.upgrades:
			if upgrade != null and out.size() < 4:
				out.append(upgrade)
	return out


func test_upgrade_cards_are_chosen_by_focus_and_accept() -> void:
	var menu: UpgradeMenu = _add(UPGRADE_MENU.instantiate())
	await _frames(1)
	var chosen: Array[int] = []
	menu.chosen.connect(func(i: int) -> void: chosen.append(i))
	menu.open(_some_upgrades())
	await _frames(1)
	assert_object(_focus()).override_failure_message("the menu opened with no card lit") \
		.is_same(menu.row.get_child(0))
	_assert_all_reachable(menu.row, "upgrade menu")
	# Accept the instant the menu opens is a jump that was already on its way.
	_press(&"ui_accept")
	assert_array(chosen).is_empty()
	await _frames(UpgradeMenu.ARM_FRAMES + 1)
	_press(&"ui_right")
	assert_object(_focus()).is_same(menu.row.get_child(1))
	# Mid-climb (the tree is running, as in a session) the jump key never chooses.
	_key(KEY_SPACE)
	assert_array(chosen).is_empty()
	_press(&"ui_accept")
	assert_array(chosen).is_equal([1])


func test_the_end_screen_waits_for_a_direction_before_offering_a_button() -> void:
	var screen: EndScreen = _add(END_SCREEN.instantiate())
	await _frames(1)
	screen.show_with("THE END")
	await _frames(2)
	assert_object(_focus()).override_failure_message(
		"the end screen put a button under a thumb that was still jumping").is_null()
	_press(&"ui_down")
	await _frames(1)
	assert_object(_focus()).is_same(screen.restart_btn)
	_assert_all_reachable(screen.get_node(^"Buttons"), "end screen")


# ── Multiplayer ─────────────────────────────────────────────────────────────
func _entry(server_name: String, port: int) -> DirectoryEntry:
	var entry := DirectoryEntry.new()
	entry.name = server_name
	entry.address = "127.0.0.1"
	entry.port = port
	entry.max_players = 8
	return entry


func test_the_server_browser_keeps_its_place_through_a_redraw() -> void:
	var menu: Control = MULTIPLAYER_MENU.instantiate()
	var real_finder := menu.get_node(^"Finder")
	menu.remove_child(real_finder)
	real_finder.free()
	var script := GDScript.new()
	script.source_code = QUIET_FINDER
	script.reload()
	var quiet: Node = script.new()
	quiet.name = "Finder"
	menu.add_child(quiet)
	_add(menu)
	await _frames(2)
	_assert_focus_in(menu, "server browser, empty")
	var list: VBoxContainer = menu.list
	menu._on_entries([_entry("ONE", 1), _entry("TWO", 2), _entry("THREE", 3)])
	await _frames(2)
	_assert_all_reachable(menu.get_node(^"UI"), "server browser")
	# Down the list to the second row's CONNECT, then everything is redrawn.
	var second: Control = list.get_child(1).get_node(^"Row/JoinBtn")
	second.grab_focus()
	assert_str(str(list.get_child(1).theme_type_variation)).override_failure_message(
		"a row with the focus in it does not light up").is_equal("ListRowFocus")
	menu._on_entries([_entry("ONE", 1), _entry("TWO", 2), _entry("THREE", 3)])
	await _frames(2)
	var held := _assert_focus_in(list, "server browser after a redraw")
	if held != null:
		assert_str(str(list.get_path_to(held))).override_failure_message(
			"the redraw moved the focus to %s" % list.get_path_to(held)) \
			.ends_with("Row/JoinBtn")
		assert_int(held.get_parent().get_parent().get_index()).is_equal(1)
	# The list shrinking under the focus lands it on the nearest row left.
	menu._on_entries([_entry("ONE", 1)])
	await _frames(2)
	_assert_focus_in(list, "server browser after it shrank")


func test_server_connect_opens_on_the_form() -> void:
	var screen: Control = _add(SERVER_CONNECT.instantiate())
	await _frames(2)
	_assert_focus_in(screen.get_node(^"UI"), "server connect")
	_assert_all_reachable(screen.get_node(^"UI"), "server connect")
	# A text field is entered by landing on it and left with Escape, which does
	# not also leave the screen.
	var name_edit: LineEdit = screen.name_edit
	name_edit.grab_focus()
	assert_bool(name_edit.is_editing()).is_true()
	_key(KEY_ESCAPE)
	assert_bool(name_edit.is_editing()).is_false()
	assert_object(_focus()).is_same(name_edit)


func test_lan_lobby_opens_on_host_and_reaches_everything() -> void:
	var lobby: Control = _add(LOBBY.instantiate())
	await _frames(2)
	assert_object(_focus()).is_same(lobby.host_btn)
	_assert_all_reachable(lobby.get_node(^"UI"), "LAN lobby")


func test_server_lobby_follows_the_focus_between_its_halves() -> void:
	var screen: Control = _add(SERVER_LOBBY.instantiate())
	await _frames(2)
	_assert_focus_in(screen.get_node(^"UI"), "server lobby")
	var rooms := [
		{"id": 1, "name": "a", "mode": 0, "players": 1, "max_players": 4},
		{"id": 2, "name": "b", "mode": 1, "players": 0, "max_players": 4},
	]
	screen._on_rooms(rooms)
	await _frames(2)
	_assert_all_reachable(screen.get_node(^"UI"), "server lobby browser")
	var list: VBoxContainer = screen.room_list
	list.get_child(1).get_node(^"JoinBtn").grab_focus()
	screen._on_rooms(rooms)
	await _frames(2)
	var held := _assert_focus_in(list, "room list after a redraw")
	if held != null:
		assert_int(held.get_parent().get_index()).is_equal(1)
	# Into a room: the browser the focus was on disappears.
	screen._on_room({"name": "a", "mode": 0, "state": 0, "members": []})
	await _frames(2)
	_assert_focus_in(screen.room_panel, "server lobby, in a room")
	_assert_all_reachable(screen.get_node(^"UI"), "server lobby, in a room")
	screen._on_room({})
	await _frames(2)
	_assert_focus_in(screen.browser, "server lobby, back in the browser")


func test_admin_panel_opens_on_its_tabs_and_gives_the_focus_back() -> void:
	var opener: Button = _add(Button.new())
	opener.text = "ADMIN"
	var panel: CanvasLayer = _add(ADMIN_PANEL.instantiate())
	await _frames(1)
	Hub.rights = PackedStringArray([Permissions.SERVER_ADMIN_PANEL])
	opener.grab_focus()
	panel.open()
	await _frames(2)
	assert_object(_focus()).is_same(panel.tabs.get_tab_bar())
	_assert_all_reachable(panel.get_node(^"Panel"), "admin panel")
	# Right on the tab strip walks the tabs, as on any TabBar.
	_press(&"ui_right")
	assert_int(panel.tabs.current_tab).is_equal(1)
	panel._on_data("players", {"players": [
		{"name": "x", "room": 0}, {"name": "y", "room": 0}]})
	await _frames(2)
	var rows: VBoxContainer = panel.tabs.get_node(^"PLAYERS/Scroll/Rows")
	rows.get_child(1).get_node(^"Actions/B").grab_focus()
	panel._on_data("players", {"players": [
		{"name": "x", "room": 0}, {"name": "y", "room": 0}]})
	await _frames(2)
	var held := _assert_focus_in(rows, "admin rows after the ticker")
	if held != null:
		assert_str(str(held.name)).is_equal("B")
	panel.tabs.get_tab_bar().grab_focus()
	_assert_all_reachable(panel.get_node(^"Panel"), "admin panel with rows")
	_key(KEY_ESCAPE)
	await _frames(1)
	assert_bool(panel.visible).is_false()
	assert_object(_focus()).is_same(opener)
