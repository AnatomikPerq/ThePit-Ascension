#!/usr/bin/env bash
# The install, on a real export: does a game that finds a newer verified pack
# in its user directory really replace its own pack and come up as that build —
# and does a build that will not start really get taken out again?
#
#   bash tools/update/install_test.sh
#
# Everything else about the updater is tested without an exported build —
# test/update_test.gd for the judgement, tools/run_update_probe.sh for the
# network. This is the step neither can reach, and the one that has already
# been wrong once: the first launcher started the game again with
# `--main-pack`, every test passed, and the first run of THIS script showed
# that official release templates refuse the flag. It exports the WORKING TREE
# (a copy of it — your uncommitted work included, nothing of it touched), so it
# is the check to run before a release that changed anything under src/update.
#
# What it builds, all under build/install-test (ignored by git):
#
#   base/        the game exported as build 1001, trusting a key made for this run
#   next/        a bare pack exported as build 1002, its manifest signed by that key
#   case-*/      a fresh copy of `base` for each case — the install rewrites it
#   user-*/      a private user directory for each case: APPDATA / XDG_DATA_HOME
#                point there, so the real save, settings and any real update are
#                never seen
#
# and what it then requires:
#
#   1. with the pack staged, the game ends up with build 1002's pack beside it,
#      running, off probation, with nothing left over;
#   2. with one byte of the staged pack changed, nothing is installed;
#   3. a newly installed build that has used up its starts is rolled back: the
#      previous pack is back, the build is remembered as rejected;
#   4. notes about an install that did not take do not start a second one.
#
# It takes a few minutes, nearly all of it the import and the two exports, and
# it is not part of tools/run_tests.sh for that reason and because it needs the
# export templates installed.
set -uo pipefail
cd "$(dirname "$0")/../.."
source tools/lib/find_godot.sh
source tools/update/paths.sh
GODOT="$(find_godot)" || { echo "FAIL: no Godot found — see tools/setup_claude.sh"; exit 1; }

WORK="build/install-test"
SRC="$WORK/src"
LOGS="$WORK/logs"
BASE_BUILD=1001
NEXT_BUILD=1002
# How long a started game is given before it counts as hung.
PATIENCE=60

case "$(uname -s)" in
	MINGW*|MSYS*|CYGWIN*) PLATFORM=windows; PRESET="Game (Windows)"; BINARY="ThePitAscension.exe" ;;
	*) PLATFORM=linux; PRESET="Game (Linux)"; BINARY="ThePitAscension.x86_64" ;;
esac
PACK_NAME="${BINARY%.*}.pck"

die() { printf 'FAIL: %s\n' "$1"; shift; for line in "$@"; do printf '      %s\n' "$line"; done; exit 1; }
step() { printf '%-52s' "$1"; }
hash_of() { sha256sum "$1" | cut -d' ' -f1; }

rm -rf -- "${WORK:?}"
mkdir -p "$SRC" "$LOGS" "$WORK/keys" "$WORK/base" "$WORK/next"

# ── A copy of the working tree ──────────────────────────────────────────────
# Tracked files and untracked ones that are not ignored: exactly what a commit
# made right now would contain.
step "copy the working tree"
git ls-files -co --exclude-standard -z | xargs -0 cp --parents -t "$SRC" 2>"$LOGS/copy.log" \
	|| die "could not copy the working tree" "$(head -5 "$LOGS/copy.log")"
echo ok

# The same two things tools/release.sh does to its copy, for the same reasons:
# godot_mcp rewrites project.godot on every editor-mode run and bakes its
# autoloads into an export; and the build number is what the updater compares.
PG="$SRC/project.godot"
stamp() {
	sed -i -E -e '/^config\/build=/d' -e "s#^config/name=.*#&\nconfig/build=$1#" "$PG"
	grep -qx "config/build=$1" "$PG" || die "could not stamp build $1 into the copy"
}
step "strip godot_mcp, stamp build $BASE_BUILD"
sed -i -E \
	-e 's#"res://addons/godot_mcp/plugin\.cfg", *##' \
	-e 's#, *"res://addons/godot_mcp/plugin\.cfg"##' \
	-e 's#"res://addons/godot_mcp/plugin\.cfg"##' \
	-e '/^MCP(Runtime|Input|Screenshot)Bridge=/d' "$PG"
