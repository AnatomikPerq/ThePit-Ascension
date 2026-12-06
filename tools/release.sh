#!/usr/bin/env bash
# Turn one commit into everything that ships. docs/RELEASE.md is the long form.
#
#   bash tools/release.sh <version> [--ref <git-ref>] [--out <dir>] [--presets <file>]
#
#   <version>        what a player reads: 1.1.0, 1.2.0-rc1
#   --ref <ref>      the commit to build (default HEAD). Never the working tree.
#   --out <dir>      where the artifacts go (default build/release/<version>)
#   --presets <file> take export_presets.cfg from this file instead of the
#                    commit — for trying a preset before it is committed. The
#                    release is then not reproducible from the ref alone, and
#                    the summary says so.
#
# What it does, in order, and why each step is here:
#
#   1. Copies the commit out with `git archive` into build/release-work/. A
#      release built from a working tree ships whatever three people had half
#      typed at the time; a release built from a commit can be rebuilt.
#   2. In the copy only: drops godot_mcp from [editor_plugins], and stamps
#      application/config/version and application/config/build. An export is an
#      EDITOR-mode run, and that plugin, loaded by one, injects three autoloads
#      that end up baked into the pack ("Failed to instantiate an autoload" on
#      every start of the first server pack). The build number is
#      `git rev-list --count <ref>`: it only goes up along main, and BuildInfo
#      reads it — 0 means "not a release", which is every checkout.
#   3. Imports the copy, and refuses to go on if the commit's protocol stamp is
#      stale — a client and server exported from it would carry a fingerprint
#      no running server has, and nobody would find out until players were
#      refused.
#   4. Exports all four presets. The game comes out as a program with its .pck
#      BESIDE it, because an update is installed by replacing that pack; the
#      same pack is copied out as ThePitAscension-<platform>-b<n>.pck, which is
#      what the updater downloads. Also the Linux server's pack, which is what
#      the home server runs under a stock Godot binary.
#   5. Boots every artifact headless and READS ITS LOG (tools/release/boot_check.sh).
#      A Linux binary cannot run on Windows (and vice versa), so the other
#      platform is checked by running its pack under the host's Godot: the
#      pack is where every script error lives; the binary is the stock template.
#   6. Zips per platform, writes SHA256SUMS, drafts CHANGELOG-<version>.md from
#      the commits since the previous tag, and signs an update manifest if the
#      COMMIT has tools/update/make_manifest.sh and PIT_UPDATE_KEY is set.
#
# It never tags, pushes, uploads or deploys. Those are a human's, after looking.
#
# Re-running with the same arguments rebuilds from scratch into the same place.
# Quiet on success: Godot's own chatter goes to build/release-work/<v>/logs/.
set -uo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
# shellcheck source=tools/lib/find_godot.sh
source tools/lib/find_godot.sh
# shellcheck source=tools/release/boot_check.sh
source tools/release/boot_check.sh

# The engine version every artifact is built with. A client and a server from
# two different engines may well talk, but nobody has checked, and the templates
# have to match the editor exactly anyway.
WANT_GODOT="${PIT_GODOT_VERSION:-4.7.1.stable}"
GAME_NAME="ThePitAscension"
SERVER_NAME="thepit-server"

die() { printf '\nRELEASE FAILED: %s\n' "$1" >&2; shift; for l in "$@"; do printf '  %s\n' "$l" >&2; done; exit 1; }
step() { printf '%-44s' "$1"; }
ok() { printf 'ok%s\n' "${1:+  ($1)}"; }
native() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s\n' "$1"; fi; }
human_size() { awk -v b="$1" 'BEGIN { split("B KB MB GB", u); i = 1; while (b >= 1024 && i < 4) { b /= 1024; i++ } printf (i == 1 ? "%d %s" : "%.1f %s"), b, u[i] }'; }
file_size() { wc -c <"$1" | tr -d ' '; }

usage() { sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }

# ---------------------------------------------------------------- arguments

VERSION=""
REF="HEAD"
OUT=""
PRESETS=""
while [ "$#" -gt 0 ]; do
	case "$1" in
	--ref) [ "$#" -ge 2 ] || usage; REF="$2"; shift 2 ;;
	--ref=*) REF="${1#--ref=}"; shift ;;
	--out) [ "$#" -ge 2 ] || usage; OUT="$2"; shift 2 ;;
	--out=*) OUT="${1#--out=}"; shift ;;
	--presets) [ "$#" -ge 2 ] || usage; PRESETS="$2"; shift 2 ;;
	--presets=*) PRESETS="${1#--presets=}"; shift ;;
	-h | --help) usage ;;
	-*) die "unknown option $1" "run with --help" ;;
	*) [ -z "$VERSION" ] || die "two versions given: $VERSION and $1"; VERSION="$1"; shift ;;
	esac
