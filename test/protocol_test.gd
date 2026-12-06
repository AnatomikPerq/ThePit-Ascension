extends GdUnitTestSuite
## The check that stops a dedicated server being left running across a game
## update.
##
## A server is a process that stays up for weeks. When the game changes and the
## server does not, the client rebuilds a *different* pit from the same seed and
## falls through geometry the server does not have — and nothing anywhere says
## why. So the two sides state their build in the first packet either sends, and
## a mismatch is refused with a sentence naming which side is stale.
##
## `tools/run_tests.sh` regenerates the fingerprint on every run and says out
## loud when it moved. This suite pins the parts of that machinery that a change
## could quietly break.


func test_the_build_has_a_content_fingerprint() -> void:
	assert_str(NetProtocol.content_hash()) \
		.override_failure_message(
			"no content fingerprint — run: godot --headless --path . -s "
			+ "tools/build_protocol_stamp.gd") \
		.is_not_empty()
	assert_int(NetProtocol.content_hash().length()) \
		.override_failure_message("a SHA-256 hex digest is 64 characters").is_equal(64)


func test_the_stamp_records_what_it_was_made_from() -> void:
	var stamp: ProtocolStamp = load(NetProtocol.STAMP_PATH)
	assert_object(stamp).is_not_null()
	assert_int(stamp.file_count) \
		.override_failure_message("the fingerprint covers suspiciously few files") \
		.is_greater(40)
	assert_array(Array(stamp.sources)).is_not_empty()


func test_two_builds_that_agree_are_allowed_to_play() -> void:
	assert_bool(NetProtocol.incompatibility(NetProtocol.VERSION,
		NetProtocol.content_hash(), NetProtocol.GAME_ID, true).is_empty()).is_true()
	assert_bool(NetProtocol.incompatibility(NetProtocol.VERSION,
		NetProtocol.content_hash(), NetProtocol.GAME_ID, false).is_empty()).is_true()


## The message has to name which side is behind. "The server is older" is
## something a player can act on; "version mismatch" is not. It does so twice:
## in the English the checking side logs, and in `client_older`, which is what
## the client words — and what the updater reads to decide whether updating
## THIS game would help.
func test_an_older_server_is_named_as_the_older_one() -> void:
	var told := NetProtocol.incompatibility(NetProtocol.VERSION - 1,
		NetProtocol.content_hash(), NetProtocol.GAME_ID, true)
	assert_str(NetText.english(told)).contains("PROTOCOL MISMATCH")
	assert_str(NetText.english(told)).contains("SERVER IS OLDER")
	assert_str(str(told.get("code"))).is_equal("protocol_mismatch")
	assert_bool(bool(told["args"]["client_older"])).is_false()
	assert_int(int(told["args"]["server"])).is_equal(NetProtocol.VERSION - 1)
	assert_int(int(told["args"]["client"])).is_equal(NetProtocol.VERSION)


func test_an_older_client_is_named_as_the_older_one() -> void:
	var told := NetProtocol.incompatibility(NetProtocol.VERSION - 1,
		NetProtocol.content_hash(), NetProtocol.GAME_ID, false)
	assert_str(NetText.english(told)).contains("CLIENT IS OLDER")
	assert_str(str(told.get("code"))).is_equal("protocol_mismatch")
	assert_bool(bool(told["args"]["client_older"])).is_true()
	assert_int(int(told["args"]["client"])).is_equal(NetProtocol.VERSION - 1)


## A client checking a NEWER server is the older side, from its own chair.
func test_a_newer_server_makes_the_client_the_older_one() -> void:
	var told := NetProtocol.incompatibility(NetProtocol.VERSION + 1,
		NetProtocol.content_hash(), NetProtocol.GAME_ID, true)
	assert_bool(bool(told["args"]["client_older"])).is_true()


## The whole point: same protocol, different content, and the refusal says to
## rebuild the server rather than leaving anybody to guess.
func test_different_content_is_refused_and_says_to_rebuild_the_server() -> void:
	var theirs := "0000000000000000000000000000000000000000000000000000000000000000"
	var told := NetProtocol.incompatibility(NetProtocol.VERSION, theirs,
		NetProtocol.GAME_ID, true)
	assert_str(NetText.english(told)).contains("CONTENT MISMATCH")
	assert_str(NetText.english(told)).contains("SERVER MUST BE REBUILT")
	assert_str(str(told.get("code"))).is_equal("content_mismatch")
	# From a client's chair: the server is the one with the zeroes.
	assert_str(str(told["args"]["server"])).is_equal(theirs.substr(0, 12))
	assert_str(str(told["args"]["client"])).is_equal(NetProtocol.content_hash().substr(0, 12))
	# Which side is newer cannot be known from two hashes, so it is not claimed.
	assert_bool((told["args"] as Dictionary).has("client_older")).is_false()


