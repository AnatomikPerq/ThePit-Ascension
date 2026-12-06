# Cutting a release

One command turns a commit into everything that ships. It never tags, pushes,
uploads or deploys: those are a person's, after looking at what was built.

```bash
bash tools/release.sh 1.2.0                 # HEAD, into build/release/1.2.0/
bash tools/release.sh 1.2.0 --ref a0b33f5c  # any commit
bash tools/release.sh 1.2.0 --out build/rc  # somewhere else
bash tools/release.sh 1.2.0 --presets export_presets.cfg   # try an uncommitted preset
```

A clean run takes about five minutes on the development machine and prints one
line per step. Anything that goes wrong stops it with the reason and the log to
read. Re-running with the same arguments rebuilds from scratch into the same
folder.

## Why it is built the way it is

**From a commit, never from the working tree.** The script copies the commit
out with `git archive` into `build/release-work/<version>/src` and builds
there. A release built from a working tree contains whatever was half typed at
the time and cannot be rebuilt; one built from a commit can, byte for byte in
everything but timestamps. Uncommitted changes are not in the build, and the
script says so when there are any. `--presets` is the single exception, there
for trying an export preset before committing it, and the summary names it.

**godot_mcp is removed from the copy before Godot ever opens it.** Exporting is
an *editor-mode* run, and the plugin loaded by one injects three autoloads into
`project.godot` that then get baked into the pack. The first server pack shipped
like that and logged "Failed to instantiate an autoload" on every start. The
copy has the plugin dropped from `[editor_plugins]` and the addon folder
deleted, so nothing in it can switch the plugin back on. The same reason is why
a release must never be exported from the working tree: that editor-mode run
would also rewrite `project.godot` underneath anybody else working in it.

**The protocol stamp must be current.** After importing, the script
regenerates `data/net/protocol_stamp.tres` in the copy and stops if the hash
differs from the committed one. Shipping that commit would give players a
client whose fingerprint no deployed server has (CLAUDE.md §8). Run
`bash tools/run_tests.sh`, commit the stamp it writes, and release that commit.

**Every artifact is started and its log is read.** A release once booted fine,
showed its menu, and wrote an error to its log on every frame; nothing looked
at the log. `tools/release/boot_check.sh` starts each artifact headless, lets it
run (the game for about six seconds of menu via `--quit-after`, the server and
the directory until they are told `stop` on their console), and fails on:

- a non-zero exit, or not exiting at all within 90 s;
- any `ERROR`, `SCRIPT ERROR` or `USER ERROR` line, in stdout, in the user://
  `godot.log`, or in the server's own log;
- a server or directory that never logged `listening on` — which is what a
  server export that lost its `dedicated_server` feature looks like, since the
  check deliberately does not pass `--server`.

