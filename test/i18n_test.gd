extends GdUnitTestSuite
## The game in two languages, and the thing that keeps it in two.
##
## - Every PO file under assets/i18n parses, has no empty translation, and
##   keeps every printf placeholder of its msgid, in the same order — a
##   Russian line that drops a %d is a runtime error the moment it is
##   formatted, and one that swaps two prints the numbers in the wrong places.
## - No msgid is translated two different ways by two files. Several people
##   translate into the same locale; Godot answers with whichever file it asks
##   first, so a disagreement is a coin toss on screen.
## - Real surfaces show Russian under "ru" and the original under "en", and a
##   language change reaches text that code formatted, not only authored text.
## - The language setting saves like any other and never touches the locale
##   under a harness: every other suite reads English back.
## - Every piece of text authored into an offline scene or into the data the
##   offline screens show has a Russian translation, or is marked as not to be
##   translated. That is the test that stops the next new button from shipping
##   in English only.
##
## The locale is put back to English after every case, whatever it did.

const PO_DIR := "res://assets/i18n/"
const SETTINGS_FILE := "user://thepit_settings_i18n_test.cfg"

## The offline screens. The online ones (multiplayer menu, lobbies, server
## screens, chat, admin) are another translator's, with their own file.
const OFFLINE_SCENES: Array[String] = [
	"res://scenes/MainMenu.tscn",
	"res://scenes/ui/CharacterSelect.tscn",
	"res://scenes/ui/CharacterStand.tscn",
	"res://scenes/ui/SettingsPanel.tscn",
	"res://scenes/ui/OptionSlider.tscn",
	"res://scenes/ui/OptionToggle.tscn",
	"res://scenes/ui/OptionChoice.tscn",
	"res://scenes/ui/ControlsPanel.tscn",
	"res://scenes/ui/ControlRow.tscn",
	"res://scenes/ui/KeyCap.tscn",
	"res://scenes/ui/PauseOverlay.tscn",
	"res://scenes/ui/HUD.tscn",
	"res://scenes/ui/LevelBanner.tscn",
	"res://scenes/ui/UpgradeMenu.tscn",
	"res://scenes/ui/UpgradeButton.tscn",
	"res://scenes/ui/EndScreen.tscn",
	"res://scenes/ui/RevivePrompt.tscn",
	"res://scenes/ui/AbilityChip.tscn",
]

## World.tscn overrides the end screens' titles; only those subtrees are read.
const WORLD_SCENE := "res://scenes/World.tscn"
const WORLD_SUBTREES: Array[NodePath] = [
	^"CanvasLayer/GameOverScreen", ^"CanvasLayer/VictoryScreen",
]

## Text that reads the same in every language on purpose: a language's own name
## for itself, on the language row.
const UNTRANSLATABLE: Array[String] = ["ENGLISH", "РУССКИЙ"]

const PAUSE_OVERLAY: PackedScene = preload("res://scenes/ui/PauseOverlay.tscn")
const HUD_SCENE: PackedScene = preload("res://scenes/ui/HUD.tscn")
const END_SCREEN: PackedScene = preload("res://scenes/ui/EndScreen.tscn")
const SETTINGS_PANEL: PackedScene = preload("res://scenes/ui/SettingsPanel.tscn")
const STAND_SCENE: PackedScene = preload("res://scenes/ui/CharacterStand.tscn")

var _spawned: Array[Node] = []
var _real_settings_path: String
var _placeholder := RegEx.create_from_string("%[-+ 0#]*[0-9*]*(?:\\.[0-9*]+)?[a-zA-Z%]")


func before() -> void:
	_real_settings_path = Settings.save_path


func after() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))
	Settings.save_path = _real_settings_path
	Settings.load_settings()
	TranslationServer.set_locale("en")


func before_test() -> void:
	TranslationServer.set_locale("en")


func after_test() -> void:
	for node in _spawned:
		if is_instance_valid(node):
			node.free()
	_spawned.clear()
	TranslationServer.set_locale("en")


