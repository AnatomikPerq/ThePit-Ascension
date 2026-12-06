extends GdUnitTestSuite
## What a run report may contain, and what the server will take.
##
## The report is the answer to "what does the game collect", so this suite is
## the answer's proof: the canonical form has exactly the fields listed here,
## every field is refused when it is the wrong type or out of range, and there
## is no field that can carry a sentence. A new field cannot be added without
## changing `FIELDS` below — which is the point at which somebody has to decide
## that it is all right to collect.

## Every key a report has. Anything not here is not sent and not stored.
const FIELDS: Array[String] = [
	"format", "game", "build", "version", "content", "mode", "players", "character",
	"seed", "device", "outcome", "cause", "level", "level_count", "ascent", "hearts",
	"max_hearts", "score", "kills", "max_combo", "ticks", "upgrades", "offered",
	"hurt_by",
]


func test_a_report_survives_the_wire_unchanged() -> void:
	var sent := _report()
	assert_str(sent.check()).is_empty()
	var read := RunReport.parse(sent.to_bytes())
	assert_str(read.problem).is_empty()
	assert_dict(read.to_dict()).is_equal(sent.to_dict())


func test_the_canonical_form_has_exactly_the_listed_fields() -> void:
	var keys: Array = _report().to_dict().keys()
	keys.sort()
	var wanted := FIELDS.duplicate()
	wanted.sort()
	assert_array(keys).is_equal(wanted)


func test_an_unknown_field_is_dropped_not_stored() -> void:
	var data := _report().to_dict()
	data["player_name"] = "somebody"
	data["address"] = "203.0.113.7"
	var read := RunReport.parse(JSON.stringify(data).to_utf8_buffer())
	assert_str(read.problem).is_empty()
	assert_bool(read.to_dict().has("player_name")).is_false()
	assert_bool(read.to_dict().has("address")).is_false()


func test_a_report_wrong_in_any_one_field_is_refused() -> void:
	# Each entry breaks exactly one thing; the value is what `problem` must say,
	# so a refusal for the wrong reason fails too.
	var broken := {
		"format": [{"format": 2}, "format"],
		"another game": [{"game": "somebody.else"}, "game"],
		"a dev build": [{"build": 0}, "build"],
		"build as text": [{"build": "412"}, "build"],
		"version with a space": [{"version": "1.2 beta"}, "version"],
		"content too short": [{"content": "abc"}, "content"],
		"content not hex": [{"content": "zzzzzzzzzzzz"}, "content"],
		"mode": [{"mode": "deathmatch"}, "mode"],
		"players": [{"players": 0}, "players"],
		"character with capitals": [{"character": "Cyn"}, "character"],
		"seed as a number": [{"seed": 12345}, "seed"],
		"seed with a sign": [{"seed": "-5"}, "seed"],
		"device": [{"device": "wheel"}, "device"],
		"outcome": [{"outcome": "bored"}, "outcome"],
		"level past the top": [{"level": 9, "level_count": 8}, "level"],
		"ascent past one": [{"ascent": 1.5}, "ascent"],
		"more hearts than she has": [{"hearts": 6, "max_hearts": 5}, "hearts"],
		"negative score": [{"score": -1}, "score"],
		"fractional kills": [{"kills": 2.5}, "kills"],
		"a run longer than a day": [{"ticks": 120 * 86400 + 1}, "ticks"],
		"upgrades not a list": [{"upgrades": "air_dash"}, "upgrades"],
		"a menu missing": [{"offered": [["tessa_sword", "tessa_gun"]]}, "offered"],
		"taken what was not offered": [
			{"offered": [["tessa_gun", "air_dash"], ["air_dash"]]}, "offered"],
		"a menu that is not a list": [{"offered": ["tessa_sword", "air_dash"]}, "offered"],
		"a menu with a sentence in it": [
			{"offered": [["tessa_sword", "Ivan Petrov"], ["air_dash"]]}, "offered"],
		"hurt_by a count of zero": [{"hurt_by": {"golem": 0}}, "hurt_by"],
	}
	for name: String in broken:
		var data := _report().to_dict()
		data.merge(broken[name][0], true)
		var read := RunReport.parse(JSON.stringify(data).to_utf8_buffer())
		assert_str(read.problem).override_failure_message(
			"%s: expected '%s', got '%s'" % [name, broken[name][1], read.problem]
		).is_equal(broken[name][1])


