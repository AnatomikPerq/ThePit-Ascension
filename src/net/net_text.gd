class_name NetText
extends Object
## What a server tells a player, as a CODE the player's own game puts into words.
##
## A server used to send finished English sentences — a refusal, a notice, a kick
## reason — and a client could only print them. That cannot be translated: the
## server does not know what language each of its players reads, and must not be
## the place that decides. So the wire carries a message:
##
##   {"code": "room_full", "args": {...}, "text": "THAT ROOM IS FULL"}
##
## and the CLIENT turns code + args into words through `words()`, with a template
## out of its own translation catalogue. `text` is the server's English, kept as a
## fallback for a code this build does not know (a newer server) and as what the
## server itself logs.
##
## Everything that arrives here came from a machine the player has not chosen to
## trust with anything but a game, so `words()` treats it as hostile:
##
## - a template is only ever looked up by a code this build knows, and is never
##   taken off the wire. A server cannot make a client format a string it chose;
## - every argument is checked against the type the code declares, strings are
##   stripped of control characters and capped, numbers must be finite and sane,
##   and a missing or extra argument refuses the whole message;
## - substitution is one pass, so an argument that happens to contain `{server}`
##   stays literally that rather than pulling another argument into itself;
## - anything that fails any of that is shown as the (capped, cleaned) English
##   `text`, or as a fixed sentence when there is not even that.
##
## Text an operator wrote — a kick reason, a ban reason, a room's closing note —
## travels as a TEXT argument and is shown exactly as written. It is somebody's
## words, not the game's, and translating it would be wrong even where possible.

const MAX_CODE_LENGTH := 48
const MAX_ARGS := 8
const MAX_ARG_LENGTH := 120
const MAX_TEXT_LENGTH := 400

## What a moderator's empty reason is stored as on the server. Recognised here so
## that it can be shown in the reader's language instead of in English — it is
## the server's filler, not anything a person typed.
const NO_REASON := "no reason given"

# ── Argument kinds ──────────────────────────────────────────────────────────
## A whole number, printed as it is.
const INT := &"int"
## A quantity that may have a fraction — minutes of a mute.
const NUM := &"num"
## A flag that chooses between wordings; never printed itself.
const BOOL := &"bool"
## Somebody's words: an operator's reason, a server or room name, an address.
## Shown as written, never translated.
const TEXT := &"text"
## One of Permissions.ROLES, worded locally.
const ROLE := &"role"
## Seconds since the epoch, printed as a date.
const DATE := &"date"

