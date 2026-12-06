extends GdUnitTestSuite
## The updater's judgement, without a network or an exported build.
##
## What is pinned here is everything that decides whether a downloaded file is
## believed and whether a waiting build is run: the manifest's validation, the
## signature, the files on disk, and the launcher's decision table. The parts
## that need a socket are in tools/update_probe; the part that needs a real
## export — is the pack beside the program really replaced, and does the new
## build come up — is tools/update/install_test.sh.

const SCRATCH := "user://update_test"

## One key for the whole suite. Generating RSA is the slow part of every case
## that needs one, and none of them needs its own.
var _key: CryptoKey
var _channel: UpdateChannel


func before() -> void:
	_key = Crypto.new().generate_rsa(2048)
	_channel = UpdateChannel.new()
	_channel.manifest_url = "https://example.invalid/manifest.json"
	_channel.public_key = _key.save_to_string(true)


func before_test() -> void:
	_wipe()


func after() -> void:
	_wipe()


# ── The manifest ────────────────────────────────────────────────────────────
func test_a_well_formed_manifest_is_read() -> void:
	var manifest := UpdateManifest.parse(_manifest_bytes({}))
	assert_str(manifest.problem).is_empty()
	assert_int(manifest.build).is_equal(500)
	assert_str(manifest.version).is_equal("1.2.0")
	assert_str(manifest.engine).is_equal("4.7.1")
	var pack := manifest.pack_for("windows")
	assert_object(pack).is_not_null()
	assert_int(pack.size).is_equal(1234)
	assert_object(manifest.pack_for("amiga")).is_null()


func test_notes_fall_back_to_english() -> void:
	var manifest := UpdateManifest.parse(_manifest_bytes({}))
	assert_str(manifest.notes_for("ru_RU")).is_equal("Новое")
	assert_str(manifest.notes_for("de_DE")).is_equal("New")


func test_a_manifest_that_is_wrong_in_any_one_field_is_refused() -> void:
	# Each entry breaks exactly one thing. The value is what `problem` must say,
	# so a refusal for the WRONG reason — the test passing by accident — fails.
	var broken := {
		"format": [{"format": 2}, "format"],
		"game": [{"game": "somebody.else"}, "game"],
		"version": [{"version": 12}, "version"],
		"build zero": [{"build": 0}, "build"],
		"build fraction": [{"build": 3.5}, "build"],
		"build text": [{"build": "500"}, "build"],
		"engine": [{"engine": "latest"}, "engine"],
		"engine sign": [{"engine": "4.-7"}, "engine"],
		"notes": [{"notes": "New"}, "notes"],
		"packs missing": [{"packs": {}}, "packs"],
		"pack size": [{"packs": {"windows": {"url": "https://x/y", "size": -1,
			"sha256": "0".repeat(64)}}}, "packs"],
		"pack hash": [{"packs": {"windows": {"url": "https://x/y", "size": 5,
			"sha256": "ZZ"}}}, "packs"],
		"pack hash case": [{"packs": {"windows": {"url": "https://x/y", "size": 5,
			"sha256": "A".repeat(64)}}}, "packs"],
	}
	for name: String in broken:
		var manifest := UpdateManifest.parse(_manifest_bytes(broken[name][0]))
		assert_str(manifest.problem).override_failure_message(
			"%s: expected '%s', got '%s'" % [name, broken[name][1], manifest.problem]
		).is_equal(broken[name][1])


func test_things_that_are_not_manifests_at_all() -> void:
	assert_bool(UpdateManifest.parse(PackedByteArray()).is_valid()).is_false()
	assert_bool(UpdateManifest.parse("not json".to_utf8_buffer()).is_valid()).is_false()
	assert_bool(UpdateManifest.parse("[1, 2]".to_utf8_buffer()).is_valid()).is_false()
	var huge := PackedByteArray()
	huge.resize(UpdateManifest.MAX_BYTES + 1)
	assert_bool(UpdateManifest.parse(huge).is_valid()).is_false()


