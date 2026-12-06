#!/usr/bin/env bash
# The updater against a real HTTP server on a loopback socket.
#
#   bash tools/run_update_probe.sh [godot_binary]
#
# One process: tools/update_probe.gd serves a signed release off 127.0.0.1 and
# drives the real UpdateClient at it. It asserts that a good release is found,
# fetched and staged — and, for every way a release can be wrong (another key,
# an edited manifest, a different pack, a longer one, a download that stops),
# that NOTHING is staged. See the probe's own header for what only an exported
# build can check.
set -uo pipefail
cd "$(dirname "$0")/.."

if [ -n "${1:-}" ]; then
  GODOT="$1"
else
  source tools/lib/find_godot.sh
  GODOT="$(find_godot)" || { echo "FAIL: no Godot found — see tools/setup_claude.sh"; exit 1; }
fi
# Every case ends by itself; this is only for the one that somehow does not.
DEADLINE=120
LOG=$(mktemp)
trap 'rm -f "$LOG"' EXIT

timeout "$DEADLINE" "$GODOT" --headless --path . tools/update_probe.tscn >"$LOG" 2>&1
RC=$?

grep '^PROBE' "$LOG" | sed 's/^/  /'

fail=0
if [ "$RC" -ne 0 ]; then
  echo "FAIL: the update probe exited $RC"
  [ "$RC" = 124 ] && echo "       (124 = killed after ${DEADLINE}s; a case never settled)"
  fail=1
fi
if ! grep -q '^PROBE done' "$LOG"; then
  echo "FAIL: the probe never reached its end"
  grep -E 'SCRIPT ERROR|ERROR:' "$LOG" | head -20 | sed 's/^/       /'
  fail=1
fi
if grep -q '^PROBE FAIL' "$LOG"; then
  fail=1
fi
[ "$fail" = 0 ] && echo "update probe ok"
exit "$fail"