## Every code, with its English template. The template IS the msgid in
## `assets/i18n/online.ru.po`, which is where its Russian lives. A key with a dot
## in it is not a code but one wording OF a code — see `_template_key`.
const TEMPLATES := {
	# Compatibility. Worded from the client's side, because a client is the only
	# thing that ever reads these; the server logs its own English `text`.
	&"protocol_mismatch.client_older": "PROTOCOL MISMATCH — YOUR GAME IS OLDER THAN "
		+ "THE SERVER (protocol {client}, the server speaks {server}). UPDATE THE GAME.",
	&"protocol_mismatch.server_older": "PROTOCOL MISMATCH — THE SERVER IS OLDER THAN "
		+ "YOUR GAME (it speaks {server}, you speak {client}). IT HAS TO BE UPDATED.",
	&"content_mismatch": "CONTENT MISMATCH — THE SERVER IS RUNNING A DIFFERENT BUILD "
		+ "OF THE GAME (yours {client}, the server's {server}). BOTH MUST BE BUILT FROM "
		+ "THE SAME COMMIT.",
	&"no_fingerprint": "THIS BUILD HAS NO CONTENT FINGERPRINT — REBUILD IT",
	&"wrong_game": "THAT IS NOT A SERVER FOR THIS GAME",
	# The handshake.
	&"handshake_out_of_order": "THE HANDSHAKE WENT OUT OF ORDER",
	&"server_busy": "THE SERVER IS BUSY — TRY AGAIN IN A MOMENT",
	&"too_many_connections": "TOO MANY CONNECTIONS FROM YOUR ADDRESS",
	&"server_full": "THE SERVER IS FULL",
	&"bad_connection": "BAD CONNECTION",
	&"banned": "YOU ARE BANNED FROM THIS SERVER.\n{reason}",
	&"banned.until": "UNTIL {until}",
	&"banned.contact": "CONTACT: {contact}",
	&"name_length": "NAMES ARE BETWEEN {min} AND {max} CHARACTERS",
	&"name_characters": "A NAME CANNOT CONTAIN SPACES OR CONTROL CHARACTERS",
	&"name_reserved": "THAT NAME IS RESERVED",
	&"account_required": "THIS SERVER NEEDS AN ACCOUNT — REGISTER OR LOG IN",
	&"name_registered": "THAT NAME IS REGISTERED — LOG IN INSTEAD",
	&"too_many_attempts": "TOO MANY ATTEMPTS — WAIT A MINUTE",
	&"registration_closed": "THIS SERVER IS NOT TAKING NEW ACCOUNTS",
	&"token_required": "THIS SERVER NEEDS AN INVITE TOKEN TO REGISTER",
	&"name_taken": "THAT NAME IS TAKEN",
	&"registration_failed": "REGISTRATION FAILED",
	&"wrong_password": "WRONG NAME OR PASSWORD",
	# Rooms.
	&"may_not_open_rooms": "YOU MAY NOT OPEN ROOMS HERE",
	&"staff_open_rooms": "ONLY STAFF MAY OPEN ROOMS ON THIS SERVER",
	&"room_already_open": "YOU ALREADY HAVE A ROOM OPEN",
	&"room_open_failed": "COULD NOT OPEN THAT ROOM",
	&"too_many_rooms": "THE SERVER IS FULL OF ROOMS ({count})",
	&"room_needs_name": "A ROOM NEEDS A NAME",
	&"not_connected": "NOT CONNECTED",
	&"no_such_room": "NO SUCH ROOM",
	&"already_in_room": "YOU ARE ALREADY IN THAT ROOM",
	&"wrong_room_password": "WRONG PASSWORD",
	&"run_started": "THAT RUN HAS ALREADY STARTED — JOIN AS A SPECTATOR",
	&"room_full": "THAT ROOM IS FULL",
	&"not_in_a_room": "YOU ARE NOT IN A ROOM",
	&"run_in_progress": "NOT WHILE THE RUN IS GOING",
	&"run_already_going": "THAT RUN IS ALREADY GOING",
	&"nobody_climbing": "NOBODY IN THAT ROOM IS PLAYING — EVERYONE CHOSE TO WATCH",
	&"not_in_that_room": "YOU ARE NOT IN THAT ROOM",
	&"staff_only": "ONLY STAFF MAY DO THAT HERE",
	&"owner_only": "ONLY WHOEVER OPENED THE ROOM MAY DO THAT",
	&"room_closed": "THE ROOM WAS CLOSED: {reason}",
	# Chat.
	&"chat_off": "CHAT IS OFF ON THIS SERVER",
	&"may_not_speak": "YOU MAY NOT SPEAK HERE",
	&"you_are_muted": "YOU ARE MUTED",
	&"join_a_room_first": "JOIN A ROOM FIRST",
	&"slow_down": "SLOW DOWN",
	&"message_not_sent": "THAT MESSAGE WAS NOT SENT",
	&"chat_removed": "{who} WAS REMOVED BY {by} — {reason}",
	&"chat_banned": "{who} WAS BANNED — {reason}",
	# Moderation, to the person it happened to.
	&"role_changed": "YOU ARE NOW {role}",
	&"muted_for": "YOU HAVE BEEN MUTED FOR {minutes} MINUTES",
	&"muted_until_lifted": "YOU HAVE BEEN MUTED UNTIL IT IS LIFTED",
	&"unmuted": "YOU CAN SPEAK AGAIN",
	&"warned": "WARNING: {reason}",
	&"warned_language": "WARNING: WATCH YOUR LANGUAGE",
	&"moved_to_room": "YOU WERE MOVED TO ROOM #{room}",
	&"movement_doubted": "THE SERVER DOES NOT BELIEVE WHERE YOUR CLIMBER IS",
	# Why a connection was ended from the server's end.
	&"kicked": "YOU WERE REMOVED FROM THE SERVER — {reason}",
	&"kicked_banned": "YOU WERE BANNED — {reason}",
	&"kicked_flood": "REMOVED FOR SENDING FAR TOO MUCH, FAR TOO FAST",
	&"kicked_warnings": "REMOVED AFTER TOO MANY WARNINGS",
	&"kicked_account_removed": "YOUR ACCOUNT WAS REMOVED",
	&"kicked_movement": "REMOVED BY THE MOVEMENT GUARD",
	&"server_shutdown": "SERVER SHUTTING DOWN — {reason}",
	# The client's own half of a connection. Never sent; worded by `local()`.
	&"link_unreachable": "COULD NOT REACH {address}:{port}",
	&"link_contacting": "CONTACTING {address}…",
	&"link_hello": "SAYING HELLO TO {server}…",
	&"link_checking_password": "CHECKING YOUR PASSWORD…",
	&"link_password_failed": "COULD NOT PREPARE YOUR PASSWORD",
	&"link_waiting": "WAITING FOR THE SERVER…",
	&"link_connected": "CONNECTED TO {server}",
	&"link_timeout": "THE SERVER DID NOT ANSWER IN TIME",
	&"link_unexpected": "THE SERVER SAID SOMETHING UNEXPECTED",
	&"refused": "REFUSED",
	&"connection_failed": "CONNECTION FAILED",
	&"host_left": "HOST LEFT",
}