done
[ -n "$VERSION" ] || usage
# It goes into file names and into a project setting, so keep it boring.
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-.+][0-9A-Za-z.]+)?$ ]] \
	|| die "version \"$VERSION\" is not MAJOR.MINOR.PATCH (an optional -suffix is fine)"

START=$(date +%s)

# ----------------------------------------------------------- preconditions

step "commit"
SHA="$(git rev-parse --verify --quiet "${REF}^{commit}")" || die "\"$REF\" is not a commit in this repository"
SHORT="${SHA:0:8}"
BUILD="$(git rev-list --count "$SHA")"
ok "$SHORT, build $BUILD"
if [ -n "$(git status --porcelain 2>/dev/null)" ] && [ "$REF" = "HEAD" ]; then
	printf '%44s(the working tree has uncommitted changes; they are NOT in this build)\n' ""
fi

if [ -n "$PRESETS" ]; then
	[ -f "$PRESETS" ] || die "--presets $PRESETS: no such file"
	PRESETS="$(cd "$(dirname "$PRESETS")" && pwd)/$(basename "$PRESETS")"
fi

step "godot"
GODOT="$(find_godot)" || die "no Godot binary found" "set GODOT=<path to the $WANT_GODOT console build>, or run bash tools/setup_claude.sh"
GOT_GODOT="$("$GODOT" --version 2>/dev/null | tr -d '\r' | tail -1)"
# "4.7.1.stable.official.a13da4fe" -> "4.7.1.stable"; a .0 patch is written
# without it ("4.8.stable"), which is also how the templates folder is named.
GOT_SHORT="$(printf '%s' "$GOT_GODOT" | sed -E 's/^([0-9]+\.[0-9]+(\.[0-9]+)?\.[a-z0-9]+).*/\1/')"
[ "$GOT_SHORT" = "$WANT_GODOT" ] \
	|| die "$GODOT is Godot $GOT_GODOT, and releases are built with $WANT_GODOT" \
		"point GODOT at a $WANT_GODOT binary (or set PIT_GODOT_VERSION if the project moved engines)"
ok "$GOT_GODOT"

# Where this Godot looks for export templates. A self-contained install (the
# Steam one has a ._sc_ marker) keeps them next to itself, not in the profile.
templates_dir() {
	local exe_dir
	exe_dir="$(dirname "$GODOT")"
	if [ -e "$exe_dir/._sc_" ] || [ -e "$exe_dir/_sc_" ]; then
		printf '%s\n' "$exe_dir/editor_data/export_templates/$WANT_GODOT"
	elif [ -n "${APPDATA:-}" ]; then
		printf '%s\n' "$(native "$APPDATA")/Godot/export_templates/$WANT_GODOT"
	elif [ "$(uname -s)" = "Darwin" ]; then
		printf '%s\n' "$HOME/Library/Application Support/Godot/export_templates/$WANT_GODOT"
	else
		printf '%s\n' "${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/$WANT_GODOT"
	fi
}
step "export templates"
TEMPLATES="$(templates_dir)"
missing=()
for t in windows_release_x86_64.exe windows_release_x86_64_console.exe linux_release.x86_64; do
	[ -f "$TEMPLATES/$t" ] || missing+=("$t")
done
[ "${#missing[@]}" -eq 0 ] || die "export templates for $WANT_GODOT are missing in $TEMPLATES:" \
	"${missing[@]/#/    }" \
	"" \
	"Install them from the official Godot_v${WANT_GODOT%.stable}-stable_export_templates.tpz:" \
	"  in the editor, Editor > Manage Export Templates > Install from File, or" \
	"  unzip the .tpz and copy those files from its templates/ folder into the folder above."
ok

# Where to put things. The output folder is emptied on every run so a rebuild
# never ships a leftover — which is only safe in a folder this script made.
WORK="$ROOT/build/release-work/$VERSION"
OUT="${OUT:-build/release/$VERSION}"
mkdir -p "$OUT" || die "cannot create $OUT"
OUT="$(cd "$OUT" && pwd)"
if [ -n "$(ls -A "$OUT" 2>/dev/null)" ] && [ ! -f "$OUT/.pit-release" ]; then
	die "$OUT is not empty and was not made by this script" "pick another --out, or empty it yourself"