func test_another_game_on_the_same_port_is_refused() -> void:
	var told := NetProtocol.incompatibility(NetProtocol.VERSION,
		NetProtocol.content_hash(), &"something.else", true)
	assert_str(str(told.get("code"))).is_equal("wrong_game")


## Every refusal the check produces is something the client can word: a known
## code, with arguments that pass the client's own checks.
func test_every_incompatibility_is_a_message_the_client_can_word() -> void:
	var cases := [
		NetProtocol.incompatibility(NetProtocol.VERSION - 1, "x", NetProtocol.GAME_ID, true),
		NetProtocol.incompatibility(NetProtocol.VERSION + 1, "x", NetProtocol.GAME_ID, false),
		NetProtocol.incompatibility(NetProtocol.VERSION, "f".repeat(64),
			NetProtocol.GAME_ID, false),
		NetProtocol.incompatibility(NetProtocol.VERSION, "", NetProtocol.GAME_ID, true),
		NetProtocol.incompatibility(NetProtocol.VERSION, "x", &"other", true),
	]
	for told: Dictionary in cases:
		var code := NetText.code_of(told)
		assert_str(String(code)).is_not_empty()
		assert_bool(NetText.checked_args(code, told.get("args")) != null).is_true()


## A refusal crosses as `code` + `args`, with the English kept under `reason` —
## the key it has always had, so a client one protocol behind still reads why.
func test_a_refusal_survives_the_handshake_encoding() -> void:
	var refusal := NetText.make(&"name_length", {"min": 3, "max": 16})
	var got := NetProtocol.decode(NetProtocol.encode({"t": NetProtocol.MSG_DENY,
		"reason": NetText.english(refusal), "code": refusal["code"],
		"args": refusal["args"]}))
	assert_str(str(got.get("reason"))).is_equal("NAMES ARE BETWEEN 3 AND 16 CHARACTERS")
	assert_str(String(NetText.code_of(got))).is_equal("name_length")
	assert_bool(NetText.checked_args(&"name_length", got.get("args")) != null).is_true()


# ── Encoding ────────────────────────────────────────────────────────────────
func test_a_handshake_message_survives_a_round_trip() -> void:
	var sent := {
		"t": NetProtocol.MSG_IDENT,
		"proto": NetProtocol.VERSION,
		"name": "somebody",
		"nonce": NetCrypto.new_nonce(),
	}
	var got := NetProtocol.decode(NetProtocol.encode(sent))
	assert_str(str(got.get("t", ""))).is_equal(String(NetProtocol.MSG_IDENT))
	assert_int(int(got.get("proto", 0))).is_equal(NetProtocol.VERSION)
	assert_bool(NetCrypto.equal(got.get("nonce"), sent["nonce"])).is_true()


## Everything a stranger can send before authenticating goes through `decode`.
## It answers "not one of ours" rather than throwing — and it does so from the
## HEADER, without letting the engine's decoder near the bytes, because that
## decoder pushes an error for malformed input and an unauthenticated stranger
## must not be able to fill an operator's log by sending noise at the port.
func test_rubbish_decodes_to_nothing_rather_than_failing() -> void:
	assert_bool(NetProtocol.decode(PackedByteArray()).is_empty()).is_true()
	assert_bool(NetProtocol.decode(PackedByteArray([1, 2, 3])).is_empty()).is_true()
	# Four bytes of noise: a leading type field that is not a dictionary.
	assert_bool(NetProtocol.decode(PackedByteArray([9, 9, 9, 9])).is_empty()).is_true()
	# Well-formed, but not a dictionary at all.
	assert_bool(NetProtocol.decode(var_to_bytes("hello")).is_empty()).is_true()
	assert_bool(NetProtocol.decode(var_to_bytes(42)).is_empty()).is_true()
	# A dictionary with no type field is not a message.
	assert_bool(NetProtocol.decode(NetProtocol.encode({"x": 1})).is_empty()).is_true()


func test_an_oversized_payload_is_refused_before_it_is_decoded() -> void:
	var huge := PackedByteArray()
	huge.resize(NetProtocol.MAX_AUTH_BYTES + 1)
	assert_bool(NetProtocol.decode(huge).is_empty()).is_true()


## Both ends must use the same ENet compression or no connection ever forms — no
## error, no log line, just a client stuck on "contacting…". It lives in the
## protocol for that reason, and this pins that it is not a per-machine choice.
func test_the_transport_is_a_protocol_constant() -> void:
	assert_int(NetProtocol.COMPRESSION).is_equal(ENetConnection.COMPRESS_RANGE_CODER)