## The arguments each code takes, and what kind each one is. A code missing from
## here takes none — and a message that brings some anyway is refused, because a
## server sending arguments a code does not have is not one of ours.
const ARGS := {
	&"protocol_mismatch": {"client_older": BOOL, "client": INT, "server": INT},
	&"content_mismatch": {"client": TEXT, "server": TEXT},
	&"banned": {"reason": TEXT, "until": DATE, "contact": TEXT},
	&"name_length": {"min": INT, "max": INT},
	&"too_many_rooms": {"count": INT},
	&"room_closed": {"reason": TEXT},
	&"chat_removed": {"who": TEXT, "by": TEXT, "reason": TEXT},
	&"chat_banned": {"who": TEXT, "reason": TEXT},
	&"role_changed": {"role": ROLE},
	&"muted_for": {"minutes": NUM},
	&"warned": {"reason": TEXT},
	&"moved_to_room": {"room": INT},
	&"kicked": {"reason": TEXT},
	&"kicked_banned": {"reason": TEXT},
	&"server_shutdown": {"reason": TEXT},
	&"link_unreachable": {"address": TEXT, "port": INT},
	&"link_contacting": {"address": TEXT},
	&"link_hello": {"server": TEXT},
	&"link_connected": {"server": TEXT},
}

## Shown for a reason left empty, and for the server's own stand-in for one.
const NO_REASON_TEXT := "NO REASON GIVEN"
## Shown when a message is so broken that there is nothing honest to print.
const UNREADABLE_TEXT := "THE SERVER SAID SOMETHING UNEXPECTED"


# ── Server side ─────────────────────────────────────────────────────────────
## A message for the wire. `english` overrides the server's own wording of it —
## for the few places whose log line has always said something more specific
## than the client needs (which side is older, from the server's chair).
static func make(code: StringName, args: Dictionary = {}, english: String = "") -> Dictionary:
	assert(is_known(code), "NetText: no template for the code '%s'" % code)
	return {
		"code": String(code),
		"args": args,
		"text": english if english != "" else _compose(code, args, false),
	}


