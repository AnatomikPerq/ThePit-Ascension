#!/usr/bin/env bash
# Registers new `class_name` scripts without running the editor.
#
#   bash tools/lib/refresh_classes.sh
#
# Run it after adding a script that declares a class_name. The reason it is not
# `godot --import` is in tools/lib/refresh_class_cache.gd: an editor-mode run
# rewrites project.godot, and that loses other writers' edits.
#
# Runs are serialised with a lock directory, because two of them rewriting the
# cache at once would each drop the other's addition. mkdir is the lock: it is
# atomic, and it is there on every shell this repo is used from.
set -u
cd "$(dirname "$0")/../.." || exit 1
source tools/lib/find_godot.sh
GODOT="$(find_godot)" || { echo "refresh_classes: no Godot found — see tools/setup_claude.sh"; exit 1; }

LOCK=".godot/.class_cache.lock"
tries=0
until mkdir "$LOCK" 2>/dev/null; do
	tries=$((tries + 1))
	if [ "$tries" -ge 120 ]; then
		# A minute is far longer than a run takes. Whoever held it is gone.
		echo "refresh_classes: taking over a stale lock"
		break
	fi
	sleep 0.5
done
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

"$GODOT" --headless --path . -s tools/lib/refresh_class_cache.gd 2>&1 \
	| grep -E "^class cache|ERROR" | grep -v "resources still in use at exit" || true
