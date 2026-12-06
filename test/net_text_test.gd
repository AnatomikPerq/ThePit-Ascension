extends GdUnitTestSuite
## What a server says, as codes the client words — NetText.
##
## Three promises are pinned here. Every code the server can send is worded in
## English AND in Russian, with the same placeholders, so no refusal ever reaches
## a Russian player half-translated or with a `{reason}` printed raw. Whatever a
## server sends is checked before it is worded — a template is only ever this
## build's own, arguments must be exactly what the code declares, and anything
## else is shown as its capped English fallback. And the updater's contract:
## after a refused connection `ServerLink.deny_code` names the reason.
##
## Dev runs are pinned to English, so the Russian cases set the locale
## themselves and put it back.

const PO_PATH := "res://assets/i18n/online.ru.po"
const SOURCE_DIRS: Array[String] = ["res://src", "res://scripts"]

var _locale: String = ""


func before_test() -> void:
	_locale = TranslationServer.get_locale()


func after_test() -> void:
	TranslationServer.set_locale(_locale)


# ── The catalogue ───────────────────────────────────────────────────────────
## Every code has a template, and every template is translated into Russian with
## exactly the placeholders it started with.
func test_every_code_is_worded_in_russian_with_the_same_placeholders() -> void:
	TranslationServer.set_locale("ru")
	var templates: Array[String] = []
	for code in NetText.codes():
		var own := NetText.templates_of(code)
		assert_array(own).override_failure_message("no template for %s" % code).is_not_empty()
		templates.append_array(own)
	templates.append(NetText.NO_REASON_TEXT)
	templates.append(NetText.UNREADABLE_TEXT)
	for template in templates:
		var russian := String(TranslationServer.translate(template))
		assert_str(russian).override_failure_message(
			"no Russian for: %s" % template).is_not_equal(template)
		assert_array(_placeholders(russian)).override_failure_message(
			"placeholders differ for: %s" % template).is_equal(_placeholders(template))


## Every code the source sends or says is one the catalogue has. A typo in a
## `NetText.make(&"...")` would otherwise be an assert in a debug build and a
## silent fallback in an exported one.
func test_every_code_the_source_uses_is_in_the_catalogue() -> void:
	var used := {}
	var pattern := RegEx.create_from_string("NetText\\.(?:make|local)\\(&\"([a-z_]+)\"")
	for dir in SOURCE_DIRS:
		_collect_codes(dir, pattern, used)
	assert_int(used.size()).override_failure_message(
		"found suspiciously few codes in the source").is_greater(40)
	for code: String in used:
		assert_bool(NetText.is_known(StringName(code))).override_failure_message(
			"%s uses an unknown code: %s" % [used[code], code]).is_true()


## The PO file's own entries: every printf placeholder in an English string is in
## its Russian, in the same order — `tr("ROOM %d") % n` with a Russian that lost
## its `%d` is a runtime error, not a typo.
func test_every_translation_keeps_its_format_specifiers() -> void:
	var pairs := _po_pairs(FileAccess.get_file_as_string(PO_PATH))
	assert_int(pairs.size()).is_greater(150)
	var spec := RegEx.create_from_string("%[ds%]|\\{[a-z_]+\\}")
	for pair: Array in pairs:
		var english: String = pair[0]
		var russian: String = pair[1]
		assert_str(russian).override_failure_message(
			"empty translation for: %s" % english).is_not_empty()
		assert_array(_matches(spec, russian)).override_failure_message(
			"format specifiers differ for: %s" % english).is_equal(_matches(spec, english))


func test_the_po_file_is_utf8_without_a_bom_and_lf_only() -> void:
	var bytes := FileAccess.get_file_as_bytes(PO_PATH)
	assert_bool(bytes.size() > 3).is_true()
	assert_bool(bytes[0] == 0xEF and bytes[1] == 0xBB and bytes[2] == 0xBF) \
		.override_failure_message("the PO file starts with a BOM").is_false()
	assert_bool(bytes.has(13)).override_failure_message("the PO file has CR bytes").is_false()


# ── Wording ─────────────────────────────────────────────────────────────────
func test_a_message_is_worded_in_the_readers_language() -> void:
	var message := NetText.make(&"room_full")
	assert_str(NetText.words(message)).is_equal("THAT ROOM IS FULL")
	TranslationServer.set_locale("ru")
	assert_str(NetText.words(message)).is_equal("КОМНАТА ЗАПОЛНЕНА")


## The server's own text is always English, whatever locale its process is in —
## it is what goes in its log.
func test_the_server_side_text_is_english_in_any_locale() -> void:
	TranslationServer.set_locale("ru")
	var message := NetText.make(&"name_length", {"min": 3, "max": 16})
	assert_str(NetText.english(message)).is_equal("NAMES ARE BETWEEN 3 AND 16 CHARACTERS")
	assert_str(NetText.words(message)).is_equal("ИМЯ — ОТ 3 ДО 16 СИМВОЛОВ")