func _add(node: Node) -> Node:
	add_child(node)
	_spawned.append(node)
	return node


# ── The files ───────────────────────────────────────────────────────────────
func test_every_po_file_is_registered_and_every_registered_file_exists() -> void:
	var registered: PackedStringArray = ProjectSettings.get_setting(
		"internationalization/locale/translations", PackedStringArray())
	for path in _po_files():
		assert_bool(registered.has(path)).override_failure_message(
			"%s is not in project.godot's translation list, so it never loads" % path) \
			.is_true()
	for path in registered:
		assert_bool(FileAccess.file_exists(path)).override_failure_message(
			"project.godot lists %s and there is no such file" % path).is_true()


func test_every_po_file_parses_and_translates_everything_it_lists() -> void:
	var files := _po_files()
	assert_array(files).is_not_empty()
	for path in files:
		var bytes := FileAccess.get_file_as_bytes(path)
		assert_bool(bytes.size() >= 3 and bytes[0] == 0xEF and bytes[1] == 0xBB \
				and bytes[2] == 0xBF).override_failure_message(
			"%s starts with a byte-order mark; PO files here are UTF-8 without one" % path) \
			.is_false()
		assert_bool(bytes.has(13)).override_failure_message(
			"%s has a carriage return in it; committed text is LF" % path).is_false()
		var entries := _parse_po(path)
		var seen := {}
		for entry: Dictionary in entries:
			assert_str(entry.str).override_failure_message(
				"%s:%d — \"%s\" has an empty translation" % [path, entry.line, entry.id]) \
				.is_not_empty()
			assert_bool(seen.has(entry.id)).override_failure_message(
				"%s:%d — \"%s\" is listed twice" % [path, entry.line, entry.id]).is_false()
			seen[entry.id] = true
		var loaded := load(path) as Translation
		assert_object(loaded).override_failure_message(
			"Godot could not load %s as a translation" % path).is_not_null()
		if loaded != null:
			assert_int(loaded.get_message_count()).override_failure_message(
				("%s: this suite reads %d entries and Godot loaded %d — the file has"
				+ " something one of the two readers does not understand")
				% [path, entries.size(), loaded.get_message_count()]) \
				.is_equal(entries.size())


func test_every_translation_keeps_the_placeholders_in_order() -> void:
	for path in _po_files():
		for entry: Dictionary in _parse_po(path):
			var wanted := _placeholders(entry.id)
			var got := _placeholders(entry.str)
			assert_array(got).override_failure_message(
				"%s:%d — \"%s\" has placeholders %s and its translation has %s"
				% [path, entry.line, entry.id, wanted, got]).is_equal(wanted)


func test_no_msgid_is_translated_two_ways() -> void:
	var first: Dictionary = {} # msgid -> [path, msgstr]
	for path in _po_files():
		for entry: Dictionary in _parse_po(path):
			if first.has(entry.id) and first[entry.id][1] != entry.str:
				fail("\"%s\" is \"%s\" in %s and \"%s\" in %s — pick one" % [
					entry.id, first[entry.id][1], first[entry.id][0], entry.str, path])
			elif not first.has(entry.id):
				first[entry.id] = [path, entry.str]


# ── What is on screen ───────────────────────────────────────────────────────
func test_authored_text_follows_the_locale() -> void:
	var panel: SettingsPanel = _add(SETTINGS_PANEL.instantiate())
	var title: Label = panel.get_node(^"Frame/Box/Title")
	var back: Button = panel.back_btn
	TranslationServer.set_locale("ru")
	assert_str(title.atr(title.text)).is_equal("НАСТРОЙКИ")
	assert_str(back.atr(back.text)).is_equal("НАЗАД")
	TranslationServer.set_locale("en")
	assert_str(title.atr(title.text)).is_equal("SETTINGS")