rm -rf -- "${SRC:?}/addons/godot_mcp"
grep -q godot_mcp "$PG" && die "the copy's project.godot still names godot_mcp"
stamp "$BASE_BUILD"
echo ok

step "import the copy"
for attempt in 1 2 3; do
	"$GODOT" --headless --path "$(absolute_path "$SRC")" --import >"$LOGS/import-$attempt.log" 2>&1
	[ -f "$SRC/.godot/global_script_class_cache.cfg" ] && break
done
[ -f "$SRC/.godot/global_script_class_cache.cfg" ] || die "the import never finished" "logs: $LOGS"
echo "ok ($attempt pass)"

# ── A key for this run only ─────────────────────────────────────────────────
# Written into the COPY's channel. The repository's own channel is not read and
# not changed: this build trusts a key that exists for the next few minutes.
step "make a throwaway signing key"
KEY="$(absolute_path "$WORK/keys/install-test.key")"
"$GODOT" --headless --path "$(absolute_path "$SRC")" -s tools/update/make_keys.gd -- "$KEY" --replace \
	>"$LOGS/keys.log" 2>&1
[ -s "$KEY" ] || die "no key was written" "$(grep make_keys "$LOGS/keys.log")"
echo ok

# ── Two builds ──────────────────────────────────────────────────────────────
export_copy() { # <flag> <output> <log name>
	"$GODOT" --headless --path "$(absolute_path "$SRC")" "$1" "$PRESET" "$(absolute_path "$2")" \
		>"$LOGS/$3.log" 2>&1
	[ -s "$2" ] || die "exporting $2 failed" "log: $LOGS/$3.log" \
		"$(grep -E 'ERROR|error' "$LOGS/$3.log" | head -5)"
}
step "export the installed game (build $BASE_BUILD)"
export_copy --export-release "$WORK/base/$BINARY" export-base
[ -s "$WORK/base/$PACK_NAME" ] || die "the export has no $PACK_NAME beside the program" \
	"the game presets must have binary_format/embed_pck=false: a pack inside the program cannot be replaced"
echo ok

step "export the next build's pack (build $NEXT_BUILD)"
stamp "$NEXT_BUILD"
PACK="$WORK/next/pack_$NEXT_BUILD.pck"
export_copy --export-pack "$PACK" export-next
echo ok

step "sign its manifest"
"$GODOT" --headless --path "$(absolute_path "$SRC")" -s tools/update/make_manifest.gd -- \
	--version 0.0.2-install-test --build "$NEXT_BUILD" --out "$(absolute_path "$WORK/next")" \
	--pack "$PLATFORM=$(absolute_path "$PACK")" --key "$KEY" >"$LOGS/manifest.log" 2>&1
[ -s "$WORK/next/manifest.json" ] || die "no manifest was written" "$(grep make_manifest "$LOGS/manifest.log")"
echo ok

BASE_HASH="$(hash_of "$WORK/base/$PACK_NAME")"
NEXT_HASH="$(hash_of "$PACK")"
[ "$BASE_HASH" != "$NEXT_HASH" ] || die "the two builds came out byte-identical; the test would prove nothing"

# ── Running it ──────────────────────────────────────────────────────────────
APP_NAME="$(grep -m1 '^config/name=' "$PG" | cut -d'"' -f2)"

# A fresh copy of the installed game, and a fresh private user directory. Sets
# GAME (the folder) and DATA (the game's user directory inside the private one).
begin() { # <case name>
	GAME="$WORK/case-$1"
	mkdir -p "$GAME"
	cp "$WORK/base/"* "$GAME/"
	HOME_DIR="$(absolute_path "$WORK/user-$1")"
	DATA="$HOME_DIR/appdata/Godot/app_userdata/$APP_NAME"
	[ "$PLATFORM" = linux ] && DATA="$HOME_DIR/share/godot/app_userdata/$APP_NAME"
	mkdir -p "$DATA/update"
}

# Put the next build in the user directory exactly as UpdateStore leaves one:
# the signed manifest byte for byte, the signature as raw bytes, and the pack
# under its build number.
stage() {
	cp "$WORK/next/manifest.json" "$DATA/update/manifest.json"
	tr -d '\r\n' <"$WORK/next/manifest.json.sig" | base64 -d >"$DATA/update/manifest.sig"
	cp "$PACK" "$DATA/update/pack_$NEXT_BUILD.pck"
}