## An operator's words travel as they are; the server's own stand-in for "no
## reason" is shown in the reader's language.
func test_an_operators_reason_is_shown_as_written() -> void:
	TranslationServer.set_locale("ru")
	var typed := NetText.make(&"kicked", {"reason": "spawn camping"})
	assert_str(NetText.words(typed)).is_equal("ТЕБЯ УДАЛИЛИ С СЕРВЕРА — spawn camping")
	var none := NetText.make(&"kicked", {"reason": NetText.NO_REASON})
	assert_str(NetText.words(none)).is_equal("ТЕБЯ УДАЛИЛИ С СЕРВЕРА — ПРИЧИНА НЕ УКАЗАНА")


func test_a_ban_adds_its_end_and_contact_only_when_there_are_some() -> void:
	var forever := NetText.make(&"banned", {"reason": "cheating", "until": 0, "contact": ""})
	assert_str(NetText.words(forever)).is_equal("YOU ARE BANNED FROM THIS SERVER.\ncheating")
	var timed := NetText.make(&"banned",
		{"reason": "cheating", "until": 1_800_000_000, "contact": "mods@example.com"})
	var lines := NetText.words(timed).split("\n")
	assert_int(lines.size()).is_equal(4)
	assert_str(lines[2]).starts_with("UNTIL ")
	assert_str(lines[3]).is_equal("CONTACT: mods@example.com")


func test_a_role_and_a_number_are_worded_locally() -> void:
	TranslationServer.set_locale("ru")
	assert_str(NetText.words(NetText.make(&"role_changed", {"role": "moderator"}))) \
		.is_equal("ТВОЯ РОЛЬ ТЕПЕРЬ: МОДЕРАТОР")
	assert_str(NetText.words(NetText.make(&"muted_for", {"minutes": 10.0}))) \
		.is_equal("ТЕБЕ ВЫДАН МУТ НА 10 МИН.")
	assert_str(NetText.words(NetText.make(&"muted_for", {"minutes": 2.5}))) \
		.is_equal("ТЕБЕ ВЫДАН МУТ НА 2.5 МИН.")


## A system line in chat is a NetText message with chat fields around it, and is
## worded from its code — which is what makes the room's backlog readable in
## each player's language long after the server said it.
func test_a_system_chat_entry_is_worded_from_its_code() -> void:
	var message := NetText.make(&"chat_banned", {"who": "Mallory", "reason": "spam"})
	var entry := {"scope": "system", "from": "server", "text": NetText.english(message),
		"code": message["code"], "args": message["args"]}
	TranslationServer.set_locale("ru")
	assert_str(NetText.words(entry)).is_equal("Mallory — БАН: spam")


# ── Hostile input ───────────────────────────────────────────────────────────
func test_an_unknown_code_falls_back_to_the_english_text() -> void:
	TranslationServer.set_locale("ru")
	var message := {"code": "room_on_fire", "args": {}, "text": "THE ROOM IS ON FIRE"}
	assert_str(NetText.words(message)).is_equal("THE ROOM IS ON FIRE")
	assert_str(String(NetText.code_of(message))).is_empty()


func test_the_fallback_is_capped_and_cleaned() -> void:
	var message := {"code": "nope", "text": "A\u0007B\rC\nD" + "x".repeat(5000)}
	var shown := NetText.words(message)
	assert_int(shown.length()).is_less_equal(NetText.MAX_TEXT_LENGTH)
	assert_str(shown).starts_with("ABC\nD")


func test_with_nothing_usable_the_reader_gets_a_fixed_sentence() -> void:
	assert_str(NetText.words({"code": 7})).is_equal(NetText.UNREADABLE_TEXT)
	assert_str(NetText.words(42)).is_equal(NetText.UNREADABLE_TEXT)
	assert_str(NetText.words(null)).is_equal(NetText.UNREADABLE_TEXT)
	assert_str(NetText.words([1, 2])).is_equal(NetText.UNREADABLE_TEXT)


## A plain sentence is what a server one protocol older sends. It is shown, not
## called unexpected.
func test_a_plain_sentence_from_an_older_server_is_still_shown() -> void:
	assert_str(NetText.words("THAT ROOM IS FULL")).is_equal("THAT ROOM IS FULL")


func test_arguments_of_the_wrong_kind_refuse_the_message() -> void:
	var fallback := "ENGLISH"
	for args: Variant in [
		{"min": "3", "max": 16},          # a string where a number goes
		{"min": 3},                       # one missing
		{"min": 3, "max": 16, "x": 1},    # one extra
		{"min": 3.5, "max": 16},          # a float where an int goes
		"min=3",                          # not a dictionary
		{3: 3, "max": 16},                # a key that is not a name
	]:
		var message := {"code": "name_length", "args": args, "text": fallback}
		assert_str(NetText.words(message)).override_failure_message(
			"accepted %s" % [args]).is_equal(fallback)