# ── The signature ───────────────────────────────────────────────────────────
func test_a_signature_verifies_only_the_bytes_it_was_made_over() -> void:
	var data := _manifest_bytes({})
	var signature := UpdateVerifier.sign(data, _key)
	assert_bool(UpdateVerifier.signed_by(data, signature, _channel.key())).is_true()

	var altered := data.duplicate()
	altered[altered.size() - 2] ^= 1
	assert_bool(UpdateVerifier.signed_by(altered, signature, _channel.key())).is_false()

	var other := Crypto.new().generate_rsa(2048)
	var stranger := UpdateVerifier.key_from_pem(other.save_to_string(true))
	assert_bool(UpdateVerifier.signed_by(data, signature, stranger)).is_false()
	assert_bool(UpdateVerifier.signed_by(data, signature, null)).is_false()
	assert_bool(UpdateVerifier.signed_by(data, PackedByteArray(), _channel.key())).is_false()


func test_a_signature_survives_being_published_as_text() -> void:
	var signature := UpdateVerifier.sign(_manifest_bytes({}), _key)
	var text := UpdateVerifier.signature_to_text(signature)
	assert_array(UpdateVerifier.signature_from_text(text + "\n")).is_equal(signature)
	# Wrapped at 64 columns, as some tools write base64.
	var wrapped := ""
	for i in range(0, text.length(), 64):
		wrapped += text.substr(i, 64) + "\r\n"
	assert_array(UpdateVerifier.signature_from_text(wrapped)).is_equal(signature)


func test_text_that_is_not_a_signature_decodes_to_nothing() -> void:
	assert_array(UpdateVerifier.signature_from_text("")).is_empty()
	assert_array(UpdateVerifier.signature_from_text("<html>not found</html>")).is_empty()
	assert_array(UpdateVerifier.signature_from_text("A".repeat(5000))).is_empty()


# ── The channel ─────────────────────────────────────────────────────────────
func test_a_channel_without_a_key_is_off() -> void:
	var bare := UpdateChannel.new()
	bare.manifest_url = "https://example.invalid/manifest.json"
	assert_bool(bare.configured()).is_false()
	assert_bool(_channel.configured()).is_true()
	assert_str(_channel.signature_location()).is_equal(
		"https://example.invalid/manifest.json.sig")


func test_only_https_is_fetched_unless_the_probe_says_loopback() -> void:
	assert_bool(_channel.allows("https://github.com/a/b")).is_true()
	assert_bool(_channel.allows("http://github.com/a/b")).is_false()
	assert_bool(_channel.allows("http://127.0.0.1:8000/m")).is_false()
	assert_bool(_channel.allows("file:///etc/passwd")).is_false()
	assert_bool(_channel.allows("https://user@github.com/a")).is_false()
	assert_bool(_channel.allows("")).is_false()

	var local := UpdateChannel.new()
	local.allow_local_http = true
	assert_bool(local.allows("http://127.0.0.1:8000/m")).is_true()
	assert_bool(local.allows("http://localhost:8000/m")).is_true()
	assert_bool(local.allows("http://192.168.1.5:8000/m")).is_false()
	# Starts with a loopback address and goes somewhere else.
	assert_bool(local.allows("http://127.0.0.1:80@elsewhere.example/m")).is_false()
	assert_bool(local.allows("http://127.0.0.1.elsewhere.example/m")).is_false()


# ── What is on disk ─────────────────────────────────────────────────────────
func test_a_committed_download_is_the_staged_build() -> void:
	var store := _store_with_staged(600, "pack-bytes-for-build-600")
	var staged := store.staged(_channel, true)
	assert_object(staged).is_not_null()
	assert_int(staged.build).is_equal(600)
	assert_bool(FileAccess.file_exists(store.part_path())).is_false()


func test_a_pack_that_changed_on_disk_is_not_an_update() -> void:
	var store := _store_with_staged(600, "pack-bytes-for-build-600")
	# Same length, different contents: the shallow look cannot tell, the deep
	# one — the one the launcher takes — can.
	var pack := FileAccess.open(store.pack_path(600), FileAccess.WRITE)
	pack.store_string("PACK-bytes-for-build-600")
	pack = null
	assert_object(store.staged(_channel, false)).is_not_null()
	assert_object(store.staged(_channel, true)).is_null()


func test_a_truncated_pack_is_not_an_update() -> void:
	var store := _store_with_staged(600, "pack-bytes-for-build-600")
	var pack := FileAccess.open(store.pack_path(600), FileAccess.WRITE)
	pack.store_string("pack")
	pack = null
	assert_object(store.staged(_channel, false)).is_null()


func test_a_manifest_edited_on_disk_is_not_an_update() -> void:
	var store := _store_with_staged(600, "pack-bytes-for-build-600")
	var path := store.file(UpdateStore.MANIFEST)
	var text := FileAccess.get_file_as_string(path).replace("600", "601")
	var out := FileAccess.open(path, FileAccess.WRITE)
	out.store_string(text)
	out = null
	assert_object(store.staged(_channel, false)).is_null()


