#!/usr/bin/env bash
# Makes the key pair releases are signed with. Once, for the life of the
# project — read tools/update/make_keys.gd before running it.
#
#   bash tools/update/make_keys.sh ~/.thepit/update_signing.key [--replace]
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
source "$HERE/paths.sh"
source "$ROOT/tools/lib/find_godot.sh"
GODOT="$(find_godot)" || { echo "make_keys: no Godot found — see tools/setup_claude.sh"; exit 1; }

args=()
for arg in "$@"; do
	case "$arg" in
		--*) args+=("$arg") ;;
		*) args+=("$(absolute_path "$arg")") ;;
	esac
done
"$GODOT" --headless --path "$ROOT" -s tools/update/make_keys.gd -- "${args[@]}" 2>&1 \
	| grep -E "^make_keys"
status="${PIPESTATUS[0]}"
# The engine writes the key with whatever permissions a new file gets, which on
# Linux and macOS is readable by everybody on the machine.
for arg in "${args[@]}"; do
	case "$arg" in
		*.key) [ -f "$arg" ] && chmod 600 "$arg" 2>/dev/null ;;
	esac
done
exit "$status"
