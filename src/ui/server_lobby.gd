extends Control
## The screen you are on while connected to a dedicated server and not climbing:
## the room browser, the room you are in, and the chat that runs down the side of
## both.
##
## One scene for two states rather than two scenes, because the chat belongs to
## the connection and not to either half — swapping scenes on joining a room
## would throw away the conversation you joined for. The browser and the room
## panel are simply shown and hidden.

const ROOM_ROW := preload("res://scenes/ui/server/RoomRow.tscn")

@onready var server_label: Label = $UI/Header/ServerLabel
@onready var account_label: Label = $UI/Header/AccountLabel
@onready var browser: VBoxContainer = $UI/Body/Left/Browser
@onready var room_list: VBoxContainer = $UI/Body/Left/Browser/Scroll/RoomList
@onready var empty_label: Label = $UI/Body/Left/Browser/EmptyLabel
@onready var create_panel: VBoxContainer = $UI/Body/Left/Browser/Create
@onready var create_name: LineEdit = $UI/Body/Left/Browser/Create/NameRow/NameEdit
@onready var create_mode: OptionButton = $UI/Body/Left/Browser/Create/NameRow/ModeSelect
@onready var create_seats: SpinBox = $UI/Body/Left/Browser/Create/OptionsRow/Seats
@onready var create_password: LineEdit = $UI/Body/Left/Browser/Create/OptionsRow/PasswordEdit
@onready var create_btn: Button = $UI/Body/Left/Browser/Create/OptionsRow/CreateBtn

@onready var room_panel: VBoxContainer = $UI/Body/Left/RoomPanel
@onready var room_title: Label = $UI/Body/Left/RoomPanel/RoomTitle
@onready var room_members: Label = $UI/Body/Left/RoomPanel/Members
@onready var character_btn: Button = $UI/Body/Left/RoomPanel/Controls/CharacterBtn
@onready var spectator_btn: Button = $UI/Body/Left/RoomPanel/Controls/SpectatorBtn
@onready var start_btn: Button = $UI/Body/Left/RoomPanel/Controls/StartBtn
@onready var leave_btn: Button = $UI/Body/Left/RoomPanel/Controls/LeaveBtn

@onready var chat_log: RichTextLabel = $UI/Body/Right/ChatLog
@onready var chat_input: LineEdit = $UI/Body/Right/ChatInput
@onready var status_label: Label = $UI/StatusLabel
@onready var admin_btn: Button = $UI/Header/AdminBtn
@onready var character_select: CharacterSelect = $CharacterSelect
@onready var admin_panel: CanvasLayer = $AdminPanel


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.03, 0.06))
	Hub.rooms_changed.connect(_on_rooms)
	Hub.room_changed.connect(_on_room)
	Hub.chat_received.connect(_on_chat)
	Hub.notice.connect(_on_notice)
	Hub.kicked.connect(_on_kicked)
	Net.session_closed.connect(_on_closed)

	create_mode.add_item("CO-OP", NetSession.MODE_COOP)
	create_mode.add_item("RACE", NetSession.MODE_RACE)
	create_btn.pressed.connect(_on_create)
	start_btn.pressed.connect(func() -> void: Hub.ask(&"request_start"))
	leave_btn.pressed.connect(func() -> void: Hub.ask(&"request_leave"))
	character_btn.pressed.connect(character_select.open)
	character_select.closed.connect(_on_character_chosen)
	spectator_btn.toggled.connect(_on_spectator)
	chat_input.text_submitted.connect(_on_chat_submitted)
	admin_btn.pressed.connect(admin_panel.open)
	$UI/Header/LeaveServerBtn.pressed.connect(_on_disconnect)

	# The link reports CONNECTED the moment authentication passes, and that is
	# what opens this screen — but the server's welcome, which says who we are
	# and what we may do, is the NEXT packet. Reading Hub once here left the
	# room-creation panel hidden and the header blank for everyone whose welcome
	# lost that race, which on a real network is everyone.
	Hub.welcomed.connect(_on_welcomed)
	_apply_welcome()
	if Hub.motd != "":
		_write("[color=#f5c542]%s[/color]" % Hub.motd)
	_on_rooms(Hub.room_listing)
	_on_room(Hub.current_room)
	UIFocus.give(_home())
	Hub.ask(&"request_rooms")