func test_another_key_does_not_accept_what_is_staged() -> void:
	var store := _store_with_staged(600, "pack-bytes-for-build-600")
	var other := UpdateChannel.new()
	other.manifest_url = _channel.manifest_url
	other.public_key = Crypto.new().generate_rsa(2048).save_to_string(true)
	assert_object(store.staged(other, true)).is_null()


func test_forgetting_the_download_leaves_the_notes() -> void:
	var store := _store_with_staged(600, "pack-bytes-for-build-600")
	store.reject(590)
	store.clear_staged()
	assert_object(store.staged(_channel, false)).is_null()
	assert_bool(FileAccess.file_exists(store.pack_path(600))).is_false()
	# What the last install came to is not part of the download.
	assert_int(store.rejected()).is_equal(590)


func test_pruning_keeps_only_the_build_in_use() -> void:
	var store := _store_with_staged(600, "pack-bytes-for-build-600")
	FileAccess.open(store.pack_path(590), FileAccess.WRITE).store_string("old")
	store.prune(600)
	assert_bool(FileAccess.file_exists(store.pack_path(600))).is_true()
	assert_bool(FileAccess.file_exists(store.pack_path(590))).is_false()


func test_probation_counts_starts_and_ends_when_confirmed() -> void:
	var store := _scratch_store()
	assert_that(store.probation()).is_equal(Vector2i.ZERO)
	# Nothing on probation: there is nothing to count against.
	assert_bool(store.note_attempt()).is_false()
	assert_bool(store.begin_probation(600)).is_true()
	assert_that(store.probation()).is_equal(Vector2i(600, 0))
	assert_bool(store.note_attempt()).is_true()
	assert_bool(store.note_attempt()).is_true()
	assert_that(store.probation()).is_equal(Vector2i(600, 2))
	store.confirm()
	assert_that(store.probation()).is_equal(Vector2i.ZERO)


func test_a_count_that_cannot_be_written_says_so() -> void:
	# The review's case: something sits where the note should be, so every
	# write fails. The old code read that back as "no starts yet" for ever.
	var store := _scratch_store()
	DirAccess.make_dir_recursive_absolute(store.file(UpdateStore.PROBATION))
	assert_bool(store.begin_probation(600)).is_false()
	assert_bool(store.note_attempt()).is_false()
	DirAccess.remove_absolute(store.file(UpdateStore.PROBATION))


func test_a_rejected_build_and_a_note_survive_and_the_note_is_read_once() -> void:
	var store := _scratch_store()
	assert_int(store.rejected()).is_equal(0)
	store.reject(600)
	store.leave_note(&"failed")
	assert_int(store.rejected()).is_equal(600)
	assert_that(store.take_note()).is_equal(&"failed")
	assert_that(store.take_note()).is_equal(&"")


# ── Putting a build in place ────────────────────────────────────────────────
func test_installing_swaps_the_pack_and_keeps_the_old_one() -> void:
	var installer := _installer_over("OLD-PACK")
	var source := _scratch_file("incoming.pck", "NEW-PACK")
	assert_bool(installer.possible()).is_true()
	assert_int(installer.install(source, UpdateVerifier.file_sha256(source))).is_equal(OK)
	assert_str(FileAccess.get_file_as_string(installer.target)).is_equal("NEW-PACK")
	assert_bool(installer.can_roll_back()).is_true()
	assert_bool(FileAccess.file_exists(installer.target + UpdateInstaller.NEW_SUFFIX)).is_false()


func test_a_pack_that_is_not_the_signed_one_is_never_put_in_place() -> void:
	var installer := _installer_over("OLD-PACK")
	var source := _scratch_file("incoming.pck", "TAMPERED")
	assert_int(installer.install(source, "ab".repeat(32))).is_equal(ERR_FILE_CORRUPT)
	assert_str(FileAccess.get_file_as_string(installer.target)).is_equal("OLD-PACK")
	assert_bool(installer.can_roll_back()).is_false()
	assert_bool(FileAccess.file_exists(installer.target + UpdateInstaller.NEW_SUFFIX)).is_false()