fi
case "$OUT/" in "$ROOT/build/"*) ;; *) printf '%44s(note: --out is outside build/, so git will see it)\n' "" ;; esac
find "$OUT" -mindepth 1 -delete
touch "$OUT/.pit-release"
rm -rf "$WORK"
SRC="$WORK/src"
STAGE="$WORK/stage"
LOGS="$WORK/logs"
mkdir -p "$SRC" "$STAGE" "$LOGS"

# ------------------------------------------------------------- clean copy

step "clean copy of $SHORT"
git archive --format=tar "$SHA" | tar -xf - -C "$SRC" || die "git archive of $SHA failed"
if [ -n "$PRESETS" ]; then
	cp "$PRESETS" "$SRC/export_presets.cfg"
fi
ok "${PRESETS:+presets from $PRESETS}"

step "strip godot_mcp, stamp version"
PG="$SRC/project.godot"
# Drop the plugin from the enabled list, whatever its position in it, and any
# autoload it left behind after an editor that did not exit cleanly. Then drop
# the addon itself, so nothing can switch it back on in this copy.
sed -i -E \
	-e 's#"res://addons/godot_mcp/plugin\.cfg", *##' \
	-e 's#, *"res://addons/godot_mcp/plugin\.cfg"##' \
	-e 's#"res://addons/godot_mcp/plugin\.cfg"##' \
	-e '/^MCP(Runtime|Input|Screenshot)Bridge=/d' \
	"$PG"