## Everything this screen shows that comes from the server's welcome. Called
## once on entry and again whenever a welcome arrives.
func _apply_welcome() -> void:
	# Joined rather than formatted: this screen is also built cold by the UI
	# screenshot harness, with no server and no account, and a fixed "%s · %s"
	# leaves a separator with nothing on one side of it.
	# Both labels have auto-translation off — they show a server's and a player's
	# names — so the one word of the game's own in them, the role, is worded here.
	server_label.text = _joined([Hub.server_name, NetProtocol.build_id()])
	account_label.text = _joined([Hub.account_name.to_upper(),
		tr(Hub.role.to_upper()) if Hub.role != "" else ""])
	admin_btn.visible = Hub.may(Permissions.SERVER_ADMIN_PANEL)
	create_panel.visible = Hub.may_create_rooms
	chat_input.editable = Hub.chat_enabled


func _on_welcomed(_payload: Dictionary) -> void:
	_apply_welcome()
	if Hub.motd != "":
		_write("[color=#f5c542]%s[/color]" % Hub.motd)


func _exit_tree() -> void:
	for pair in [[Hub.rooms_changed, _on_rooms], [Hub.room_changed, _on_room],
			[Hub.chat_received, _on_chat], [Hub.notice, _on_notice],
			[Hub.kicked, _on_kicked], [Hub.welcomed, _on_welcomed],
			[Net.session_closed, _on_closed]]:
		if (pair[0] as Signal).is_connected(pair[1]):
			(pair[0] as Signal).disconnect(pair[1])


func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo() or character_select.visible or admin_panel.visible:
		return
	if UIFocus.recover(event, $UI, _home()):
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		if not Hub.current_room.is_empty():
			Hub.ask(&"request_leave")
		else:
			_on_disconnect()
	elif event.is_action_pressed(&"admin_panel") and admin_btn.visible:
		get_viewport().set_input_as_handled()
		admin_panel.open()


# ── The browser ─────────────────────────────────────────────────────────────
func _on_rooms(listing: Array) -> void:
	# The listing is pushed whenever any room changes, which is while somebody is
	# walking down it with a pad. Their place survives the redraw.
	var memo := UIFocus.remember(room_list)
	for child in room_list.get_children():
		child.queue_free()
	empty_label.visible = listing.is_empty()
	for info: Variant in listing:
		var row := ROOM_ROW.instantiate()
		room_list.add_child(row)
		row.show_room(info as Dictionary, _join_room)
	UIFocus.restore(room_list, memo, _home())


func _join_room(room_id: int, locked: bool) -> void:
	var password := ""
	if locked:
		password = create_password.text
		if password == "":
			_say("THAT ROOM HAS A PASSWORD — TYPE IT IN THE FIELD BELOW AND TRY AGAIN")
			return
	Audio.play(&"ui_click")
	Hub.ask(&"request_join", [room_id, password, String(_wanted_character())])


func _on_create() -> void:
	var room_name := create_name.text.strip_edges()
	if room_name == "":
		_say("GIVE THE ROOM A NAME")
		return
	Audio.play(&"ui_confirm")
	Hub.ask(&"request_create", [room_name, create_mode.get_selected_id(),
		int(create_seats.value), create_password.text, String(_wanted_character())])


## Where the keyboard starts on this screen, and where it goes when the half it
## was on is hidden: in a room, START (or the climber, once it is running); in
## the browser, the first room, or the name of a new one, or the way out.
func _home() -> Control:
	if room_panel.visible:
		return character_btn if start_btn.disabled else start_btn
	for row in room_list.get_children():
		if not row.is_queued_for_deletion() and row.has_node(^"JoinBtn"):
			return row.get_node(^"JoinBtn")
	if create_panel.visible:
		return create_name
	return $UI/Header/LeaveServerBtn


func _focus_home_if_lost() -> void:
	var held := UIFocus.owner_of(self)
	if held == null or not held.is_visible_in_tree():
		UIFocus.give(_home(), $UI)


