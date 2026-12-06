extends SceneTree
## What the run reports a directory received say about the pit, in plain text:
##
##   godot --headless --path . -s tools/telemetry_report.gd -- <folder> \
##         [--build N] [--content <12 hex>] [--mode solo|coop|race]
##
## <folder> is the directory's `runs/` folder, or wherever its `runs-*.jsonl`
## files were copied to. Nothing here talks to a directory: the files are the
## interface, so reading them needs neither the service running nor access to
## the machine it runs on.
##
## Filter by build or content before comparing numbers. Two builds with
## different content are different pits, and a month that spans an update
## averages two games into one that never existed.
##
## The arithmetic is RunStats, where a suite can reach it; this file only reads
## the command line and prints.


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var stats := RunStats.new()
	var folder := ""
	var index := 0
	while index < args.size():
		var arg := args[index]
		var value := args[index + 1] if index + 1 < args.size() else ""
		match arg:
			"--build":
				stats.build_filter = maxi(int(value), 0)
				index += 1
			"--content":
				stats.content_filter = value.to_lower()
				index += 1
			"--mode":
				stats.mode_filter = value.to_lower()
				index += 1
			_:
				folder = arg
		index += 1
	if folder == "" or not DirAccess.dir_exists_absolute(folder):
		printerr("usage: godot --headless --path . -s tools/telemetry_report.gd -- <folder> "
			+ "[--build N] [--content <12 hex>] [--mode solo|coop|race]")
		if folder != "":
			printerr("no such folder: %s" % folder)
		quit(2)
		return
	stats.read_folder(folder)
	if stats.files == 0:
		printerr("no runs-*.jsonl files in %s" % folder)
	print(stats.render())
	quit(0)