Each run gets a sandbox under `build/release-work/<version>/sandbox/`: `APPDATA`,
`HOME` and the XDG folders point there, so a boot check writes its settings,
save and logs there and never into a real profile (the CLAUDE.md §4 rule that a
probe never writes the player's files).

A binary for the other platform cannot run on this machine, so it is checked
through its pack under the host's Godot instead: same scripts, same resources,
same project settings, and the binary around it is the official template. On
Windows that means the Linux game and the Linux server are checked as packs; on
Linux, the Windows game is. That works because the host's Godot is the EDITOR
binary, which still accepts `--main-pack`; official release templates refuse
it. The game for the host platform is started as a player would have it: the
program, with its `.pck` beside it in the same folder. Before the boot checks,
the script also reads `application/config/version` and `/build` back out of
every pack, so a pack that somehow carried the unstamped project is caught.

**Known debts are listed, not hidden.** `tools/release/known_boot_errors.txt`
holds the error lines the check tolerates, each with the reason and what would
remove it. A tolerated line still appears in the output of every release. The
right number of entries is zero; at the time of writing there is one — the
dedicated server and directory leave GDScript resources referenced at exit.

## What it produces

In `build/release/<version>/` (the build number `<n>` is explained below):

| File | What it is | Who wants it |
| --- | --- | --- |
| `ThePitAscension-<v>-windows.zip` | the game: `ThePitAscension.exe` and `ThePitAscension.pck` beside it | players on Windows, first install |
| `ThePitAscension-<v>-linux-x86_64.tar.gz` | the game: `ThePitAscension.x86_64` and `ThePitAscension.pck` | players on Linux, first install |
| `thepit-server-<v>-windows.zip` | `thepit-server.exe` and `thepit-server.console.exe`, pack embedded | anyone hosting on Windows — start the `.console.exe`, it is the one with a console |
| `thepit-server-<v>-linux-x86_64.tar.gz` | the dedicated server, one binary, pack embedded | anyone hosting on Linux |
| `ThePitAscension-windows-b<n>.pck` | the game's pack alone — the same bytes as the `.pck` in the zip | the updater |
| `ThePitAscension-linux-b<n>.pck` | the same for Linux | the updater |
| `thepit-server-linux-b<n>.pck` | the server's pack alone | the home server, which runs a stock Godot binary with `--main-pack` (see docs/SERVER.md) |
| `manifest.json`, `manifest.json.sig` | the signed description of this build — only if signing was possible | every installed game |
| `CHANGELOG-<v>.md` | a DRAFT from the commit subjects since the previous tag | you, to rewrite |
| `SHA256SUMS` | checksums of everything above | whoever downloads it |

**Why the game has its pack beside it, and the server does not.** An update is
installed by replacing the pack next to the program (see "How an update
reaches a player" below), so the Game presets have `embed_pck=false`, and the
script stops if either game comes out without its `.pck`: an embedded pack can
never be updated. The servers are updated by redeploying them, so their pack
stays inside the binary where it cannot get separated from it.

The update packs are COPIES of the packs shipped beside the programs, not a
second export. On 7 December 2026 `--export-pack` of the same preset gave
byte-identical output, so a second export only cost time — and a copy cannot
drift from what a fresh install has, which is exactly what the updater must
replace.

Linux gets `.tar.gz` rather than `.zip` on purpose: a zip written on Windows
cannot carry the executable bit, and a game a player has to `chmod` before it
starts is a broken download. The tarball marks the binaries `0755`.

`build/release-work/<version>/` keeps the copy, the unpacked exports
(`stage/`), the sandboxes, and `logs/` — the import, every export and every boot
check. It is rebuilt on each run.

## The build number

`application/config/version` is what a player reads (`1.2.0`).
`application/config/build` is what a machine compares: an integer that only ever
goes up, so "is that newer than me" is one comparison and never a parse of
somebody's idea of what comes after 1.9. `BuildInfo` (`src/update/build_info.gd`)
reads both.

The script stamps both into the copy's `project.godot`; neither is ever
committed with a real value. The build number is `git rev-list --count <ref>`,
the number of commits reachable from the one being built. On `main`, which is
only ever pushed forward, that strictly increases from one release to the next
and can be recomputed from the commit alone. A checkout nobody stamped is
build 0, which is how the game knows it is running from somebody's working tree
and has no business updating itself.

What that rules out: releasing from a branch that is not an ancestor of the
next release. A commit on a side branch can have a higher count than a later
commit on `main`. Release from `main`.

## How an update reaches a player

The design lives in the header comments of `src/update/update_boot.gd`,
`update_installer.gd` and `update_store.gd`. In short:

1. The menu fetches `manifest.json` and `manifest.json.sig` from
   `https://github.com/AnatomikPerq/ThePit-Ascension/releases/latest/download/`
   (the addresses are in `data/update/channel.tres`). It verifies the signature
   against the public key built into that copy of the game, and offers the
   build only if its number is **higher** than its own, it is for the same
   engine, and it was not rolled back before.
2. It downloads the pack for its platform from the address written **inside the
   signed manifest**, checks size and SHA-256, and keeps it in the user
   directory.
3. On the next start, `UpdateBoot` — the first line of game code, before
   anything has loaded — checks everything again, replaces the `.pck` beside
   the program with it (the old one kept as `.old`), and starts the program
   again.
4. The new build is on probation: if it fails to come up twice, the old pack is
   put back and that build is never offered again.

Things that follow from it, and that a release has to respect:

- **Only a higher build number is ever accepted.** Re-releasing the same build
  number with a fix reaches nobody. So does a build number that went down —
  which is what `git rev-list --count` does after a history rewrite on `main`.
- **An engine upgrade is a full download, never a pack.** A pack holds resources
  for one engine build. The manifest records the engine the release was built
  with, and a game on a different engine ignores it; those players download the
  zip by hand.
- **A game unpacked somewhere it cannot write** (Program Files, a read-only
  `/opt`) cannot replace its pack, and is sent to the download page instead.
- **The `v<version>` tag and the file names are part of the contract.** The
  manifest names each pack as `releases/download/v<version>/<file name>`
  (`download_base` in the channel). Tag `v1.2.0` and upload
  `ThePitAscension-windows-b<n>.pck` under exactly that name, or every update
  download is a 404.
- **"Latest" is what the game reads.** GitHub's `releases/latest` is the newest
  release not marked pre-release. Publishing a release as latest ships it to
  every installed copy; a test build goes up as a pre-release or a draft.

## Signing: the key ceremony, once

Once, for the life of the project:

```bash
bash tools/update/make_keys.sh ~/.thepit/update_signing.key
```

It writes the **private** key to the path given — it refuses a path inside the
repository — and the **public** key into `data/update/channel.tres`, which is
committed and ships in every build. Commit the channel; a release built before
that commit cannot update and cannot be made to.

The private key is the whole of the update channel's security:

- Keep it outside the repository and back it up **offline** (a USB stick in a
  drawer, a password manager's file attachment). It never goes in a log, a
  chat, CI, or on a command line.
- **Losing it or replacing it cuts off every installed copy.** Each copy trusts
  exactly the public key it shipped with; after a new key, every player
  downloads the game by hand once more. `make_keys.sh` refuses to overwrite a
  channel that has a key unless given `--replace`.
- **Leaking it** lets whoever has it publish a build that every installed copy
  will install and run. If that happens, replace the key and tell players to
  download by hand.

## Signing each release

```bash
export PIT_UPDATE_KEY=~/.thepit/update_signing.key
bash tools/release.sh 1.2.0
```

When `PIT_UPDATE_KEY` is set and the commit being released has
`tools/update/make_manifest.sh`, the release script runs **the copy's** tool —
`bash "$SRC/tools/update/make_manifest.sh" --version <v> --build <n> --out <dir>
--pack windows=<pck> --pack linux=<pck>` — with `GODOT` set to the binary that
did the exports. The copy's, because before it signs, the tool does what a
player's game will do: verifies the signature against the channel's public key,
parses the manifest with the game's own parser, and checks the addresses are
ones the game will fetch. That check only means something against the channel
and parser of the commit that was exported, not whatever the working tree holds
today. It writes `manifest.json` and `manifest.json.sig` into the output folder;
the manifest names the bare `ThePitAscension-<platform>-b<n>.pck` packs.

When the variable is unset, or the commit has no such tool, the script says so
in one line and carries on: an unsigned release is still a release, it just
cannot be delivered by the updater. There is no way to make an unsigned
manifest, on purpose.

**What the signature protects, and what it does not.** It protects the
**network path**: nobody who can answer for the download address — GitHub, a
proxy, a hostile Wi-Fi, a DNS trick — can get a pack accepted that the key
holder did not sign, and the game re-verifies the copy it has just put beside
the program, in the folder it will run from. It does **not** protect against
somebody who can already write the player's folders: they can replace the
program itself, and no check inside that program can stop them. And it is only
as safe as the private key.

## End to end

1. **Green first.** `bash tools/run_tests.sh` on the commit, and the CI run for
   it (`.github/workflows/tests.yml`) green. If the stamp moved, commit it.
2. **Build.** `bash tools/release.sh <version>`. If no Godot editor is open, so
   much the better, but it is not required: the copy has no godot_mcp to steal
   the editor's bridge.
3. **Read the summary.** Every boot check `ok`; a tolerated line is fine only if
   it is the one already listed in `known_boot_errors.txt`.
4. **Play it by hand** — see below.
5. **Write the changelog** for players. The draft is commit subjects; a player
   wants to know what changed for them. The `## Server` section says whether
   the fingerprint changed since the last tag; keep that sentence.
6. **Tag and push the tag.**
   `git tag -a v<version> <commit> -m "The PIT: Ascension <version>"`, then
   `git push origin v<version>`. The next release's changelog starts from it.
7. **Redeploy the servers if the fingerprint changed** — before announcing, or
   every new client is refused. docs/SERVER.md has the procedure; the server
   pack and binaries are in the release.
8. **Publish the GitHub release** for tag `v<version>`, uploading every file in
   the output folder **under the name it has there**: the two zips, the two
   tarballs, the three `-b<n>.pck` packs, `manifest.json`, `manifest.json.sig`,
   `SHA256SUMS`, with the rewritten changelog as the release text. Mark it the
   latest release only when it is ready for every installed copy to take it —
   that is the moment the update goes out.

## What to check by hand

The boot check proves the artifacts start, run, stop and say nothing alarming.
It cannot prove the game is playable. Before publishing, on a real desktop with
a GPU and sound:

- Start the game **from the zip**, not from `stage/`: menu, settings, character
  select, a climb to the first upgrade, a death, the end card, quit.
- Wherever the game shows `BuildInfo.label()`, it reads
  `v<version> (build <n>)`, not `(dev)`.
- Join the redeployed server from the new client: the fingerprint matches and a
  room starts.
- If anything about the Linux build changed, start it on a Linux machine. On a
  Windows release machine the Linux binaries were only checked as packs.
- **Before any release that touched `src/update` or `export_presets.cfg`, run
  `bash tools/update/install_test.sh`.** It exports a copy of the working tree
  as build 1001, signs a build 1002 with a key made for the run, and starts the
  real exported game against it with a private user directory. Its four cases
  prove: (1) a staged, verified pack really is installed beside the program and
  the game comes up as build 1002, off probation, with nothing left over;
  (2) a staged pack with one byte changed is not installed; (3) a newly
  installed build that keeps failing to start is rolled back — the previous
  pack is back and the build is remembered as rejected; (4) notes about an
  install that did not take do not start a second one. Nothing else can check
  this: unit suites and the update probe never run an exported build, and the
  first design passed all of them while official templates refused it.
- After publishing, an installed copy of the PREVIOUS release offers the update,
  installs it, and comes up as the new build.

## What is deliberately manual

- **Tagging, pushing, uploading, deploying.** A release is the point where a
  mistake reaches players; a person looks before it does.
- **The changelog's wording.** Commit subjects are written for developers.
- **Export templates.** The script checks for them and names the missing files
  and the folder they belong in, but does not install anything into a profile.
  They come from the official `Godot_v4.7.1-stable_export_templates.tpz`
  (Editor → Manage Export Templates → Install from File). The release needs
  `windows_release_x86_64.exe`, `windows_release_x86_64_console.exe` and
  `linux_release.x86_64`.
- **macOS.** There is no preset and no template for it.

## CI

`.github/workflows/tests.yml` runs `bash tools/run_tests.sh` on every push and
pull request to `main`, on `ubuntu-latest`, with the official Godot 4.7.1 Linux
binary (checksum-pinned, cached). Like the release script it drops godot_mcp
from the checkout before importing. It also fails when the committed protocol
stamp is stale, which locally is only a notice. On failure it uploads the GdUnit
report from `reports/` and the import logs.

CI does not build releases: export templates are large, and a release is cut
deliberately, not on every push.