# ── The room ────────────────────────────────────────────────────────────────
func _on_room(detail: Dictionary) -> void:
	var inside := not detail.is_empty()
	browser.visible = not inside
	room_panel.visible = inside
	# Walking into a room hides the browser the focus was on, and leaving hides
	# the room. Deferred, because what the room half offers first depends on the
	# state filled in below.
	_focus_home_if_lost.call_deferred()
	if not inside:
		return
	room_title.text = "%s  ·  %s  ·  %s" % [
		str(detail.get("name", "")).to_upper(),
		tr(Room.mode_name(int(detail.get("mode", 0)))),
		tr(Room.state_name(int(detail.get("state", 0))))]
	var lines: Array[String] = []
	for member: Variant in detail.get("members", []):
		var entry: Dictionary = member
		var pick := str(entry.get("character", ""))
		var def := Game.roster.by_id(StringName(pick))
		lines.append("%s  —  %s" % [str(entry.get("name", "?")).to_upper(),
			tr(def.display_name.to_upper()) if def != null else tr("SPECTATOR")])
	room_members.text = "\n".join(lines)
	start_btn.disabled = int(detail.get("state", 0)) == Room.State.RUNNING
	_refresh_character_buttons()


func _wanted_character() -> StringName:
	return CharacterRoster.SPECTATOR if spectator_btn.button_pressed \
			else Game.selected_character


func _on_character_chosen() -> void:
	if spectator_btn.button_pressed:
		spectator_btn.button_pressed = false # emits toggled, which announces
	else:
		_announce_character()
	_refresh_character_buttons()


func _on_spectator(_on: bool) -> void:
	_announce_character()
	_refresh_character_buttons()


func _announce_character() -> void:
	if not Hub.current_room.is_empty():
		Hub.ask(&"request_character", [String(_wanted_character())])


func _refresh_character_buttons() -> void:
	var watching := spectator_btn.button_pressed
	spectator_btn.text = "SPECTATOR: ON" if watching else "SPECTATOR: OFF"
	character_btn.text = tr("CHARACTER: %s") % tr(Game.character_def().display_name.to_upper())
	character_btn.disabled = watching


# ── Chat ────────────────────────────────────────────────────────────────────
func _on_chat_submitted(text: String) -> void:
	var line := text.strip_edges()
	chat_input.clear()
	if line == "":
		return
	# A line starting with `/` is a command, exactly as it is on the console —
	# so a moderator does not have to open the panel to kick somebody.
	if line.begins_with("/"):
		Hub.ask(&"run_command", [line.substr(1)])
		return
	Hub.ask(&"send_chat", [line])


func _on_chat(entry: Dictionary) -> void:
	var scope := str(entry.get("scope", "room"))
	var from := str(entry.get("from", "?"))
	var text := str(entry.get("text", ""))
	# The server's own lines carry a code and are worded here, in this player's
	# language; what a person typed is shown as they typed it.
	if scope == ChatService.SCOPE_SYSTEM and entry.has("code"):
		text = NetText.words(entry)
	text = text.replace("[", "[lb]")
	match scope:
		ChatService.SCOPE_SYSTEM:
			_write("[color=#8fb7d6]· %s[/color]" % text)
		ChatService.SCOPE_SERVER:
			_write("[color=#f5c542]%s: %s[/color]" % [from.to_upper(), text])
		_:
			_write("[color=#c8c0b8]%s:[/color] %s" % [from, text])


func _write(bbcode: String) -> void:
	chat_log.append_text("%s\n" % bbcode)


# ── Everything else the server says ─────────────────────────────────────────
func _on_notice(text: String) -> void:
	_say(text)
	_write("[color=#f5c542]· %s[/color]" % text)


## Kicked, dropped, or leaving on purpose: all three land back in the browser
## rather than on the main menu. Whatever went wrong, the next thing the player
## wants is a list of somewhere else to go.
func _on_kicked(reason: String) -> void:
	Net.leave()
	Router.to_multiplayer()
	print_rich("[color=red]%s[/color]" % reason)


func _on_closed(reason: String) -> void:
	_say(reason)
	Router.to_multiplayer()


func _on_disconnect() -> void:
	Net.leave()
	Router.to_multiplayer()


func _say(text: String) -> void:
	status_label.text = text
	status_label.visible = text != ""


## The non-empty parts, separated. A header that reads "· proto 1" because the
## thing before the separator was blank is the sort of detail nobody reports and
## everybody notices.
func _joined(parts: Array[String]) -> String:
	var kept: Array[String] = []
	for part in parts:
		if part.strip_edges() != "":
			kept.append(part)
	return "  ·  ".join(kept)