rm -rf "$SRC/addons/godot_mcp"
grep -q 'godot_mcp' "$PG" && die "project.godot in the copy still names godot_mcp after stripping it" "$(grep -n godot_mcp "$PG")"
# Replace the two settings if the commit has them, add them to [application]
# if it does not. awk rather than sed because "insert at the end of a section
# that may or may not contain the key" is a state machine.
awk -v ver="$VERSION" -v build="$BUILD" '
	function flush() { if (in_app && !done) { print "config/version=\"" ver "\""; print "config/build=" build; done = 1 } }
	/^\[/ { if (in_app) { flush(); if (blank) print ""; blank = 0 } in_app = ($0 == "[application]") }
	in_app && /^config\/(version|build)=/ { next }
	in_app && /^$/ { blank++; next }
	{ while (blank > 0) { print ""; blank-- } print }
	END { flush() }
' "$PG" >"$PG.new" && mv "$PG.new" "$PG"
grep -qx "config/version=\"$VERSION\"" "$PG" && grep -qx "config/build=$BUILD" "$PG" \
	|| die "stamping [application] in the copy's project.godot did not take"
ok "v$VERSION, build $BUILD"

# ------------------------------------------------------------------ import

# The first --import after a fresh checkout can die partway (tools/setup_claude.sh
# has the details); the second completes. Success is the class cache existing,
# because without it no class_name resolves and every export is garbage.
step "import"
for attempt in 1 2 3; do
	"$GODOT" --headless --path "$(native "$SRC")" --import >"$LOGS/import-$attempt.log" 2>&1
	[ -f "$SRC/.godot/global_script_class_cache.cfg" ] && break
done
[ -f "$SRC/.godot/global_script_class_cache.cfg" ] \
	|| die "importing the copy never produced .godot/global_script_class_cache.cfg" "logs: $LOGS/import-*.log"
ok "$attempt pass(es)"

step "protocol stamp is current"
stamp_of() { grep -o 'content_hash = "[^"]*"' "$1" | cut -d'"' -f2; }
COMMITTED_STAMP="$(stamp_of "$SRC/data/net/protocol_stamp.tres")"
"$GODOT" --headless --path "$(native "$SRC")" -s tools/build_protocol_stamp.gd >"$LOGS/stamp.log" 2>&1
FRESH_STAMP="$(stamp_of "$SRC/data/net/protocol_stamp.tres")"
[ -n "$FRESH_STAMP" ] || die "tools/build_protocol_stamp.gd produced no hash" "log: $LOGS/stamp.log"
[ "$COMMITTED_STAMP" = "$FRESH_STAMP" ] || die "the commit's data/net/protocol_stamp.tres is stale" \
	"committed: $COMMITTED_STAMP" "actual:    $FRESH_STAMP" \
	"Run bash tools/run_tests.sh (it regenerates the stamp), commit the stamp, and release that commit." \
	"Shipping this would give players a build whose fingerprint no deployed server has."
ok "${FRESH_STAMP:0:12}"

# ------------------------------------------------------------------ export

GAME_WIN="$STAGE/game-windows/$GAME_NAME.exe"
GAME_LINUX="$STAGE/game-linux/$GAME_NAME.x86_64"
SERVER_WIN="$STAGE/server-windows/$SERVER_NAME.exe"
SERVER_LINUX="$STAGE/server-linux/$SERVER_NAME.x86_64"
PCK_WIN="$OUT/$GAME_NAME-windows-b$BUILD.pck"
PCK_LINUX="$OUT/$GAME_NAME-linux-b$BUILD.pck"
PCK_SERVER_LINUX="$OUT/$SERVER_NAME-linux-b$BUILD.pck"

# export <mode> <preset> <path> <logname>
export_one() {
	local mode="$1" preset="$2" path="$3" log="$LOGS/export-$4.log"
	local flag="--export-release" label="export $preset"
	if [ "$mode" = pack ]; then
		flag="--export-pack"
		label="$label (pack)"
	fi
	step "$label"
	mkdir -p "$(dirname "$path")"
	"$GODOT" --headless --path "$(native "$SRC")" "$flag" "$preset" "$(native "$path")" >"$log" 2>&1
	local rc=$?
	if [ "$rc" -ne 0 ] || [ ! -s "$path" ]; then
		die "exporting \"$preset\" failed (exit $rc)" "log: $log" "$(grep -E 'ERROR|error' "$log" | head -8)"
	fi
	ok "$(human_size "$(file_size "$path")")"
}
export_one "" "Game (Windows)" "$GAME_WIN" game-windows
export_one "" "Game (Linux)" "$GAME_LINUX" game-linux
export_one "" "Server (Windows)" "$SERVER_WIN" server-windows
export_one "" "Server (Linux)" "$SERVER_LINUX" server-linux
export_one pack "Server (Linux)" "$PCK_SERVER_LINUX" pack-server-linux

# The game ships as a program and a pack beside it, because an update is
# installed by replacing that pack (src/update/update_installer.gd): official
# release templates refuse --main-pack, so there is no other pack a player's
# game could be pointed at. A game exported with the pack embedded can never
# update itself, so a preset that went back to embed_pck=true stops here.
for game in "$GAME_WIN" "$GAME_LINUX"; do
	[ -s "${game%.*}.pck" ] || die "$(basename "$game") was exported without a .pck beside it" \
		"the Game presets must have binary_format/embed_pck=false — an embedded pack cannot be updated"
done
# The update pack IS the installed pack, copied rather than exported a second
# time. Checked on 7 December 2026: `--export-pack` of the same preset produced
# the same bytes (and the Windows and Linux packs were identical to each other),
# so a second export would only cost time — and a copy cannot drift from what a
# fresh install has, which is exactly what the updater must replace it with.
step "update packs"
cp "${GAME_WIN%.*}.pck" "$PCK_WIN" && cp "${GAME_LINUX%.*}.pck" "$PCK_LINUX" \
	|| die "could not copy the game packs into $OUT"
ok "$(human_size "$(file_size "$PCK_WIN")") each, the packs shipped beside the programs"

SERVER_WIN_CONSOLE="${SERVER_WIN%.exe}.console.exe"
[ -f "$SERVER_WIN_CONSOLE" ] || die "Server (Windows) exported without its console wrapper" \
	"expected $SERVER_WIN_CONSOLE — without it a server started from a terminal prints nothing" \
	"check debug/export_console_wrapper=2 (Debug and Release) in the preset"

# Export logs are read too: a missing dependency is an ERROR at export time and
# a crash at run time. Warnings are left for a human to read in the log.
step "export logs"
export_errors="$(grep -hE '(^|[^[:alnum:]_])(SCRIPT ERROR|ERROR)([^[:alnum:]_]|$)' "$LOGS"/export-*.log || true)"
[ -z "$export_errors" ] || die "the export logs contain errors" "$(printf '%s\n' "$export_errors" | sort | uniq -c | sort -rn | head -10)" "logs: $LOGS/export-*.log"
ok

# Stamping the copy is half of it; this reads the stamp back out of each pack,
# through the same two settings BuildInfo reads, so an export that somehow
# carried the unstamped project is caught before it is called a release.
step "packs carry v$VERSION build $BUILD"
for pck in "$PCK_WIN" "$PCK_LINUX" "$PCK_SERVER_LINUX"; do
	info_sb="$WORK/sandbox/build-info"
	mkdir -p "$info_sb"
	info="$(APPDATA="$(native "$info_sb")" HOME="$(native "$info_sb")" XDG_DATA_HOME="$(native "$info_sb")" \
		"$GODOT" --headless --main-pack "$(native "$pck")" -s "$(native "$ROOT/tools/release/print_build_info.gd")" \
		</dev/null 2>&1 | grep -o 'PIT_BUILD_INFO.*' | tr -d '\r')"
	[ "$info" = "PIT_BUILD_INFO version=$VERSION build=$BUILD" ] \
		|| die "$(basename "$pck") does not carry the stamp" "expected: version=$VERSION build=$BUILD" "read:     ${info:-nothing}"
done
ok

# -------------------------------------------------------------- boot check

case "$(uname -s)" in
MINGW* | MSYS* | CYGWIN*) HOST=windows ;;
Linux) HOST=linux ;;
*) HOST=other ;;
esac