func test_rolling_back_restores_the_previous_pack() -> void:
	var installer := _installer_over("OLD-PACK")
	var source := _scratch_file("incoming.pck", "NEW-PACK")
	installer.install(source, UpdateVerifier.file_sha256(source))
	assert_int(installer.roll_back()).is_equal(OK)
	assert_str(FileAccess.get_file_as_string(installer.target)).is_equal("OLD-PACK")
	assert_bool(installer.can_roll_back()).is_false()
	# Nothing left over to mistake for a pack later.
	assert_array(DirAccess.get_files_at(SCRATCH)).contains_exactly_in_any_order(
		["game.pck", "incoming.pck"])


func test_once_the_new_build_has_started_there_is_no_way_back_and_none_needed() -> void:
	var installer := _installer_over("OLD-PACK")
	var source := _scratch_file("incoming.pck", "NEW-PACK")
	installer.install(source, UpdateVerifier.file_sha256(source))
	installer.forget_previous()
	assert_bool(installer.can_roll_back()).is_false()
	assert_int(installer.roll_back()).is_equal(ERR_DOES_NOT_EXIST)
	assert_str(FileAccess.get_file_as_string(installer.target)).is_equal("NEW-PACK")


func test_a_build_with_no_pack_beside_it_cannot_install() -> void:
	# A checkout, a suite, an export with the pack inside the program.
	var installer := UpdateInstaller.new()
	installer.target = ""
	assert_bool(installer.possible()).is_false()
	assert_int(installer.install("user://nothing.pck", "ab".repeat(32))).is_equal(ERR_UNAVAILABLE)
	assert_str(UpdateInstaller.installed_pack()).is_empty()


# ── The launcher's decision ─────────────────────────────────────────────────
func test_a_newer_verified_build_is_installed() -> void:
	assert_int(UpdateBoot.decide(_facts({}))).is_equal(UpdateBoot.Action.INSTALL)


func test_nothing_waiting_means_run() -> void:
	assert_int(UpdateBoot.decide(_facts({"staged_build": 0}))).is_equal(UpdateBoot.Action.RUN)


func test_a_checkout_a_test_and_a_server_never_install() -> void:
	for fact: String in ["harness", "console_program"]:
		assert_int(UpdateBoot.decide(_facts({fact: true}))).override_failure_message(
			"%s must simply run" % fact).is_equal(UpdateBoot.Action.RUN)
	assert_int(UpdateBoot.decide(_facts({"release_build": false}))).is_equal(
		UpdateBoot.Action.RUN)
	# Not even to roll back: those processes keep no notes and read none.
	assert_int(UpdateBoot.decide(_facts({"harness": true, "probation_build": 500,
		"attempts": 9, "can_roll_back": true}))).is_equal(UpdateBoot.Action.RUN)


func test_a_game_that_cannot_write_its_own_folder_just_runs() -> void:
	assert_int(UpdateBoot.decide(_facts({"installable": false}))).is_equal(UpdateBoot.Action.RUN)


func test_a_waiting_build_that_is_not_newer_is_dropped() -> void:
	# The player unpacked a newer full build over an old download.
	assert_int(UpdateBoot.decide(_facts({"own_build": 700}))).is_equal(UpdateBoot.Action.DROP)
	assert_int(UpdateBoot.decide(_facts({"own_build": 600}))).is_equal(UpdateBoot.Action.DROP)


func test_a_waiting_build_for_another_engine_is_dropped() -> void:
	assert_int(UpdateBoot.decide(_facts({"staged_engine": "4.8.0"}))).is_equal(
		UpdateBoot.Action.DROP)


func test_a_build_on_probation_runs_until_its_starts_run_out() -> void:
	var fresh := {"own_build": 600, "probation_build": 600, "can_roll_back": true}
	for starts in UpdateBoot.MAX_ATTEMPTS:
		var facts := fresh.duplicate()
		facts["attempts"] = starts
		assert_int(UpdateBoot.decide(_facts(facts))).override_failure_message(
			"start %d of a new build must run" % (starts + 1)).is_equal(UpdateBoot.Action.RUN)
	fresh["attempts"] = UpdateBoot.MAX_ATTEMPTS
	assert_int(UpdateBoot.decide(_facts(fresh))).is_equal(UpdateBoot.Action.ROLL_BACK)


func test_a_start_that_could_not_be_counted_rolls_back_at_once() -> void:
	# The count is what makes a broken build's restarts finite. One that cannot
	# be counted is not given the benefit of the doubt.
	assert_int(UpdateBoot.decide(_facts({"own_build": 600, "probation_build": 600,
		"can_roll_back": true, "counted": false}))).is_equal(UpdateBoot.Action.ROLL_BACK)


