#!/usr/bin/env bash
# Dev-only: run setup.sh and upgrade.sh in throwaway projects (mktemp -d + git
# init) and check what they leave behind. Prints the file set of each install
# mode and one PASS/FAIL line per case; exits 1 when any case fails.
#   scripts/dry-install.sh                    run with the bash on PATH
#   KLAWDE_BASH=/bin/bash scripts/dry-install.sh   run the scripts under another bash (macOS 3.2)
# The check helpers (same_file, has, rc_is, ...) are called by name through expect.
# shellcheck disable=SC2329
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT_DIR="$REPO"
TARGET_DIR="$REPO"
# shellcheck source=SCRIPTDIR/../lib.sh
. "$REPO/lib.sh"
RUN_BASH="${KLAWDE_BASH:-bash}"
V="$(klawde_major)"
LEGACY_COMMIT=04db39b
V22_COMMIT=08b2a16

# Every throwaway directory is a fresh mktemp -d under one root, removed on exit.
ROOT="$(mktemp -d "${TMPDIR:-/tmp}/klawde-dry.XXXXXX")"
ROOT="$(cd "$ROOT" && pwd -P)"
trap 'rm -rf "$ROOT"' EXIT
tmpdir() { mktemp -d "$ROOT/d.XXXXXX"; }
WORK="$(tmpdir)"
BLOCK="$WORK/block"
contract_block > "$BLOCK"

FAILED=0
CASE_ERR=""
expect() { # <description> <command...>: record a failed expectation for the current case
  local what="$1"; shift
  if ! "$@"; then CASE_ERR="$CASE_ERR; $what"; fi
}
report() { # <case name>
  if [ -z "$CASE_ERR" ]; then echo "PASS  $1"; else echo "FAIL  $1:${CASE_ERR#;}"; FAILED=1; fi
  CASE_ERR=""
}
newproj() { local d; d="$(tmpdir)"; git -C "$d" init -q; echo "$d"; }

# run <dir> <script> <args...>: OUT gets stdout+stderr, RC the exit code; stdin is closed.
OUT=""
RC=0
run() {
  local d="$1" script="$2"; shift 2
  if OUT="$(cd "$d" && "$RUN_BASH" "$REPO/$script" "$@" < /dev/null 2>&1)"; then RC=0; else RC=$?; fi
}

files_of() { (cd "$1" && find . -path ./.git -prune -o \( -type f -o -type l \) -print | LC_ALL=C sort); }
same_file() { cmp -s "$1" "$2"; }
is_block() { cmp -s "$BLOCK" "$1"; }
one_marker() { [ "$(grep -c "^<!-- klawde:begin v$V -->" "$1")" = "1" ]; }
has() { grep -qF -- "$1" <<< "$OUT"; }
lacks() { ! grep -qF -- "$1" <<< "$OUT"; }
rc_is() { [ "$RC" = "$1" ]; }
absent() { [ ! -e "$1" ] && [ ! -L "$1" ]; }
regular() { [ -f "$1" ] && [ ! -L "$1" ]; }
count_glob() { # <dir> <pattern>
  local n=0 f
  for f in "$1"/$2; do if [ -e "$f" ]; then n=$((n + 1)); fi; done
  echo "$n"
}

# Copy every file but .git, so a later run can be compared byte for byte.
snapshot() { # <project> <dest>
  local f
  mkdir -p "$2"
  while IFS= read -r f; do
    mkdir -p "$2/$(dirname "$f")"
    cp -P "$1/$f" "$2/$f"
  done <<< "$(files_of "$1")"
}
same_tree() { # <snapshot> <project>
  local f
  [ "$(files_of "$1")" = "$(files_of "$2")" ] || return 1
  while IFS= read -r f; do
    if [ -L "$2/$f" ]; then [ "$(readlink "$1/$f")" = "$(readlink "$2/$f")" ] || return 1
    else cmp -s "$1/$f" "$2/$f" || return 1; fi
  done <<< "$(files_of "$2")"
}
# upgrade.sh twice; every file byte-identical between the runs.
idempotent() { # <project> <args...>
  local d="$1" snap; shift
  snap="$(tmpdir)"
  run "$d" upgrade.sh "$@"
  [ "$RC" = 0 ] || { CASE_ERR="$CASE_ERR; first upgrade.sh exited $RC: $(printf '%s' "$OUT" | tail -1)"; return 0; }
  snapshot "$d" "$snap"
  run "$d" upgrade.sh "$@"
  [ "$RC" = 0 ] || { CASE_ERR="$CASE_ERR; second upgrade.sh exited $RC"; return 0; }
  same_tree "$snap" "$d" || CASE_ERR="$CASE_ERR; files differ between two upgrade.sh runs"
}

