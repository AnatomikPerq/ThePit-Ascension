#!/usr/bin/env bash
# Start a built artifact, let it run, and READ WHAT IT SAID.
#
# Sourced by tools/release.sh, and runnable on its own against anything already
# built — a pack somebody hands you, a binary off the home server:
#
#   bash tools/release/boot_check.sh game      <log> <sandbox> <binary> [engine args...]
#   bash tools/release/boot_check.sh server    <log> <sandbox> <binary> [engine args...]
#   bash tools/release/boot_check.sh directory <log> <sandbox> <binary> [engine args...]
#
# e.g. a Linux pack checked from Windows with the stock editor binary:
#
#   bash tools/release/boot_check.sh game build/x.log build/sb "$GODOT" --main-pack ThePit-linux-b42.pck
#
# Why this exists: a release once booted, looked fine, and wrote an error to its
# log on every frame. Exit code 0, a window, a menu — and a log nobody opened.
# "It started" is not a check. "It started and said nothing alarming" is.
#
# Every run gets its own sandbox: APPDATA, HOME and the XDG dirs point into it,
# so the artifact writes its user:// log, settings and save THERE and not into
# the developer's own profile — the same rule as Harness.path_for() (CLAUDE.md
# §4: a probe never writes the player's files). It also means the user:// log
# is somewhere we know to read.

# Seconds a server is left running before it is told `stop` on its console.
BOOT_SERVER_SECONDS="${BOOT_SERVER_SECONDS:-8}"
# Main-loop iterations the game runs before --quit-after ends it. The game is
# capped at 144 fps, so this is about six seconds of menu.
BOOT_GAME_FRAMES="${BOOT_GAME_FRAMES:-900}"
# Hard ceiling on any one boot. Hitting it is a failure: the thing did not stop.
BOOT_TIMEOUT="${BOOT_TIMEOUT:-90}"
# Ports for the server and the directory. Off the defaults AND off the probes'
# 259xx, so a release can be checked while somebody else's probe is running.
BOOT_SERVER_PORT="${BOOT_SERVER_PORT:-26901}"
BOOT_DIRECTORY_PORT="${BOOT_DIRECTORY_PORT:-26902}"
# ERROR lines that are known debts rather than news. Read the file before adding
# to it.
BOOT_KNOWN_ERRORS="${BOOT_KNOWN_ERRORS:-$(dirname "${BASH_SOURCE[0]}")/known_boot_errors.txt}"
# After a check: the tolerated lines it saw, if any.
BOOT_TOLERATED=""

# A path a Windows program can read. Git Bash only rewrites /c/... in a bare
# argument; `--data=/c/...` or a value inside --set would reach the program raw.
_bc_native() {
	if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s\n' "$1"; fi
}