# Start the game and wait for it — and for whatever it started in its place —
# to finish. A restarted game inherits the arguments, so the same quit timer
# ends it.
run_game() { # <case name>
	env "APPDATA=$HOME_DIR/appdata" "LOCALAPPDATA=$HOME_DIR/localappdata" "HOME=$HOME_DIR" \
		"XDG_DATA_HOME=$HOME_DIR/share" "XDG_CONFIG_HOME=$HOME_DIR/config" \
		"XDG_CACHE_HOME=$HOME_DIR/cache" \
		timeout "$PATIENCE" "$GAME/$BINARY" --headless --quit-after 600 >"$LOGS/run-$1.log" 2>&1
	# The process that was started may be gone long before the one it started.
	local waited=0
	while [ "$waited" -lt "$PATIENCE" ]; do
		if ! (tasklist 2>/dev/null || ps -e 2>/dev/null) | grep -q "${BINARY%.*}"; then
			break
		fi
		sleep 1
		waited=$((waited + 1))
	done
}

said() { grep -rhs "update:" "$DATA/logs" "$LOGS/run-$1.log" 2>/dev/null || true; }

fail=0
check() { # <yes|no> <what>
	if [ "$1" = yes ]; then printf '  ok: %s\n' "$2"; else printf '  FAIL: %s\n' "$2"; fail=1; fi
}
yes_if() { if "$@"; then echo yes; else echo no; fi; }
same() { [ "$(hash_of "$1")" = "$2" ]; }

echo
echo "1. a newer verified pack is waiting"
begin install; stage
run_game install
LINES="$(said install)"
check "$(yes_if same "$GAME/$PACK_NAME" "$NEXT_HASH")" "the pack beside the program is now build $NEXT_BUILD's"
check "$(yes_if grep -q "build $NEXT_BUILD is installed and running" <<<"$LINES")" \
	"and build $NEXT_BUILD came up and said so"
check "$(yes_if test ! -e "$DATA/update/installed.txt")" "it is off probation"
check "$(yes_if test ! -e "$GAME/$PACK_NAME.old" -a ! -e "$GAME/$PACK_NAME.new")" \
	"nothing is left beside the program"
check "$(yes_if test ! -e "$DATA/update/manifest.json" -a ! -e "$DATA/update/pack_$NEXT_BUILD.pck")" \
	"and the download is gone from the user directory"

echo "2. the waiting pack has one byte changed"
begin tampered; stage
printf '\xff' | dd of="$DATA/update/pack_$NEXT_BUILD.pck" bs=1 seek=4096 conv=notrunc 2>/dev/null
run_game tampered
check "$(yes_if same "$GAME/$PACK_NAME" "$BASE_HASH")" "the installed pack is untouched"
check "$(yes_if test ! -e "$DATA/update/installed.txt")" "and no install was begun"

echo "3. a newly installed build has used up its starts"
begin rollback
cp "$GAME/$PACK_NAME" "$GAME/$PACK_NAME.old"
cp "$PACK" "$GAME/$PACK_NAME"
printf '%s 2' "$NEXT_BUILD" >"$DATA/update/installed.txt"
run_game rollback
LINES="$(said rollback)"
check "$(yes_if same "$GAME/$PACK_NAME" "$BASE_HASH")" "the previous pack is back in place"
check "$(yes_if test "$(cat "$DATA/update/rejected.txt" 2>/dev/null)" = "$NEXT_BUILD")" \
	"build $NEXT_BUILD is remembered as rejected"
check "$(yes_if test ! -e "$GAME/$PACK_NAME.old" -a ! -e "$GAME/$PACK_NAME.bad")" \
	"nothing is left beside the program"
check "$(yes_if test ! -e "$DATA/update/installed.txt")" "and the notes are cleared"

echo "4. the notes say a build was installed, and it was not"
begin nottaken; stage
printf '%s 0' "$NEXT_BUILD" >"$DATA/update/installed.txt"
run_game nottaken
check "$(yes_if same "$GAME/$PACK_NAME" "$BASE_HASH")" "no second install was attempted"
check "$(yes_if test ! -e "$DATA/update/installed.txt" -a ! -e "$DATA/update/manifest.json")" \
	"and both the notes and the download are forgotten"

echo
if [ "$fail" = 0 ]; then
	echo "install test ok"
else
	echo "install test FAILED — logs in $LOGS, games in $WORK/case-*, user directories in $WORK/user-*"
fi
exit "$fail"
