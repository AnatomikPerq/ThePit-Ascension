#!/usr/bin/env bash
# Three processes, one real socket: a dedicated server and two clients in the
# SAME room on it — twice, once in a co-op room and once in a race.
#
#   bash tools/run_roommate_probe.sh [godot_binary]
#
# The server probe deliberately puts its clients in different rooms, so it
# cannot see whether two players in one room see EACH OTHER — and for a while
# they did not: clients on a dedicated server have no connection to one another
# and the server does not relay between them, so each saw the other frozen on
# the spawn pad. In the co-op pass each side walks and swings, and must see the
# other do it.
#
# The race pass is the one message that goes from one client to ANOTHER: a
# dash-stomp on a rival's head, resolved on the attacker's machine and paid for
# on the victim's. It has to go through the server, and for a long time it did
# not go anywhere — the stomp bounced and the rival lost nothing.
set -uo pipefail
cd "$(dirname "$0")/.."

# Run by hand, nobody has said which Godot: find one the way run_tests.sh does,
# instead of failing on a `godot` that is not on this machine's PATH.
if [ -n "${1:-}" ]; then
  GODOT="$1"
elif [ -z "${GODOT:-}" ]; then
  source tools/lib/find_godot.sh
  GODOT="$(find_godot)" || { echo "FAIL: no Godot found — see tools/setup_claude.sh"; exit 1; }
fi
PORT=25911
DATA=".probe-roommate-data"
SRV_LOG=$(mktemp); A_LOG=$(mktemp); B_LOG=$(mktemp)
trap 'rm -f "$SRV_LOG" "$A_LOG" "$B_LOG"; rm -rf "$DATA"' EXIT

DEADLINE=120
fail=0

run_pass() {
  local mode="$1"
  rm -rf "$DATA"
  : >"$SRV_LOG"; : >"$A_LOG"; : >"$B_LOG"

  timeout "$DEADLINE" "$GODOT" --headless --path . -- --server \
    --set "storage/dir=./$DATA" --set "network/port=$PORT" \
    --set auth/mode=account --set log/colour=false \
    --set directory/lan_beacon=false --set performance/status_interval_seconds=0 \
    </dev/null >"$SRV_LOG" 2>&1 &
  local server_pid=$!
  sleep 3

  timeout "$DEADLINE" "$GODOT" --headless --path . tools/roommate_probe.tscn -- host "$PORT" "$mode" \
    >"$A_LOG" 2>&1 &
  local a_pid=$!
  timeout "$DEADLINE" "$GODOT" --headless --path . tools/roommate_probe.tscn -- mate "$PORT" "$mode" \
    >"$B_LOG" 2>&1 &
  local b_pid=$!

  wait "$a_pid"; local a_rc=$?
  wait "$b_pid"; local b_rc=$?
  kill "$server_pid" 2>/dev/null
  wait "$server_pid" 2>/dev/null

  echo "[$mode]"
  grep '^PROBE' "$A_LOG" | sed 's/^/  host  /'
  grep '^PROBE' "$B_LOG" | sed 's/^/  mate  /'

  local pass_fail=0
  if [ "$a_rc" -ne 0 ]; then echo "FAIL ($mode): host exited $a_rc"; pass_fail=1; fi
  if [ "$b_rc" -ne 0 ]; then echo "FAIL ($mode): mate exited $b_rc"; pass_fail=1; fi
  if [ "$a_rc" = 124 ] || [ "$b_rc" = 124 ]; then
    echo "       (124 = killed after ${DEADLINE}s; a probe never reached _finish)"
  fi
  if grep -q "SCRIPT ERROR" "$A_LOG" "$B_LOG" "$SRV_LOG"; then
    echo "FAIL ($mode): script errors:"
    grep -h -A2 "SCRIPT ERROR" "$A_LOG" "$B_LOG" "$SRV_LOG" | head -20
    pass_fail=1
  fi
  # An rpc_id the engine refused is an error line in a log and nothing on any
  # screen. That is how the server came to be unable to tell an avatar's own
  # machine anything — a stomp's bounce, a mistimed landing, a pick-up, a heart —
  # without one check here ever failing. Any refusal, on any of the three, fails.
  if grep -q "cannot see this node" "$A_LOG" "$B_LOG" "$SRV_LOG"; then
    echo "FAIL ($mode): an RPC was refused because its target could not see the node:"
    grep -h -A4 "cannot see this node" "$A_LOG" "$B_LOG" "$SRV_LOG" | head -20
    pass_fail=1
  fi
  if [ "$pass_fail" -ne 0 ]; then
    echo "--- server log (tail) ---"; tail -20 "$SRV_LOG"
    fail=1
  fi
}

run_pass coop
run_pass race

if [ "$fail" -eq 0 ]; then
  echo "roommate probe ok: two clients in one room see each other move and swing, each drinks the oil the server dropped, and a stomp on a rival costs the rival a heart on the rival's own machine"
fi
exit "$fail"