expected_files() { # <claude|codex|both>
  {
    echo ./guidelines.md
    local f
    for f in "${KLAWDE_ROOT_FILES[@]}"; do echo "./$f"; done
    if [ "$1" != "codex" ]; then echo ./CLAUDE.md; fi
    if [ "$1" != "claude" ]; then echo ./AGENTS.md; fi
    local root s
    for root in .claude .agents; do
      if [ "$root" = ".claude" ] && [ "$1" = "codex" ]; then continue; fi
      if [ "$root" = ".agents" ] && [ "$1" = "claude" ]; then continue; fi
      for s in "${KLAWDE_SKILLS[@]}"; do
        (cd "$REPO/skills" && find "$s" -type f ! -name .DS_Store) | sed "s#^#./$root/skills/#"
      done
    done
  } | LC_ALL=C sort
}

# 1. The three install modes: file set, block, skill copies, idempotent upgrade.
mode_case() { # <label> <target> <setup args...>
  local label="$1" target="$2" d name s root f; shift 2
  d="$(newproj)"
  run "$d" setup.sh "$@"
  echo "--- setup.sh $* : find . -type f | sort (.git excluded)"
  files_of "$d" | sed 's/^/  /'
  expect "setup.sh exited $RC: $(printf '%s' "$OUT" | tail -1)" rc_is 0
  expect "file set differs from expected" [ "$(files_of "$d")" = "$(expected_files "$target")" ]
  for name in CLAUDE.md AGENTS.md; do
    if [ -e "$d/$name" ]; then
      expect "$name is not exactly the block" is_block "$d/$name"
      expect "$name marker count is not 1" one_marker "$d/$name"
    fi
  done
  expect "guidelines.md differs from template" same_file "$REPO/template/guidelines.md" "$d/guidelines.md"
  for f in "${KLAWDE_ROOT_FILES[@]}"; do expect "$f differs from template" same_file "$REPO/template/$f" "$d/$f"; done
  expect "setup output lacks the skills line" has "The klawde skills are in the project:"
  for root in .claude .agents; do
    [ -d "$d/$root/skills" ] || continue
    for s in "${KLAWDE_SKILLS[@]}"; do
      expect "$root/skills/$s differs from skills/$s" dir_same "$REPO/skills/$s" "$d/$root/skills/$s"
    done
  done
  idempotent "$d" "--$target" --no-backup
  expect "file set changed after upgrade.sh" [ "$(files_of "$d")" = "$(expected_files "$target")" ]
  report "$label (setup.sh $*; upgrade.sh --$target --no-backup twice, byte-identical)"
}
mode_case "mode claude" claude --claude
mode_case "mode codex" codex --codex
mode_case "mode both" both --both
echo ""

legacy_claude_files() { # <project>
  mkdir -p "$1/.claude/commands"
  git -C "$REPO" show "$LEGACY_COMMIT:template/CLAUDE.md" > "$1/CLAUDE.md"
  local c
  for c in klawde close upgrade_klawde; do
    git -C "$REPO" show "$LEGACY_COMMIT:template/$c.md" > "$1/.claude/commands/$c.md"
  done
  git -C "$REPO" show "$LEGACY_COMMIT:template/changes-schema.sql" > "$1/.claude/changes-schema.sql"
}
no_legacy() { # <project> <claude|codex>
  local f
  local -a list
  if [ "$2" = "claude" ]; then list=("${LEGACY_CLAUDE[@]}"); else list=("${LEGACY_CODEX[@]}"); fi
  for f in "${list[@]}"; do [ -e "$1/$f" ] && return 1; done
  return 0
}