func test_a_seed_is_formatted_in_the_language_and_again_when_it_changes() -> void:
	var overlay: PauseOverlay = _add(PAUSE_OVERLAY.instantiate())
	TranslationServer.set_locale("ru")
	overlay.set_seed(424242)
	assert_str(overlay.seed_label.text).is_equal("СИД 424242")
	TranslationServer.set_locale("en")
	assert_str(overlay.seed_label.text).override_failure_message(
		"a line formatted in code has to be formatted again when the language changes") \
		.is_equal("SEED 424242")


func test_the_level_line_and_its_name_follow_the_locale() -> void:
	var hud: RunHud = _add(HUD_SCENE.instantiate())
	TranslationServer.set_locale("ru")
	hud.show_level_banner(5, 8, "COLD STORAGE")
	assert_str(hud.level_label.text).is_equal("УРОВЕНЬ 5 / 8")
	assert_str(hud.level_title.atr(hud.level_title.text)).is_equal("ХОЛОДНЫЙ СКЛАД")
	TranslationServer.set_locale("en")
	assert_str(hud.level_label.text).is_equal("LEVEL 5 / 8")
	assert_str(hud.banner.level_label.text).is_equal("LEVEL 5 / 8")


func test_the_end_card_is_laid_out_in_the_language() -> void:
	var summary := RunSummary.new()
	summary.score = 100
	summary.level = 3
	summary.level_count = 8
	summary.level_title = "SCRAP HEAP"
	summary.ascent = 0.3
	summary.best_score = 900
	summary.world_seed = 7
	var screen: EndScreen = _add(END_SCREEN.instantiate())
	TranslationServer.set_locale("ru")
	screen.show_summary(summary)
	assert_str(screen.reached.text).is_equal("УРОВЕНЬ 3 / 8  —  ГРУДА ЛОМА")
	assert_str(screen.record.text).is_equal("РЕКОРД 900")
	assert_str(screen.seed_label.text).is_equal("СИД 7")
	TranslationServer.set_locale("en")
	assert_str(screen.reached.text).is_equal("LEVEL 3 / 8  —  SCRAP HEAP")


func test_a_stand_lists_her_unlocks_in_the_language() -> void:
	var cyn: CharacterDef = load("res://data/characters/cyn.tres")
	var stand: CharacterStand = _add(STAND_SCENE.instantiate())
	TranslationServer.set_locale("ru")
	stand.fill(cyn)
	assert_str(stand.unlocks_label.text).contains("ДВОЙНОЙ ПРЫЖОК")
	assert_str(stand.name_label.atr(stand.name_label.text)).is_equal("СИН")
	TranslationServer.set_locale("en")
	assert_str(stand.unlocks_label.text).contains("DOUBLE JUMP")


func test_the_record_book_reads_in_the_language() -> void:
	var book: RefCounted = Game.record_of(&"__i18n_test_nobody__")
	TranslationServer.set_locale("ru")
	assert_str(book.summary()).is_equal("ЗАБЕГОВ ПОКА НЕТ")
	book.runs = 3
	book.wins = 1
	book.best_score = 50
	book.best_ascent = 0.5
	assert_str(book.summary()).is_equal("РЕКОРД 50\nЛУЧШИЙ ПОДЪЁМ: 50%\nЗАБЕГОВ: 3  —  ПОБЕД: 1")
	TranslationServer.set_locale("en")
	assert_str(book.line()).is_equal("BEST 50  ·  50%  ·  1 WON")


# ── The setting ─────────────────────────────────────────────────────────────
func test_the_language_setting_saves_and_never_touches_the_locale_here() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))
	Settings.save_path = SETTINGS_FILE
	Settings.load_settings()
	assert_str(Settings.language).is_equal("auto")
	Settings.language = "ru"
	assert_str(TranslationServer.get_locale()).override_failure_message(
		"under a harness the setting must leave the locale alone,"
		+ " or every suite after this one reads Russian") \
		.is_equal("en")
	Settings.language = "en"
	Settings.language = "ru"
	Settings.load_settings()
	assert_str(Settings.language).is_equal("ru")
	Settings.language = "tlh" # a build with a language this one does not have
	assert_str(Settings.language).is_equal("auto")
	Settings.save_path = _real_settings_path
	Settings.load_settings()


