class_name RunStore
extends RefCounted
## The run reports this directory has been sent: one line of JSON per run, in a
## file per month, under `<storage>/runs/`.
##
## **What a line is, and is not.** Exactly `RunReport.to_dict()` — the canonical
## form, re-written from what was parsed, never the bytes that arrived — plus
## `day`, the UTC date it arrived. Not the address it came from, not the time of
## day, not a header. The address is used by PitDirectory for the rate limit,
## in memory, and never reaches this class at all: it cannot write down what it
## is never given.
##
## **Why appending and not JsonFile.** Every other file the operator's side
## keeps is small and rewritten whole, atomically, and that is right for them.
## This one only grows, and rewriting a month of reports to add one line would
## make each report cost the whole file — and widen the window a crash can hit
## from one line to everything. So it is append-only: a report is one write at
## the end, existing bytes are never touched, and the worst a crash can do is
## leave the line it was writing half-finished.
##
## That half-line is then dealt with twice, so it is never anybody's problem:
## the next append notices the file does not end in a newline and starts on a
## fresh line, so the torn line stays one torn line instead of swallowing the
## next good one; and the reader (RunStats) skips any line that is not a report
## and says how many it skipped. Nothing ever tries to repair the torn line in
## place — repairing means rewriting, and rewriting is the risk this avoids.

const FOLDER := "runs"
const PREFIX := "runs-"
const SUFFIX := ".jsonl"
## What `append` returns when the ceiling would be passed.
const FULL := "full"

var folder: String = ""
## Ceiling on all the report files together.
var max_bytes: int = 256 * 1024 * 1024

## Bytes on disk, measured at `open` and kept up to date by `append`, so the
## ceiling costs nothing per report.
var _bytes: int = 0


func open(storage_dir: String) -> void:
	folder = storage_dir.path_join(FOLDER)
	_bytes = _measure()


## Today, as a report is stamped with it: the UTC date, and nothing finer.
static func today() -> String:
	return Time.get_date_string_from_system(true)


func file_for(day: String) -> String:
	return folder.path_join("%s%s%s" % [PREFIX, day.substr(0, 7), SUFFIX])


## The line a report is stored as, without its newline.
static func line_for(report: RunReport, day: String) -> String:
	var row := report.to_dict()
	row["day"] = day
	return JSON.stringify(row)


## Store one report. "" when it is on disk, FULL past the ceiling, or a
## sentence for the operator when the disk refused.
func append(report: RunReport, day: String) -> String:
	if folder == "":
		return "no storage folder"
	var text := line_for(report, day) + "\n"
	# +1 for the newline a torn last line might need; the ceiling is a ceiling.
	if _bytes + text.to_utf8_buffer().size() + 1 > max_bytes:
		return FULL
	DirAccess.make_dir_recursive_absolute(folder)
	var path := file_for(day)
	var file: FileAccess
	if FileAccess.file_exists(path):
		file = FileAccess.open(path, FileAccess.READ_WRITE)
	else:
		file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return "%s: %s" % [path.get_file(), error_string(FileAccess.get_open_error())]
	var length := file.get_length()
	if length > 0:
		file.seek(length - 1)
		if file.get_8() != 0x0A:
			text = "\n" + text
	file.seek_end()
	var ok := file.store_string(text)
	file.flush()
	file.close()
	_bytes += text.to_utf8_buffer().size()
	return "" if ok else "%s: the write failed" % path.get_file()


func bytes_used() -> int:
	return _bytes


func files() -> PackedStringArray:
	return RunStats.files_in(folder) if folder != "" else PackedStringArray()


## Delete every report. Returns how many files went. There is no way to delete
## one person's, because nothing in a report says whose it is.
func delete_all() -> int:
	var gone := 0
	for path in files():
		if DirAccess.remove_absolute(path) == OK:
			gone += 1
	_bytes = _measure()
	return gone


## For the `runs` command: everything stored, and this month on its own.
func summary(day: String) -> Dictionary:
	var everything := RunStats.new()
	for path in files():
		everything.read_file(path)
	var month := RunStats.new()
	if FileAccess.file_exists(file_for(day)):
		month.read_file(file_for(day))
	return {"all": everything, "month": month, "bytes": _bytes}


func _measure() -> int:
	var total := 0
	for path in files():
		var file := FileAccess.open(path, FileAccess.READ)
		if file != null:
			total += file.get_length()
	return total