# boot_check <kind> <log> <sandbox> <command...>
# Returns 0 when the artifact booted, stopped by itself, and logged no error.
# On failure prints why — and the first offending lines — to stderr.
boot_check() {
	local kind="$1" log="$2" sandbox="$3"
	shift 3
	rm -rf "$sandbox"
	mkdir -p "$sandbox/home" "$sandbox/appdata" "$sandbox/localappdata" "$sandbox/data"
	local sb
	sb="$(_bc_native "$sandbox")"
	local envs=(
		"HOME=$sb/home"
		"APPDATA=$sb/appdata"
		"LOCALAPPDATA=$sb/localappdata"
		"XDG_DATA_HOME=$sb/home/.local/share"
		"XDG_CONFIG_HOME=$sb/home/.config"
		"XDG_CACHE_HOME=$sb/home/.cache"
	)

	local rc expect=""
	case "$kind" in
	game)
		env "${envs[@]}" timeout "$BOOT_TIMEOUT" "$@" --headless --quit-after "$BOOT_GAME_FRAMES" \
			</dev/null >"$log" 2>&1
		rc=$?
		;;
	server)
		# No --server flag on purpose: a server export must be a server because
		# of the `dedicated_server` feature baked into it, and passing the flag
		# would hide a preset that lost it. The marker below catches that case —
		# without the feature this binary would boot the game's menu instead.
		(sleep "$BOOT_SERVER_SECONDS"; printf 'stop\n') \
			| env "${envs[@]}" timeout "$BOOT_TIMEOUT" "$@" --headless -- \
				--data "$sb/data" --port "$BOOT_SERVER_PORT" \
				--set directory/lan_beacon=false --set log/colour=false \
				>"$log" 2>&1
		rc=$?
		expect="listening on "
		;;
	directory)
		(sleep "$BOOT_SERVER_SECONDS"; printf 'stop\n') \
			| env "${envs[@]}" timeout "$BOOT_TIMEOUT" "$@" --headless -- --directory \
				--data "$sb/data" --port "$BOOT_DIRECTORY_PORT" --set log/colour=false \
				>"$log" 2>&1
		rc=$?
		expect="listening on http://"
		;;
	*)
		printf 'boot_check: unknown kind "%s" (game, server, directory)\n' "$kind" >&2
		return 2
		;;
	esac

	# Everything it wrote, not just stdout: the user:// godot.log in the sandbox,
	# and the server's own log under --data. Each can carry lines the other lost —
	# the Windows game is a GUI-subsystem exe whose stdout only exists because it
	# is redirected here.
	local all="$sandbox/all-output.txt"
	{
		cat "$log"
		find "$sandbox" -name '*.log' -type f -exec cat {} + 2>/dev/null
	} >"$all"

	local problems=()
	if [ "$rc" -eq 124 ]; then
		problems+=("did not exit within ${BOOT_TIMEOUT}s (exit 124) — hung, or ignored its quit")
	elif [ "$rc" -ne 0 ]; then
		problems+=("exited with code $rc")
	fi
	if [ -n "$expect" ] && ! grep -qF "$expect" "$all"; then
		problems+=("never logged \"$expect\" — it did not come up as a $kind")
	fi
	# Godot's own `ERROR:` / `SCRIPT ERROR:` / `USER ERROR:`, and the server
	# logger's ERROR level. Upper case only: "error" in lower case is ordinary
	# prose in a settings description.
	local errors
	errors="$(grep -E '(^|[^[:alnum:]_])(SCRIPT ERROR|USER ERROR|ERROR)([^[:alnum:]_]|$)' "$all" || true)"
	# Known debts (see the file for what each one is) are counted and shown by
	# the caller, never silently dropped.
	BOOT_TOLERATED=""
	local patterns
	patterns="$(grep -vE '^[[:space:]]*(#|$)' "$BOOT_KNOWN_ERRORS" 2>/dev/null || true)"
	if [ -n "$errors" ] && [ -n "$patterns" ]; then
		BOOT_TOLERATED="$(printf '%s\n' "$errors" | grep -E -f <(printf '%s\n' "$patterns") || true)"
		errors="$(printf '%s\n' "$errors" | grep -v -E -f <(printf '%s\n' "$patterns") || true)"
	fi
	if [ -n "$errors" ]; then
		local count
		count="$(printf '%s\n' "$errors" | wc -l | tr -d ' ')"
		problems+=("logged $count ERROR line(s)")
	fi

	if [ "${#problems[@]}" -eq 0 ]; then
		return 0
	fi
	local p
	for p in "${problems[@]}"; do
		printf '      %s\n' "$p" >&2
	done
	if [ -n "$errors" ]; then
		printf '      first of them (the same line repeated is the every-frame kind):\n' >&2
		printf '%s\n' "$errors" | head -10 | sed 's/^/        | /' >&2
	elif [ "$rc" -ne 0 ]; then
		tail -15 "$log" | sed 's/^/        | /' >&2
	fi
	printf '      full output: %s\n' "$log" >&2
	return 1
}

# Run directly rather than sourced: one check, exit code is the verdict.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
	set -uo pipefail
	if [ "$#" -lt 4 ]; then
		sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'
		exit 2
	fi
	if boot_check "$@"; then
		printf 'ok: %s booted clean\n' "$1"
		[ -z "$BOOT_TOLERATED" ] || printf '%s\n' "$BOOT_TOLERATED" | sed 's/^/  tolerated (known_boot_errors.txt): /'
	else
		printf 'FAILED: %s\n' "$1"
		exit 1
	fi
fi