# 2. Legacy: a pre-2.0 CLAUDE.md, byte-identical to a shipped one, plus its commands.
d="$(newproj)"
legacy_claude_files "$d"
cp "$d/CLAUDE.md" "$WORK/legacy-orig"
run "$d" upgrade.sh --claude --backup
expect "upgrade.sh exited $RC: $(printf '%s' "$OUT" | tail -1)" rc_is 0
expect "CLAUDE.md is not exactly the block" is_block "$d/CLAUDE.md"
expect "marker count is not 1" one_marker "$d/CLAUDE.md"
expect "pre-2.0 files remain" no_legacy "$d" claude
expect "no single CLAUDE.md backup" [ "$(count_glob "$d" 'CLAUDE.md.bak.*')" = 1 ]
for b in "$d"/CLAUDE.md.bak.*; do expect "backup differs from the original" same_file "$WORK/legacy-orig" "$b"; done
expect "no v1-replaced note" has "was klawde's v1 contract; replaced whole"
expect "a prompt was shown" lacks "[y/N]"
for f in "${KLAWDE_ROOT_FILES[@]}"; do expect "$f not written" same_file "$REPO/template/$f" "$d/$f"; done
expect "guidelines.md was written" absent "$d/guidelines.md"
expect "skills not copied" dir_same "$REPO/skills/klawde" "$d/.claude/skills/klawde"
expect "a skills backup with nothing to save" [ "$(count_glob "$d/.claude" 'skills.bak.*')" = 0 ]
report "legacy CLAUDE.md (upgrade.sh --claude --backup: replaced without a prompt, stale files gone, skills copied, backup kept)"

# 3. Legacy Codex: AGENTS.md as that commit's rewrite_codex produced it; the
# backup is forced even under --no-backup, the pre-2.0 skill folders of current
# commands become full copies, and the retired ones go.
d="$(newproj)"
fn="$(git -C "$REPO" show "$LEGACY_COMMIT:lib.sh" | awk '/^rewrite_codex\(\) *\{/ { f = 1 } f { print } f && /^}/ { exit }')"
git -C "$REPO" show "$LEGACY_COMMIT:template/CLAUDE.md" > "$WORK/raw"
( eval "$fn"; rewrite_codex "$WORK/raw" ) > "$d/AGENTS.md"
for s in klawde close upgrade_klawde klawdeupgrade; do
  mkdir -p "$d/.agents/skills/$s"
  printf -- '---\nname: %s\n---\n' "$s" > "$d/.agents/skills/$s/SKILL.md"
done
git -C "$REPO" show "$LEGACY_COMMIT:template/changes-schema.sql" > "$d/.agents/changes-schema.sql"
run "$d" upgrade.sh --codex --no-backup
expect "upgrade.sh exited $RC: $(printf '%s' "$OUT" | tail -1)" rc_is 0
expect "AGENTS.md is not exactly the block" is_block "$d/AGENTS.md"
expect "pre-2.0 files remain" no_legacy "$d" codex
expect "retired skill folder remains" absent "$d/.agents/skills/klawdeupgrade"
for s in klawde close; do
  expect ".agents/skills/$s is not a full copy" dir_same "$REPO/skills/$s" "$d/.agents/skills/$s"
done
expect "retired upgrade_klawde folder remains" absent "$d/.agents/skills/upgrade_klawde"
expect "no forced AGENTS.md backup" [ "$(count_glob "$d" 'AGENTS.md.bak.*')" = 1 ]
report "legacy AGENTS.md (upgrade.sh --codex --no-backup: recognized by hash, forced backup, .agents/skills/<name> replaced by full copies)"

# 4. Legacy, edited: a closed stdin stops before any write; --replace-legacy replaces.
d="$(newproj)"
legacy_claude_files "$d"
echo "One line the user added." >> "$d/CLAUDE.md"
cp "$d/CLAUDE.md" "$WORK/edited-orig"
snap="$(tmpdir)"; snapshot "$d" "$snap"
run "$d" upgrade.sh --claude --backup
expect "exit code $RC, expected 1" rc_is 1
expect "no 'Nothing was changed'" has "Nothing was changed"
expect "files changed after the refused run" same_tree "$snap" "$d"
run "$d" upgrade.sh --claude --backup --replace-legacy
expect "--replace-legacy run exited $RC: $(printf '%s' "$OUT" | tail -1)" rc_is 0
expect "CLAUDE.md is not exactly the block" is_block "$d/CLAUDE.md"
expect "pre-2.0 files remain" no_legacy "$d" claude
for b in "$d"/CLAUDE.md.bak.*; do
  expect "backup lacks the appended line" grep -qF "One line the user added." "$b"
  expect "backup differs from the edited file" same_file "$WORK/edited-orig" "$b"