## The English of a message, for a log line or the console. Empty for an empty
## message, which is how every refusal-returning function here says "no".
static func english(message: Dictionary) -> String:
	return str(message.get("text", "")) if not message.is_empty() else ""


# ── Client side ─────────────────────────────────────────────────────────────
## A message off the wire, in the reader's language.
##
## Accepts a plain String too: that is what a server one protocol older sends,
## and a refusal from it should still be readable rather than be "unexpected".
static func words(message: Variant) -> String:
	if typeof(message) == TYPE_STRING or typeof(message) == TYPE_STRING_NAME:
		return _clean(String(message), true, MAX_TEXT_LENGTH)
	if typeof(message) != TYPE_DICTIONARY:
		return _t(UNREADABLE_TEXT, true)
	var packet: Dictionary = message
	var code := code_of(packet)
	var args: Variant = checked_args(code, packet.get("args", {})) if code != &"" else null
	if args == null:
		return _fallback(packet)
	return _compose(code, args, true)


## Words for something the client says to itself (its own connection status).
## The arguments are the client's own and are not re-checked.
static func local(code: StringName, args: Dictionary = {}) -> String:
	assert(is_known(code), "NetText: no template for the code '%s'" % code)
	return _compose(code, args, true)


## The code of a message off the wire, or `&""` when it is not one this build
## knows. Never the raw value: a caller branching on it must be branching on a
## code that exists.
static func code_of(message: Variant) -> StringName:
	if typeof(message) != TYPE_DICTIONARY:
		return &""
	var raw: Variant = (message as Dictionary).get("code")
	if typeof(raw) != TYPE_STRING and typeof(raw) != TYPE_STRING_NAME:
		return &""
	var text := String(raw)
	if text.length() > MAX_CODE_LENGTH or text.contains("."):
		return &""
	return StringName(text) if is_known(StringName(text)) else &""


static func is_known(code: StringName) -> bool:
	return ARGS.has(code) or TEMPLATES.has(code)


## Every code there is. The suite walks this to prove each one is worded in every
## language.
static func codes() -> Array[StringName]:
	var out: Array[StringName] = []
	for key: StringName in TEMPLATES:
		var code := StringName(String(key).get_slice(".", 0))
		if not out.has(code):
			out.append(code)
	return out


## Every template a code can be worded with — one, or one per variant.
static func templates_of(code: StringName) -> Array[String]:
	var out: Array[String] = []
	for key: StringName in TEMPLATES:
		if String(key) == String(code) or String(key).begins_with(String(code) + "."):
			out.append(TEMPLATES[key])
	return out


## The arguments as this code declares them, cleaned, or null when they are not
## exactly that. Every declared key must be present and of its kind, and nothing
## else may be — a partial or padded message is not worded at all.
static func checked_args(code: StringName, raw: Variant) -> Variant:
	if typeof(raw) != TYPE_DICTIONARY:
		return null
	var given: Dictionary = raw
	var spec: Dictionary = ARGS.get(code, {})
	if given.size() != spec.size() or given.size() > MAX_ARGS:
		return null
	var out := {}
	for key: Variant in given:
		if typeof(key) != TYPE_STRING and typeof(key) != TYPE_STRING_NAME:
			return null
		var name := String(key)
		if not spec.has(name):
			return null
		var value: Variant = _checked_value(spec[name], given[key])
		if value == null:
			return null
		out[name] = value
	return out