func test_with_nothing_to_go_back_to_a_build_on_probation_runs() -> void:
	assert_int(UpdateBoot.decide(_facts({"own_build": 600, "probation_build": 600,
		"attempts": 9, "can_roll_back": false}))).is_equal(UpdateBoot.Action.RUN)


func test_notes_about_another_build_never_start_a_second_install() -> void:
	# The swap did not take: the notes say 600 was installed, and the build that
	# came up is still 500 with 600 waiting. Installing again here is the loop.
	assert_int(UpdateBoot.decide(_facts({"probation_build": 600}))).is_equal(
		UpdateBoot.Action.DROP)


func test_the_shipped_channel_asks_over_https_and_is_not_a_probe_channel() -> void:
	var shipped := UpdateBoot.channel()
	assert_object(shipped).is_not_null()
	assert_bool(shipped.allow_local_http).is_false()
	assert_bool(shipped.allows(shipped.manifest_url)).is_true()
	assert_bool(shipped.allows(shipped.signature_location())).is_true()


func test_a_test_run_never_checks_on_its_own() -> void:
	# Told it is a released build with a channel, and still no: the harness gate
	# alone. Without the arguments this passed for three reasons and proved none.
	assert_bool(UpdateClient.wanted_here(true, true)).is_false()
	assert_bool(UpdateClient.wanted_here()).is_false()


# ── Helpers ─────────────────────────────────────────────────────────────────
func _manifest_dict(overrides: Dictionary) -> Dictionary:
	var data := {
		"format": 1,
		"game": String(NetProtocol.GAME_ID),
		"version": "1.2.0",
		"build": 500,
		"engine": "4.7.1",
		"page": "https://example.invalid/release",
		"notes": {"en": "New", "ru": "Новое"},
		"packs": {
			"windows": {"url": "https://example.invalid/w.pck", "size": 1234,
				"sha256": "ab".repeat(32)},
		},
	}
	data.merge(overrides, true)
	return data


func _manifest_bytes(overrides: Dictionary) -> PackedByteArray:
	return JSON.stringify(_manifest_dict(overrides)).to_utf8_buffer()


## A store in the scratch folder holding a properly signed build whose pack is
## `contents`, for whatever platform this suite is running on.
func _store_with_staged(build: int, contents: String) -> UpdateStore:
	var store := UpdateStore.new()
	store.root = SCRATCH
	assert_int(store.prepare()).is_equal(OK)
	var part := FileAccess.open(store.part_path(), FileAccess.WRITE)
	part.store_string(contents)
	part = null
	var bytes := _manifest_bytes({
		"build": build,
		"packs": {UpdateManifest.platform(): {
			"url": "https://example.invalid/pack.pck",
			"size": contents.to_utf8_buffer().size(),
			"sha256": UpdateVerifier.file_sha256(store.part_path()),
		}},
	})
	assert_int(store.commit(build, bytes, UpdateVerifier.sign(bytes, _key))).is_equal(OK)
	return store


func _facts(overrides: Dictionary) -> UpdateBoot.Facts:
	var facts := UpdateBoot.Facts.new()
	facts.release_build = true
	facts.own_build = 500
	facts.staged_build = 600
	facts.staged_engine = "4.7.1"
	facts.running_engine = "4.7.1"
	facts.installable = true
	for key: String in overrides:
		facts.set(key, overrides[key])
	return facts


func _scratch_store() -> UpdateStore:
	var store := UpdateStore.new()
	store.root = SCRATCH
	DirAccess.make_dir_recursive_absolute(SCRATCH)
	return store


func _scratch_file(name: String, contents: String) -> String:
	DirAccess.make_dir_recursive_absolute(SCRATCH)
	var path := SCRATCH.path_join(name)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(contents)
	return path


## An installer aimed at a scratch "installed pack" holding `contents`.
func _installer_over(contents: String) -> UpdateInstaller:
	var installer := UpdateInstaller.new()
	installer.target = ProjectSettings.globalize_path(_scratch_file("game.pck", contents))
	return installer


func _wipe() -> void:
	if not DirAccess.dir_exists_absolute(SCRATCH):
		return
	for name in DirAccess.get_files_at(SCRATCH):
		DirAccess.remove_absolute(SCRATCH.path_join(name))
	DirAccess.remove_absolute(SCRATCH)