done
expect "no single CLAUDE.md backup" [ "$(count_glob "$d" 'CLAUDE.md.bak.*')" = 1 ]
report "legacy-edited CLAUDE.md (stdin closed: exit 1, nothing changed; --replace-legacy: replaced, appended line in the backup)"

# 4b. Legacy, edited, from an older contract (397b28b, "## Project Records"
# era): still recognized as klawde's, not taken for a foreign file.
d="$(newproj)"
git -C "$REPO" show "397b28b:template/CLAUDE.md" > "$d/CLAUDE.md"
echo "One line the user added." >> "$d/CLAUDE.md"
cp "$d/CLAUDE.md" "$WORK/old-edited-orig"
snap="$(tmpdir)"; snapshot "$d" "$snap"
run "$d" upgrade.sh --claude --backup
expect "exit code $RC, expected 1" rc_is 1
expect "not asked as a v1 contract" has "is a klawde v1 contract with changes after it"
expect "no 'Nothing was changed'" has "Nothing was changed"
expect "files changed after the refused run" same_tree "$snap" "$d"
run "$d" upgrade.sh --claude --backup --replace-legacy
expect "--replace-legacy run exited $RC: $(printf '%s' "$OUT" | tail -1)" rc_is 0
expect "CLAUDE.md is not exactly the block" is_block "$d/CLAUDE.md"
expect "no single CLAUDE.md backup" [ "$(count_glob "$d" 'CLAUDE.md.bak.*')" = 1 ]
for b in "$d"/CLAUDE.md.bak.*; do
  expect "backup lacks the appended line" grep -qF "One line the user added." "$b"
  expect "backup differs from the edited file" same_file "$WORK/old-edited-orig" "$b"
done
report "legacy-edited older CLAUDE.md (397b28b + one line; stdin closed: exit 1, nothing changed; --replace-legacy: replaced, appended line in the backup)"

# 5. Foreign: the user's text stays below the block, byte for byte, through setup and upgrade.
d="$(newproj)"
# shellcheck disable=SC2016
printf '# My project\n\nRules with `code`, $HOME and a CRLF line\r\nand no final newline' > "$d/CLAUDE.md"
cp "$d/CLAUDE.md" "$WORK/foreign-orig"
run "$d" setup.sh --claude
expect "without --insert: exit code $RC, expected 1" rc_is 1
expect "without --insert: no 'Nothing was changed'" has "Nothing was changed"
expect "without --insert: files were written" [ "$(files_of "$d")" = "./CLAUDE.md" ]
{ cat "$BLOCK"; printf '\n'; cat "$WORK/foreign-orig"; } > "$WORK/foreign-want"
run "$d" setup.sh --claude --insert
expect "setup.sh --insert exited $RC: $(printf '%s' "$OUT" | tail -1)" rc_is 0
expect "CLAUDE.md is not block + blank line + the user's bytes" same_file "$WORK/foreign-want" "$d/CLAUDE.md"
expect "marker count is not 1" one_marker "$d/CLAUDE.md"
expect "no single CLAUDE.md backup from setup.sh" [ "$(count_glob "$d" 'CLAUDE.md.bak.*')" = 1 ]
for b in "$d"/CLAUDE.md.bak.*; do expect "backup differs from the original" same_file "$WORK/foreign-orig" "$b"; done
idempotent "$d" --claude --no-backup
expect "user text changed by upgrade.sh" same_file "$WORK/foreign-want" "$d/CLAUDE.md"
report "foreign CLAUDE.md (setup.sh --claude --insert: original backed up, user text below the block byte-identical, kept by upgrade.sh)"

# 6. Marked file with content on both sides: only the block between the markers changes.
d="$(newproj)"
{ printf 'Above the block.\n'; printf '<!-- klawde:begin v%s -->\nan old body\n<!-- klawde:end -->\n' "$V"; printf 'Below the block.\n'; } > "$d/CLAUDE.md"
{ printf 'Above the block.\n'; cat "$BLOCK"; printf 'Below the block.\n'; } > "$WORK/marked-want"
idempotent "$d" --claude --no-backup
expect "CLAUDE.md is not above + block + below" same_file "$WORK/marked-want" "$d/CLAUDE.md"
report "marked CLAUDE.md (upgrade.sh replaces only between the markers)"