# ── Inside ──────────────────────────────────────────────────────────────────
static func _checked_value(kind: StringName, value: Variant) -> Variant:
	match kind:
		INT:
			if typeof(value) != TYPE_INT or absi(value) > 1_000_000_000_000:
				return null
			return value
		NUM:
			if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
				return null
			var number := float(value)
			if is_nan(number) or is_inf(number) or absf(number) > 1.0e9:
				return null
			return number
		BOOL:
			return value if typeof(value) == TYPE_BOOL else null
		TEXT:
			if typeof(value) != TYPE_STRING and typeof(value) != TYPE_STRING_NAME:
				return null
			return _clean(String(value), false, MAX_ARG_LENGTH)
		ROLE:
			if typeof(value) != TYPE_STRING and typeof(value) != TYPE_STRING_NAME:
				return null
			return String(value) if Permissions.ROLES.has(String(value)) else null
		DATE:
			# Year 3000 is generous, and refuses the value that would make the
			# date formatter print garbage.
			if typeof(value) != TYPE_INT or value < 0 or value > 32_503_680_000:
				return null
			return value
	return null


## Which template a code is worded with. Most have one; a code that says
## different things depending on an argument has one per case, named after it.
static func _template_key(code: StringName, args: Dictionary) -> StringName:
	if code == &"protocol_mismatch":
		return &"protocol_mismatch.client_older" if bool(args.get("client_older", false)) \
				else &"protocol_mismatch.server_older"
	return code


static func _compose(code: StringName, args: Dictionary, translate: bool) -> String:
	var spec: Dictionary = ARGS.get(code, {})
	var values := {}
	for name: String in spec:
		values[name] = _display(spec[name], name, args.get(name), translate)
	var text := _fill(_t(str(TEMPLATES.get(_template_key(code, args), "")), translate), values)
	# A ban says when it ends and where to argue about it, but only when it
	# does end and somebody did leave an address — so those are lines of their
	# own rather than blanks inside one template.
	if code == &"banned":
		if int(args.get("until", 0)) > 0:
			text += "\n" + _fill(_t(TEMPLATES[&"banned.until"], translate), values)
		if str(args.get("contact", "")) != "":
			text += "\n" + _fill(_t(TEMPLATES[&"banned.contact"], translate), values)
	return text


static func _display(kind: StringName, name: String, value: Variant,
		translate: bool) -> String:
	match kind:
		NUM:
			var number := float(value) if value != null else 0.0
			return str(int(number)) if is_equal_approx(number, roundf(number)) \
					else String.num(number, 1)
		TEXT:
			var text := str(value) if value != null else ""
			if name == "reason" and (text.strip_edges() == "" or text == NO_REASON):
				return _t(NO_REASON_TEXT, translate)
			return text
		ROLE:
			return _t(str(value).to_upper(), translate)
		DATE:
			return Time.get_datetime_string_from_unix_time(int(value), true)
		BOOL:
			return ""
	return str(value) if value != null else ""


## Substitute `{name}` from `values` in ONE pass. String.format() would rescan
## what it had already inserted, so an argument reading "{server}" would be
## replaced by another argument — harmless today, and exactly the kind of thing
## that stops being harmless.
static func _fill(template: String, values: Dictionary) -> String:
	var out := ""
	var at := 0
	while true:
		var open := template.find("{", at)
		if open < 0:
			break
		var close := template.find("}", open)
		if close < 0:
			break
		var key := template.substr(open + 1, close - open - 1)
		out += template.substr(at, open - at)
		out += str(values[key]) if values.has(key) else template.substr(open, close - open + 1)
		at = close + 1
	return out + template.substr(at)


static func _fallback(packet: Dictionary) -> String:
	var text: Variant = packet.get("text", packet.get("reason"))
	if typeof(text) == TYPE_STRING and String(text).strip_edges() != "":
		return _clean(text, true, MAX_TEXT_LENGTH)
	return _t(UNREADABLE_TEXT, true)


## Control characters out — a line break only where the message is allowed more
## than one line — and the length capped.
static func _clean(text: String, keep_breaks: bool, limit: int) -> String:
	var out := ""
	for i in mini(text.length(), limit):
		var code := text.unicode_at(i)
		if (code >= 32 and code != 127) or (keep_breaks and code == 10):
			out += text[i]
	return out


## Static functions have no `tr()`; the server always wants its own English.
static func _t(text: String, translate: bool) -> String:
	return String(TranslationServer.translate(text)) if translate else text
