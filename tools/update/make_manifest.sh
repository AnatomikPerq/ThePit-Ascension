#!/usr/bin/env bash
# Writes and signs one release's manifest. tools/release.sh calls this; see
# tools/update/make_manifest.gd for what it checks before it says yes.
#
#   bash tools/update/make_manifest.sh --version 1.2.0 --build 412 --out <dir> \
#        --pack windows=<file.pck> --pack linux=<file.pck> \
#        [--notes-en <file>] [--notes-ru <file>] [--key <private.key>]
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
source "$HERE/paths.sh"
source "$ROOT/tools/lib/find_godot.sh"
GODOT="$(find_godot)" || { echo "make_manifest: no Godot found — see tools/setup_claude.sh"; exit 1; }

# Every argument that names a file is made absolute here, while the directory
# the command was typed in is still known.
args=()
while [ "$#" -gt 0 ]; do
	# Every option takes a value. One left over is a typo, and `shift 2` on a
	# single argument does not shift — the loop would never end.
	[ "$#" -ge 2 ] || { echo "make_manifest: $1 needs a value"; exit 2; }
	case "$1" in
		--out|--key|--notes-en|--notes-ru)
			args+=("$1" "$(absolute_path "$2")"); shift 2 ;;
		--pack)
			args+=("$1" "${2%%=*}=$(absolute_path "${2#*=}")"); shift 2 ;;
		*)
			args+=("$1" "${2:-}"); shift 2 ;;
	esac
done
"$GODOT" --headless --path "$ROOT" -s tools/update/make_manifest.gd -- "${args[@]}" 2>&1 \
	| grep -E "^make_manifest"
exit "${PIPESTATUS[0]}"