# 7. Symlink in the project: CLAUDE.md -> AGENTS.md, --both writes one file, one block.
d="$(newproj)"
ln -s AGENTS.md "$d/CLAUDE.md"
run "$d" setup.sh --both
expect "setup.sh exited $RC: $(printf '%s' "$OUT" | tail -1)" rc_is 0
expect "CLAUDE.md is no longer a symlink" [ -L "$d/CLAUDE.md" ]
expect "AGENTS.md is not a regular file" regular "$d/AGENTS.md"
expect "AGENTS.md is not exactly the block" is_block "$d/AGENTS.md"
expect "marker count through the link is not 1" one_marker "$d/CLAUDE.md"
expect "file set differs" [ "$(files_of "$d")" = "$(expected_files both)" ]
idempotent "$d" --both --no-backup
expect "AGENTS.md is not exactly the block after upgrade" is_block "$d/AGENTS.md"
report "symlink CLAUDE.md -> AGENTS.md (setup.sh --both: one target file, one block)"

# 8. Symlink out of the project: refused, nothing written.
d="$(newproj)"
outside="$(tmpdir)"
ln -s "$outside/CLAUDE.md" "$d/CLAUDE.md"
run "$d" setup.sh --claude
expect "exit code $RC, expected 1" rc_is 1
expect "no 'outside this project'" has "outside this project"
expect "files were written in the project" [ "$(files_of "$d")" = "./CLAUDE.md" ]
expect "a file was written outside" [ -z "$(ls -A "$outside")" ]
report "symlink out of the project (setup.sh --claude: refused, nothing written)"

# 9. Broken markers: refused with line numbers, nothing written.
d="$(newproj)"
{ cat "$BLOCK"; cat "$BLOCK"; } > "$d/CLAUDE.md"
cp "$d/CLAUDE.md" "$WORK/broken-orig"
run "$d" upgrade.sh --claude --no-backup
expect "exit code $RC, expected 1" rc_is 1
expect "no marker report" has "line 1: <!-- klawde:begin v$V -->"
expect "CLAUDE.md changed" same_file "$WORK/broken-orig" "$d/CLAUDE.md"
expect "files were written" [ "$(files_of "$d")" = "./CLAUDE.md" ]
report "marked-broken CLAUDE.md (upgrade.sh: refused, nothing changed)"

# 10. An edited skill copy: upgrade.sh replaces it without a prompt. --backup
# saves it beside skills/, where no harness loads it; --no-backup saves nothing.
d="$(newproj)"
run "$d" setup.sh --claude
echo "One line the user added." >> "$d/.claude/skills/close/SKILL.md"
cp "$d/.claude/skills/close/SKILL.md" "$WORK/edited-skill"
run "$d" upgrade.sh --claude --backup
expect "upgrade.sh --backup exited $RC: $(printf '%s' "$OUT" | tail -1)" rc_is 0
expect "a prompt was shown" lacks "[y/N]"
expect "close was not replaced" dir_same "$REPO/skills/close" "$d/.claude/skills/close"
expect "no single skills backup" [ "$(count_glob "$d/.claude" 'skills.bak.*')" = 1 ]
expect "a backup landed inside skills/" [ "$(count_glob "$d/.claude/skills" '*.bak*')" = 0 ]
for b in "$d"/.claude/skills.bak.*; do
  expect "backup differs from the edited file" same_file "$WORK/edited-skill" "$b/close/SKILL.md"
  expect "a current skill was backed up" absent "$b/klawde"
done
idempotent "$d" --claude --backup
echo "One line the user added." >> "$d/.claude/skills/close/SKILL.md"
run "$d" upgrade.sh --claude --no-backup
expect "upgrade.sh --no-backup exited $RC: $(printf '%s' "$OUT" | tail -1)" rc_is 0
expect "close was not replaced under --no-backup" dir_same "$REPO/skills/close" "$d/.claude/skills/close"
expect "--no-backup added a backup" [ "$(count_glob "$d/.claude" 'skills.bak.*')" = 1 ]
report "edited skill copy (upgrade.sh: replaced without a prompt; --backup keeps it beside skills/, --no-backup does not)"