func test_auto_follows_the_os_and_falls_back_to_english() -> void:
	assert_str(Settings.locale_for("auto", "ru")).is_equal("ru")
	assert_str(Settings.locale_for("auto", "en")).is_equal("en")
	assert_str(Settings.locale_for("auto", "uk")).is_equal("en")
	assert_str(Settings.locale_for("ru", "en")).is_equal("ru")
	assert_str(Settings.locale_for("en", "ru")).is_equal("en")


func test_the_language_row_offers_every_language_and_writes_the_setting() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))
	Settings.save_path = SETTINGS_FILE
	Settings.load_settings()
	var panel: SettingsPanel = _add(SETTINGS_PANEL.instantiate())
	var row: OptionRow = panel.get_node(^"Frame/Box/Rows/Language")
	assert_array(Array(row.choices)).is_equal(Array(Settings.LANGUAGES))
	assert_int(row.choice.item_count).is_equal(Settings.LANGUAGES.size())
	assert_int(row.choice.selected).is_equal(0)
	row.choice.select(2)
	row.choice.item_selected.emit(2)
	assert_str(Settings.language).is_equal("ru")
	Settings.language = "en"
	assert_int(row.choice.selected).override_failure_message(
		"the row follows the setting changing behind it, as RESET does").is_equal(1)
	Settings.save_path = _real_settings_path
	Settings.load_settings()


# ── Coverage ────────────────────────────────────────────────────────────────
## Every authored piece of offline text is translated, or marked: the node's
## `auto_translate_mode` is Disabled (data, numbers, a line code translates
## itself), or the text is a key name (input.ru.po's business), a symbol, or a
## language's own name.
func test_every_offline_text_is_translated_or_marked() -> void:
	var missing: PackedStringArray = []
	for path in OFFLINE_SCENES:
		var root: Node = (load(path) as PackedScene).instantiate()
		_collect_missing(root, path, missing)
		root.free()
	var world: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	for sub in WORLD_SUBTREES:
		var node := world.get_node_or_null(sub)
		if node != null:
			_collect_missing(node, WORLD_SCENE, missing)
	world.free()
	assert_array(Array(missing)).override_failure_message(
		"text with no Russian translation and no auto_translate_mode = Disabled:\n  "
		+ "\n  ".join(missing)).is_empty()


func test_every_offline_datum_is_translated() -> void:
	var missing: PackedStringArray = []
	for path in _files_in("res://data/upgrades/", ".tres"):
		var upgrade := load(path) as UpgradeDef
		if upgrade != null:
			_need(upgrade.title, path, missing)
			_need(upgrade.subtitle, path, missing)
	for path in _files_in("res://data/characters/", ".tres"):
		var character := load(path) as CharacterDef
		if character != null:
			_need(character.display_name, path, missing)
			_need(character.blurb, path, missing)
	var theme: Resource = load("res://data/worlds/pit_theme.tres")
	for title: String in theme.get(&"level_titles"):
		_need(title, "pit_theme.tres", missing)
	assert_array(Array(missing)).override_failure_message(
		"data the offline screens show, with no Russian translation:\n  "
		+ "\n  ".join(missing)).is_empty()


func _collect_missing(node: Node, path: String, missing: PackedStringArray) -> void:
	if not _translation_disabled(node):
		var where := "%s:%s" % [path, node.name]
		for property: StringName in [&"text", &"placeholder_text", &"tooltip_text"]:
			var value: Variant = node.get(property)
			if value is String:
				_need(value, where, missing)
		# Rows hand their English to a label in _ready; check it before then.
		if node is OptionRow:
			_need((node as OptionRow).title, where, missing)
			for choice_name in (node as OptionRow).choice_names:
				_need(choice_name, where, missing)
		elif node is ControlRow:
			_need((node as ControlRow).title, where, missing)
			_need((node as ControlRow).note, where, missing)
	for child in node.get_children():
		_collect_missing(child, path, missing)