func test_no_field_can_carry_a_sentence() -> void:
	# The fields that are strings, each given something a person might type.
	# Whatever the field, text with a space, a capital, punctuation or a letter
	# outside the alphabet is refused — so nothing can ride along in one.
	var smuggled := "Ivan Petrov, 12 Main St"
	for field: String in ["character", "cause", "content", "seed", "mode", "device", "outcome"]:
		var data := _report().to_dict()
		data[field] = smuggled
		assert_bool(RunReport.parse(JSON.stringify(data).to_utf8_buffer()).is_valid()) \
			.override_failure_message("%s accepted free text" % field).is_false()
	for sneaky: Variant in [[smuggled], ["air_dash", "имя"]]:
		var data := _report().to_dict()
		data["upgrades"] = sneaky
		assert_bool(RunReport.parse(JSON.stringify(data).to_utf8_buffer()).is_valid()).is_false()
	var data := _report().to_dict()
	data["hurt_by"] = {smuggled: 1}
	assert_bool(RunReport.parse(JSON.stringify(data).to_utf8_buffer()).is_valid()).is_false()


func test_lists_have_a_ceiling() -> void:
	var data := _report().to_dict()
	var many: Array = []
	for i in RunReport.MAX_UPGRADES + 1:
		many.append("upgrade_%d" % i)
	data["upgrades"] = many
	assert_str(RunReport.parse(JSON.stringify(data).to_utf8_buffer()).problem).is_equal("upgrades")

	data = _report().to_dict()
	var wide: Array = ["tessa_sword"]
	for i in RunReport.MAX_OFFERED:
		wide.append("choice_%d" % i)
	data["offered"] = [wide, ["air_dash"]]
	assert_str(RunReport.parse(JSON.stringify(data).to_utf8_buffer()).problem).is_equal("offered")

	data = _report().to_dict()
	var causes := {}
	for i in RunReport.MAX_CAUSES + 1:
		causes["cause_%d" % i] = 1
	data["hurt_by"] = causes
	assert_str(RunReport.parse(JSON.stringify(data).to_utf8_buffer()).problem).is_equal("hurt_by")


func test_things_that_are_not_reports_at_all() -> void:
	assert_bool(RunReport.parse(PackedByteArray()).is_valid()).is_false()
	assert_bool(RunReport.parse("not json".to_utf8_buffer()).is_valid()).is_false()
	assert_bool(RunReport.parse("[1, 2]".to_utf8_buffer()).is_valid()).is_false()
	var huge := PackedByteArray()
	huge.resize(RunReport.MAX_BYTES + 1)
	assert_str(RunReport.parse(huge).problem).is_equal("size")


func test_a_seed_larger_than_a_float_can_hold_is_kept_exactly() -> void:
	var report := _report()
	report.world_seed = "9223372036854775807"
	assert_str(RunReport.parse(report.to_bytes()).world_seed).is_equal("9223372036854775807")


func test_a_test_run_is_never_somewhere_telemetry_can_be_sent_from() -> void:
	# Told it is a released build with somewhere to report to, and still no:
	# the harness gate alone.
	assert_bool(RunTelemetry.available(true, true)).is_false()
	assert_bool(RunTelemetry.available()).is_false()


func test_a_report_only_ever_goes_to_an_https_address() -> void:
	var shipped := DirectoryDef.shipped()
	var endpoint := RunTelemetry.endpoint()
	if shipped.enabled and DirectoryDef.resolve().begins_with("https://"):
		assert_str(endpoint).starts_with("https://")
		assert_str(endpoint).ends_with(RunTelemetry.PATH)
	else:
		assert_str(endpoint).is_empty()


func _report() -> RunReport:
	var report := RunReport.new()
	report.build = 412
	report.version = "1.2.0"
	report.content = "0123456789ab"
	report.mode = "coop"
	report.players = 3
	report.character = "tessa"
	report.world_seed = "20260728"
	report.device = "pad"
	report.outcome = "died"
	report.cause = "spitter"
	report.level = 6
	report.level_count = 8
	report.ascent = 0.71
	report.hearts = 0
	report.max_hearts = 1
	report.score = 4250
	report.kills = 31
	report.max_combo = 7
	report.ticks = 54000
	report.upgrades = PackedStringArray(["tessa_sword", "air_dash"])
	# The first was a choice of three; the second was handed over: the only one left.
	report.offered = [
		PackedStringArray(["tessa_sword", "tessa_gun", "air_dash"]),
		PackedStringArray(["air_dash"]),
	]
	report.hurt_by = {"spitter": 1}
	return report