func test_numbers_must_be_finite_and_sane() -> void:
	for minutes: Variant in [NAN, INF, -INF, 1.0e12]:
		var message := {"code": "muted_for", "args": {"minutes": minutes}, "text": "F"}
		assert_str(NetText.words(message)).is_equal("F")
	var huge := {"code": "moved_to_room", "args": {"room": 9_000_000_000_000_000}, "text": "F"}
	assert_str(NetText.words(huge)).is_equal("F")


func test_a_role_must_be_one_of_the_roles() -> void:
	var message := {"code": "role_changed", "args": {"role": "god"}, "text": "F"}
	assert_str(NetText.words(message)).is_equal("F")


## A text argument is stripped of control characters and capped, so one line
## cannot be made to look like several, or to fill the screen.
func test_text_arguments_are_cleaned_and_capped() -> void:
	var message := {"code": "kicked", "text": "F",
		"args": {"reason": "line\none\u0001" + "y".repeat(1000)}}
	var shown := NetText.words(message)
	assert_bool(shown.contains("\n")).is_false()
	assert_bool(shown.contains("lineone")).is_true()
	assert_int(shown.length()).is_less(NetText.MAX_ARG_LENGTH + 64)


## Substitution is one pass: an argument that spells another placeholder stays
## literally that.
func test_an_argument_cannot_pull_another_argument_into_itself() -> void:
	var message := {"code": "chat_removed", "text": "F",
		"args": {"who": "{reason}", "by": "{who}", "reason": "real"}}
	assert_str(NetText.words(message)).is_equal("{reason} WAS REMOVED BY {who} — real")


## The variants of a code are this build's business. A server cannot name one
## directly and so cannot pick a template the code's own arguments did not.
func test_a_variant_key_is_not_a_code() -> void:
	var message := {"code": "protocol_mismatch.client_older", "args": {}, "text": "F"}
	assert_str(NetText.words(message)).is_equal("F")
	var long_code := {"code": "x".repeat(NetText.MAX_CODE_LENGTH + 1), "text": "F"}
	assert_str(NetText.words(long_code)).is_equal("F")


# ── The updater's contract ──────────────────────────────────────────────────
func test_a_refused_link_exposes_the_deny_code_and_who_is_older() -> void:
	var link: ServerLink = auto_free(ServerLink.new())
	link._refuse(NetProtocol.incompatibility(NetProtocol.VERSION + 1,
		NetProtocol.content_hash(), NetProtocol.GAME_ID, true))
	assert_str(String(link.deny_code)).is_equal("protocol_mismatch")
	assert_bool(bool(link.deny_args.get("client_older"))).is_true()
	assert_int(link.state).is_equal(ServerLink.State.REFUSED)
	assert_str(link.message).contains("YOUR GAME IS OLDER")


func test_a_deny_packet_sets_the_code_before_the_state_is_reported() -> void:
	var link: ServerLink = auto_free(ServerLink.new())
	var seen: Array = []
	link.state_changed.connect(func(_state: int, _text: String) -> void:
		seen.append(link.deny_code))
	link._on_auth_message(1, NetProtocol.encode({"t": NetProtocol.MSG_DENY,
		"reason": "CONTENT MISMATCH — whatever the server said",
		"code": "content_mismatch", "args": {"client": "aaaa", "server": "bbbb"}}))
	assert_array(seen).is_equal([&"content_mismatch"])
	assert_str(link.message).contains("aaaa")


func test_an_unknown_deny_code_is_no_code_and_the_server_english_is_shown() -> void:
	var link: ServerLink = auto_free(ServerLink.new())
	link._on_auth_message(1, NetProtocol.encode({"t": NetProtocol.MSG_DENY,
		"reason": "THE MOON IS WRONG", "code": "moon_wrong", "args": {}}))
	assert_str(String(link.deny_code)).is_empty()
	assert_str(link.message).is_equal("THE MOON IS WRONG")


# ── Helpers ─────────────────────────────────────────────────────────────────
static func _placeholders(text: String) -> Array:
	var found := _matches(RegEx.create_from_string("\\{[a-z_]+\\}"), text)
	found.sort()
	return found


static func _matches(pattern: RegEx, text: String) -> Array:
	var out: Array = []
	for hit in pattern.search_all(text):
		out.append(hit.get_string())
	return out


static func _collect_codes(dir: String, pattern: RegEx, into: Dictionary) -> void:
	for sub in DirAccess.get_directories_at(dir):
		_collect_codes(dir.path_join(sub), pattern, into)
	for file in DirAccess.get_files_at(dir):
		if not file.ends_with(".gd"):
			continue
		var path := dir.path_join(file)
		for hit in pattern.search_all(FileAccess.get_file_as_string(path)):
			into[hit.get_string(1)] = path


## (msgid, msgstr) for every single-form entry; plural entries are checked by
## the plural forms themselves being present.
static func _po_pairs(text: String) -> Array:
	var out: Array = []
	var entry := RegEx.create_from_string("(?m)^msgid \"(.*)\"\\nmsgstr \"(.*)\"$")
	for hit in entry.search_all(text):
		if hit.get_string(1) == "":
			continue
		out.append([hit.get_string(1).c_unescape(), hit.get_string(2).c_unescape()])
	return out