## A node's own mode, or its nearest ancestor's that is not Inherit.
func _translation_disabled(node: Node) -> bool:
	var at := node
	while at != null:
		match at.auto_translate_mode:
			Node.AUTO_TRANSLATE_MODE_DISABLED:
				return true
			Node.AUTO_TRANSLATE_MODE_ALWAYS:
				return false
		at = at.get_parent()
	return false


func _need(text: String, where: String, missing: PackedStringArray) -> void:
	if text.strip_edges() == "" or _exempt(text) or _has_russian(text):
		return
	missing.append("%s  \"%s\"" % [where, text.c_escape()])


func _exempt(text: String) -> bool:
	if UNTRANSLATABLE.has(text):
		return true
	# No letters at all: a number, a percentage, a slash.
	if RegEx.create_from_string("\\p{L}").search(text) == null:
		return true
	# A key name, as KeyNames prints them: a letter, ESC, LMB...
	return text.length() <= 1 or KeyNames.SHORT.values().has(text) \
		or KeyNames.MOUSE.values().has(text)


func _has_russian(text: String) -> bool:
	for path in _po_files():
		var tr_res := load(path) as Translation
		if tr_res != null and tr_res.locale.begins_with("ru") \
				and String(tr_res.get_message(text)) != "":
			return true
	return false


# ── Helpers ─────────────────────────────────────────────────────────────────
func _po_files() -> PackedStringArray:
	return _files_in(PO_DIR, ".po")


func _files_in(dir: String, extension: String) -> PackedStringArray:
	var out := PackedStringArray()
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(extension):
			out.append(dir + file)
	return out


func _placeholders(text: String) -> Array[String]:
	var out: Array[String] = []
	for m in _placeholder.search_all(text):
		out.append(m.get_string())
	return out


## A small PO reader, enough for what this repo writes: comments, msgctxt,
## msgid, msgid_plural, msgstr and msgstr[n], each possibly continued over
## several quoted lines. The header (empty msgid) is left out. A plural entry
## reports its first form; every form is checked for being non-empty.
func _parse_po(path: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var lines := FileAccess.get_file_as_string(path).split("\n")
	var entry: Dictionary = {}
	var field := ""
	for i in lines.size():
		var line := lines[i].strip_edges()
		if line == "" or line.begins_with("#"):
			continue
		if line.begins_with("\""):
			entry[field] = String(entry.get(field, "")) + _unquote(line)
			continue
		var space := line.find(" ")
		var keyword := line.substr(0, space)
		var value := _unquote(line.substr(space + 1).strip_edges())
		# A msgctxt opens an entry; so does a msgid, unless a msgctxt just did.
		var opens := keyword == "msgctxt" \
			or keyword == "msgid" and not (entry.has("msgctxt") and not entry.has("msgid"))
		if opens:
			_finish(entry, out)
			entry = {"line": i + 1}
		field = keyword
		entry[field] = value
	_finish(entry, out)
	return out


func _finish(entry: Dictionary, out: Array[Dictionary]) -> void:
	if not entry.has("msgid") or entry.msgid == "":
		return
	var translated := String(entry.get("msgstr", entry.get("msgstr[0]", "")))
	for key: String in entry.keys():
		if key.begins_with("msgstr[") and String(entry[key]) == "":
			translated = ""
	out.append({"id": entry.msgid, "str": translated, "line": entry.line})


func _unquote(quoted: String) -> String:
	if quoted.length() < 2 or not quoted.begins_with("\"") or not quoted.ends_with("\""):
		return quoted
	return quoted.substr(1, quoted.length() - 2).c_unescape()