BOOT_FAILED=0
BOOT_TOLERATED_ANY=0
BOOT_REPORT=()
# boot <label> <kind> <command...>
boot() {
	local label="$1" kind="$2"
	shift 2
	step "boot $label"
	local log="$LOGS/boot-${label// /-}.log"
	if boot_check "$kind" "$log" "$WORK/sandbox/${label// /-}" "$@"; then
		local warnings note=""
		warnings="$(grep -c 'WARNING' "$WORK/sandbox/${label// /-}/all-output.txt" || true)"
		if [ -n "$BOOT_TOLERATED" ]; then
			note="  + tolerated: $(printf '%s\n' "$BOOT_TOLERATED" | head -1)"
			BOOT_TOLERATED_ANY=1
		fi
		ok "clean, $warnings warning(s)$( [ -n "$note" ] && printf ', 1 known debt')"
		BOOT_REPORT+=("ok      $label$note")
	else
		printf 'FAILED\n'
		BOOT_FAILED=1
		BOOT_REPORT+=("FAILED  $label  ($log)")
	fi
}
# A binary for the host runs as itself. One for the other platform is checked
# through its pack under the host's Godot: same scripts, same resources, same
# project settings — only the engine binary differs, and that is the official
# template. The Linux server binary embeds the same pack as $PCK_SERVER_LINUX.
if [ "$HOST" = windows ]; then
	boot "game windows" game "$GAME_WIN"
	boot "server windows" server "$SERVER_WIN_CONSOLE"
	boot "directory windows" directory "$SERVER_WIN_CONSOLE"
	boot "game linux (pack)" game "$GODOT" --main-pack "$(native "$PCK_LINUX")"
	boot "server linux (pack)" server "$GODOT" --main-pack "$(native "$PCK_SERVER_LINUX")"
elif [ "$HOST" = linux ]; then
	chmod +x "$GAME_LINUX" "$SERVER_LINUX"
	boot "game linux" game "$GAME_LINUX"
	boot "server linux" server "$SERVER_LINUX"
	boot "directory linux" directory "$SERVER_LINUX"
	boot "game windows (pack)" game "$GODOT" --main-pack "$PCK_WIN"
	boot "server linux (pack)" server "$GODOT" --main-pack "$PCK_SERVER_LINUX"
else
	boot "game windows (pack)" game "$GODOT" --main-pack "$PCK_WIN"
	boot "game linux (pack)" game "$GODOT" --main-pack "$PCK_LINUX"
	boot "server linux (pack)" server "$GODOT" --main-pack "$PCK_SERVER_LINUX"
fi
[ "$BOOT_FAILED" -eq 0 ] || die "an artifact did not boot clean — nothing was packaged" "${BOOT_REPORT[@]}"

# ----------------------------------------------------------------- package

# Windows gets a zip, Linux a tar.gz: a zip made on Windows cannot carry the
# executable bit, and a Linux player who has to chmod the game before it starts
# has been handed a broken download. tar can be told the mode outright.
make_zip() { # zip <out.zip> <dir> — the dir's contents at the zip's root
	local out="$1" dir="$2"
	rm -f "$out"
	if command -v zip >/dev/null 2>&1; then
		(cd "$dir" && zip -q -X -r "$out" .)
	elif command -v 7z >/dev/null 2>&1; then
		(cd "$dir" && 7z a -tzip -bso0 -bsp0 "$(native "$out")" . >/dev/null)
	elif command -v python3 >/dev/null 2>&1 || command -v python >/dev/null 2>&1; then
		local py
		py="$(command -v python3 || command -v python)"
		(cd "$dir" && "$py" -m zipfile -c "$(native "$out")" ./*)
	else
		return 1
	fi
}
make_tgz() { # tgz <out.tar.gz> <dir> — every file executable-safe: 0755 for ELF, 0644 otherwise
	# tar and gzip are POSIX tools even in Git Bash, so they get the POSIX path:
	# handed "C:/..." tar reads "C:" as a remote host to connect to.
	local out="$1" dir="$2" f
	rm -f "$out" "${out%.gz}"
	(
		cd "$dir" || exit 1
		local first=1
		for f in *; do
			local mode=0644
			[ "$(head -c 4 "$f" | od -An -c | tr -d ' ')" = '177ELF' ] && mode=0755
			if [ "$first" -eq 1 ]; then
				tar --owner=0 --group=0 --numeric-owner --mode="$mode" -cf "${out%.gz}" "$f" || exit 1
				first=0
			else
				tar --owner=0 --group=0 --numeric-owner --mode="$mode" -rf "${out%.gz}" "$f" || exit 1
			fi
		done
	) && gzip -9 -n "${out%.gz}"
}

step "package"
ZIP_GAME_WIN="$OUT/$GAME_NAME-$VERSION-windows.zip"
ZIP_SERVER_WIN="$OUT/$SERVER_NAME-$VERSION-windows.zip"
TGZ_GAME_LINUX="$OUT/$GAME_NAME-$VERSION-linux-x86_64.tar.gz"
TGZ_SERVER_LINUX="$OUT/$SERVER_NAME-$VERSION-linux-x86_64.tar.gz"
make_zip "$ZIP_GAME_WIN" "$STAGE/game-windows" || die "could not write $ZIP_GAME_WIN" "install zip, 7z or python"
make_zip "$ZIP_SERVER_WIN" "$STAGE/server-windows" || die "could not write $ZIP_SERVER_WIN"
make_tgz "$TGZ_GAME_LINUX" "$STAGE/game-linux" || die "could not write $TGZ_GAME_LINUX"
make_tgz "$TGZ_SERVER_LINUX" "$STAGE/server-linux" || die "could not write $TGZ_SERVER_LINUX"
ok

# ------------------------------------------------------- changelog, sums

step "changelog"
PREV_TAG="$(git describe --tags --abbrev=0 "$SHA^" 2>/dev/null || true)"
CHANGELOG="$OUT/CHANGELOG-$VERSION.md"
{
	printf '# The PIT: Ascension %s\n\n' "$VERSION"
	printf 'Build %s · commit %s · %s\n\n' "$BUILD" "$SHORT" "$(git log -1 --format=%cs "$SHA")"
	printf '<!-- DRAFT, generated by tools/release.sh from commit subjects%s.\n' "${PREV_TAG:+ since $PREV_TAG}"
	printf '     Rewrite it for players before publishing: say what changed for them,\n'
	printf '     not which file moved. Delete this comment when done. -->\n\n'
	printf '## Changes\n\n'
	if [ -n "$PREV_TAG" ]; then
		git log --no-merges --reverse --format='- %s (%h)' "$PREV_TAG..$SHA"
	else
		git log --no-merges --reverse --format='- %s (%h)' "$SHA"
	fi
	printf '\n## Server\n\n'
	printf 'Protocol fingerprint `%s`. ' "${FRESH_STAMP:0:12}"
	if [ -n "$PREV_TAG" ] && ! git diff --quiet "$PREV_TAG" "$SHA" -- data/net/protocol_stamp.tres 2>/dev/null; then
		printf 'It CHANGED since %s: every dedicated server must be redeployed from this release,\n' "$PREV_TAG"
		printf 'and clients older than this one will be refused by it.\n'
	elif [ -n "$PREV_TAG" ]; then
		printf 'Unchanged since %s: servers already running it accept this client.\n' "$PREV_TAG"
	else
		printf 'No previous tag to compare against.\n'
	fi
} >"$CHANGELOG"
ok "$( [ -n "$PREV_TAG" ] && printf 'since %s, %s commit(s)' "$PREV_TAG" "$(git rev-list --no-merges --count "$PREV_TAG..$SHA")" || printf 'no previous tag: whole history')"

# --------------------------------------------------------------- manifest

# The update manifest is what a client trusts to tell it there is something
# newer. It is signed or it is not made: an unsigned manifest would be an
# invitation to anyone on the path to hand players a pack of their choosing.
#
# It is the COPY's tool that runs, inside the copy, not the working tree's.
# Before it signs, make_manifest checks what a player's game would do with the
# result — verify against the channel's public key, parse with the game's own
# parser, accept the addresses — and that check is only worth anything against
# the channel, parser and GAME_ID of the commit that was actually exported. The
# working tree's might be ahead of it, or behind. GODOT is exported so it runs
# under the same binary that did the exports.
step "update manifest"
MANIFEST_NOTE=""
MAKE_MANIFEST="$SRC/tools/update/make_manifest.sh"
if [ ! -f "$MAKE_MANIFEST" ]; then
	MANIFEST_NOTE="commit $SHORT has no tools/update/make_manifest.sh: release is unsigned and cannot auto-update"
	printf 'skipped\n'
elif [ -z "${PIT_UPDATE_KEY:-}" ]; then
	MANIFEST_NOTE="PIT_UPDATE_KEY is not set: release is unsigned and cannot auto-update"
	printf 'skipped\n'
else
	GODOT="$GODOT" bash "$MAKE_MANIFEST" --version "$VERSION" --build "$BUILD" --out "$OUT" \
		--pack "windows=$PCK_WIN" --pack "linux=$PCK_LINUX" >"$LOGS/manifest.log" 2>&1 \
		|| die "make_manifest.sh (from commit $SHORT) failed" "log: $LOGS/manifest.log" "$(tail -8 "$LOGS/manifest.log")"
	for f in manifest.json manifest.json.sig; do
		[ -s "$OUT/$f" ] || die "make_manifest.sh reported success but wrote no $f" "log: $LOGS/manifest.log"
	done
	ok "signed: manifest.json + manifest.json.sig"
fi
[ -z "$MANIFEST_NOTE" ] || printf '  note: %s\n' "$MANIFEST_NOTE"

step "SHA256SUMS"
(cd "$OUT" && find . -maxdepth 1 -type f ! -name SHA256SUMS ! -name .pit-release -printf '%f\n' | sort \
	| xargs sha256sum >SHA256SUMS) || die "could not write SHA256SUMS"
ok

# ----------------------------------------------------------------- summary

ELAPSED=$(($(date +%s) - START))
printf '\nThe PIT: Ascension %s — build %s, commit %s, built in %dm%02ds\n' \
	"$VERSION" "$BUILD" "$SHORT" $((ELAPSED / 60)) $((ELAPSED % 60))
[ -z "$PRESETS" ] || printf '  (export presets taken from %s, not from the commit)\n' "$PRESETS"
printf '\n%s/\n' "$OUT"
for f in $(cd "$OUT" && ls -1); do
	printf '  %-48s %10s\n' "$f" "$(human_size "$(file_size "$OUT/$f")")"
done
printf '\nBoot checks:\n'
printf '  %s\n' "${BOOT_REPORT[@]}"
[ "$BOOT_TOLERATED_ANY" -eq 0 ] || printf '  (tolerated lines are debts listed in tools/release/known_boot_errors.txt)\n'
cat <<EOF

Nothing has been tagged, pushed, uploaded or deployed. Next, by hand
(docs/RELEASE.md has the detail):
  1. Rewrite $(basename "$CHANGELOG") for players.
  2. Start the game from the zip on a real desktop: menu, a climb, a death, quit.
  3. git tag -a v$VERSION $SHORT -m "The PIT: Ascension $VERSION" && git push origin v$VERSION
  4. Create the GitHub release for tag v$VERSION (not a pre-release) and upload
     every file above under its own name — the manifest names the packs by file
     name under releases/download/v$VERSION/, so renaming one breaks updates.
  5. If the fingerprint changed: redeploy every dedicated server from this
     release before announcing it, or every new client will be refused.
EOF
[ -z "$MANIFEST_NOTE" ] || printf '  !  %s\n' "$MANIFEST_NOTE"
[ -n "$MANIFEST_NOTE" ] || printf '  6. Mark it the latest release: the game reads manifest.json and\n     manifest.json.sig from releases/latest/download/.\n'