# 11. setup.sh over a differing copy: a closed stdin stops before any write.
d="$(newproj)"
run "$d" setup.sh --claude
echo "One line the user added." >> "$d/.claude/skills/close/SKILL.md"
snap="$(tmpdir)"; snapshot "$d" "$snap"
run "$d" setup.sh --claude
expect "exit code $RC, expected 1" rc_is 1
expect "not asked about the copy" has "already holds different copies of: close"
expect "files changed after the refused run" same_tree "$snap" "$d"
report "edited skill copy under setup.sh (stdin closed: exit 1, nothing changed)"

# 12. A 2.2 install on both harnesses. Upgrading one keeps klawde-sql.md while the
# other contract is still v2, and leaves the other harness's folders alone; upgrading
# the second removes it. Each upgraded root loses the retired upgrade_klawde folder.
d="$(newproj)"
{ printf '<!-- klawde:begin v2 -->\n'; git -C "$REPO" show "$V22_COMMIT:template/contract.md"; printf '<!-- klawde:end -->\n'; } > "$WORK/block22"
cp "$WORK/block22" "$d/CLAUDE.md"
cp "$WORK/block22" "$d/AGENTS.md"
git -C "$REPO" show "$V22_COMMIT:template/klawde-sql.md" > "$d/klawde-sql.md"
for root in .claude .agents; do
  for s in klawde close upgrade_klawde interrogate survey kleanup; do
    mkdir -p "$d/$root/skills/$s"
    git -C "$REPO" show "$V22_COMMIT:skills/$s/SKILL.md" > "$d/$root/skills/$s/SKILL.md"
  done
done
run "$d" upgrade.sh --claude --no-backup
expect "upgrade.sh --claude exited $RC: $(printf '%s' "$OUT" | tail -1)" rc_is 0
expect "CLAUDE.md is not exactly the block" is_block "$d/CLAUDE.md"
expect "klawde-sql.md removed while AGENTS.md is v2" regular "$d/klawde-sql.md"
expect "no note that klawde-sql.md was kept" has "Kept klawde-sql.md"
expect ".claude/skills/upgrade_klawde remains" absent "$d/.claude/skills/upgrade_klawde"
expect ".agents/skills/upgrade_klawde was touched" regular "$d/.agents/skills/upgrade_klawde/SKILL.md"
expect "AGENTS.md was touched" same_file "$WORK/block22" "$d/AGENTS.md"
run "$d" upgrade.sh --codex --no-backup
expect "upgrade.sh --codex exited $RC: $(printf '%s' "$OUT" | tail -1)" rc_is 0
expect "AGENTS.md is not exactly the block" is_block "$d/AGENTS.md"
expect "klawde-sql.md remains after both upgrades" absent "$d/klawde-sql.md"
expect ".agents/skills/upgrade_klawde remains" absent "$d/.agents/skills/upgrade_klawde"
for root in .claude .agents; do
  for s in "${KLAWDE_SKILLS[@]}"; do expect "$root/skills/$s is not a full copy" dir_same "$REPO/skills/$s" "$d/$root/skills/$s"; done
done
report "2.2 install on both harnesses (--claude keeps klawde-sql.md for the v2 AGENTS.md; --codex removes it; upgrade_klawde folders go per root)"

# 13. A log older than the shipped schema: upgrade.sh refuses before any write,
# since it would remove the 2.2 command that migrates it.
d="$(newproj)"
run "$d" setup.sh --claude
git -C "$REPO" show "185c63a:template/changes-schema.sql" | sqlite3 -bail "$d/changes.db"
snap="$(tmpdir)"; snapshot "$d" "$snap"
run "$d" upgrade.sh --claude --no-backup
expect "exit code $RC, expected 1" rc_is 1
expect "no migration message" has "ships no migration"
expect "no 'Nothing was changed'" has "Nothing was changed"
expect "files changed after the refused run" same_tree "$snap" "$d"
report "pre-v8 changes.db (upgrade.sh refuses: exit 1, nothing changed)"

echo ""
# shellcheck disable=SC2016
if [ "$FAILED" -eq 0 ]; then echo "dry-install.sh: all cases passed ($("$RUN_BASH" -c 'echo "bash $BASH_VERSION"'))."; else echo "dry-install.sh: FAILED."; fi
exit "$FAILED"
