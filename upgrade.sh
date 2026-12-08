#!/usr/bin/env bash
set -euo pipefail

# Resolve the directory this script lives in, through a symlink if invoked as one.
self="${BASH_SOURCE[0]}"
while [ -L "$self" ]; do
  link="$(readlink "$self")"
  case "$link" in /*) self="$link" ;; *) self="$(dirname "$self")/$link" ;; esac
done
SCRIPT_DIR="$(cd "$(dirname "$self")" && pwd)"
TARGET_DIR="$(pwd)"
# shellcheck source=lib.sh
. "$SCRIPT_DIR/lib.sh"

usage() {
  echo "Usage: upgrade.sh [--claude|--codex|--both] [--backup|--no-backup] [--replace-legacy] [--insert]"
  echo "  --claude          Upgrade a Claude Code install (the block in CLAUDE.md, skills in .claude/skills/)"
  echo "  --codex           Upgrade a Codex install (the block in AGENTS.md, skills in .agents/skills/)"
  echo "  --both            Upgrade both"
  echo "  --backup          Create .bak backups before overwriting (skip the prompt)"
  echo "  --no-backup       Do not create backups (skip the prompt); a pre-2.0 contract"
  echo "                    is backed up regardless"
  echo "  --replace-legacy  Replace a pre-2.0 klawde contract that has your changes in it,"
  echo "                    without asking (your changes stay in the backup)"
  echo "  --insert          Insert the block at the top of a CLAUDE.md/AGENTS.md that is"
  echo "                    not klawde's, without asking"
  echo "  With no target flag, the existing install is detected and you are prompted."
}

TARGET=""
BACKUP=""
INSERT="no"
REPLACE_LEGACY="no"
set_target() {
  if [ -n "$TARGET" ]; then
    echo "Error: specify only one of --claude, --codex, or --both." >&2
    exit 1
  fi
  TARGET="$1"
}
for arg in "$@"; do
  case "$arg" in
    --claude)    set_target claude ;;
    --codex)     set_target codex ;;
    --both)      set_target both ;;
    --backup)    BACKUP="yes" ;;
    --no-backup) BACKUP="no" ;;
    --insert)    INSERT="yes" ;;
    --replace-legacy) REPLACE_LEGACY="yes" ;;
    -h|--help)   usage; exit 0 ;;
    *) echo "Error: unknown argument '$arg'." >&2; usage >&2; exit 1 ;;
  esac
done

if [ "$SCRIPT_DIR" = "$TARGET_DIR" ]; then
  echo "Error: you are already in the source directory. cd to your project first."
  exit 1
fi
require_sqlite

# Detect the existing install: a contract that is or was klawde's, a file only
# a pre-2.0 install wrote, or a skill copy.
detect() { # <CLAUDE.md|AGENTS.md> <legacy files...>
  local name="$1" f
  shift
  case "$(classify_contract "$TARGET_DIR/$name")" in
    marked|legacy|legacy-edited) return 0 ;;
  esac
  for f in "$@"; do
    if [ -f "$TARGET_DIR/$f" ]; then return 0; fi
  done
  return 1
}
has_claude=0
has_codex=0
if detect CLAUDE.md "${LEGACY_CLAUDE[@]}" .claude/skills/klawde/SKILL.md; then has_claude=1; fi
if detect AGENTS.md "${LEGACY_CODEX[@]}" .agents/skills/klawde/SKILL.md; then has_codex=1; fi
DETECTED=""
if [ "$has_claude" -eq 1 ] && [ "$has_codex" -eq 1 ]; then
  DETECTED="both"
elif [ "$has_claude" -eq 1 ]; then
  DETECTED="claude"
elif [ "$has_codex" -eq 1 ]; then
  DETECTED="codex"
fi

if [ -z "$TARGET" ]; then
  echo "Upgrade for:"
  echo "[1] claude"
  echo "[2] codex"
  echo "[3] both"
  if [ -n "$DETECTED" ]; then
    echo "[Enter for detected: $DETECTED]"
  fi
  sel=""
  prompt_read sel
  case "$sel" in
    1|claude) TARGET="claude" ;;
    2|codex)  TARGET="codex" ;;
    3|both)   TARGET="both" ;;
    "")
      if [ -n "$DETECTED" ]; then
        TARGET="$DETECTED"
      else
        echo "Error: no selection given and no existing install detected." >&2; exit 1
      fi ;;
    *) echo "Error: unrecognized selection '$sel'. Expected 1, 2, or 3." >&2; exit 1 ;;
  esac
fi

if [ -z "$BACKUP" ]; then
  echo "Create .bak backups before overwriting? [Y/n]"
  ans=""
  prompt_read ans
  case "$ans" in
    n|N|no|No) BACKUP="no" ;;
    *) BACKUP="yes" ;;
  esac
fi

if [ "$has_claude" -eq 1 ] && [ "$TARGET" = "codex" ]; then
  echo "Note: an existing Claude install was detected but is NOT being upgraded (target: codex). Re-run with --claude or --both to upgrade it."
fi
if [ "$has_codex" -eq 1 ] && [ "$TARGET" = "claude" ]; then
  echo "Note: an existing Codex install was detected but is NOT being upgraded (target: claude). Re-run with --codex or --both to upgrade it."
fi

select_contracts "$TARGET"
LAYOUTS=()
if [ "$TARGET" != "codex" ]; then LAYOUTS+=(claude); fi
if [ "$TARGET" != "claude" ]; then LAYOUTS+=(codex); fi

# A log older than the shipped schema needs klawde 2.2's migration, and this
# upgrade removes the command that runs it, so it stops here. Reading the
# version is the only database access upgrade.sh makes.
if [ -f "$TARGET_DIR/changes.db" ]; then
  have="$(sqlite3 -init /dev/null -readonly "$TARGET_DIR/changes.db" 'PRAGMA user_version;' < /dev/null 2>/dev/null || true)"
  want="$(shipped_schema_version)"
  case "$have" in
    ''|*[!0-9]*) ;;
    *)
      if [ "$have" -gt 0 ] && [ "$have" -lt "$want" ]; then
        bad_dest "changes.db is schema v$have; this version needs v$want and ships no migration. Migrate it with klawde 2.2 first: check out commit 08b2a16 in the klawde checkout, run its upgrade.sh and then its upgrade_klawde command; then run this upgrade.sh again."
      fi ;;
  esac
fi

# Preflight: every destination this upgrade writes or removes. The records
# themselves are never written here.
for name in "${CONTRACT_NAMES[@]}"; do
  if [ -e "$TARGET_DIR/$name" ] || [ -L "$TARGET_DIR/$name" ]; then check_contract_dest "$TARGET_DIR/$name"; fi
done
for f in "${KLAWDE_ROOT_FILES[@]}"; do check_dest "$TARGET_DIR/$f"; done
for f in "${RETIRED_ROOT_FILES[@]}"; do
  if [ -f "$TARGET_DIR/$f" ] && [ ! -w "$TARGET_DIR" ]; then bad_dest "cannot remove $f: the project directory is not writable."; fi
done
for layout in "${LAYOUTS[@]}"; do
  if [ "$layout" = "claude" ]; then set -- "${LEGACY_CLAUDE[@]}"; else set -- "${LEGACY_CODEX[@]}"; fi
  for f in "$@"; do
    if [ -f "$TARGET_DIR/$f" ] && [ ! -w "$(dirname "$TARGET_DIR/$f")" ]; then
      bad_dest "cannot remove $f: its directory is not writable."
    fi
  done
done
while IFS= read -r root; do
  if [ "$BACKUP" = "yes" ] && [ -d "$root" ] && [ ! -w "$root" ]; then
    bad_dest "cannot back up $(rel "$root")/skills: its directory is not writable."
  fi
  for s in "${KLAWDE_SKILLS[@]}"; do
    if [ -L "$root/skills/$s" ]; then
      bad_dest "$(rel "$root/skills/$s") is a symlink; remove it first."
    else
      check_dest "$root/skills/$s/SKILL.md"
    fi
  done
  for s in "${RETIRED_SKILLS[@]}"; do
    if [ -e "$root/skills/$s" ] && [ ! -w "$root/skills" ]; then
      bad_dest "cannot remove $(rel "$root")/skills/$s: its directory is not writable."
    fi
  done
done <<< "$(copy_roots "$TARGET")"
gate_preflight

# Every question is asked before the first write.
decide_contracts upgrade

echo ""
echo "Upgrading klawde in $TARGET_DIR (target: $TARGET, backups: $BACKUP)"
echo ""

# klawde-records.sh is klawde's: overwritten, or restored when missing.
refresh_root_file() { # <name>
  local src="$SCRIPT_DIR/template/$1" dst="$TARGET_DIR/$1"
  if [ -e "$dst" ] && cmp -s "$src" "$dst"; then
    echo "$1 is already current."
    return 0
  fi
  if [ -e "$dst" ]; then maybe_backup "$dst"; fi
  cp "$src" "$dst"
  echo "Wrote $1."
}

# From the first write onward, an abort must say the install may be partial.
WRITES_STARTED=0
on_fail() {
  echo "" >&2
  if [ "$WRITES_STARTED" -eq 1 ]; then
    echo "Error: the upgrade did NOT complete; this install may be partially updated." >&2
  else
    echo "Error: the upgrade did not start; nothing was changed." >&2
  fi
  echo "Fix the problem above and re-run upgrade.sh." >&2
}
trap 'if [ $? -ne 0 ]; then on_fail; fi' EXIT

WRITES_STARTED=1
apply_contracts
for f in "${KLAWDE_ROOT_FILES[@]}"; do refresh_root_file "$f"; done
for layout in "${LAYOUTS[@]}"; do remove_stale "$layout"; done
while IFS= read -r root; do copy_skills "$root"; done <<< "$(copy_roots "$TARGET")"
remove_retired_root

trap - EXIT
echo ""
echo "Done. Upgrade complete at $TARGET_DIR (target: $TARGET, source version: $(source_version))"
echo ""
echo "Start a session (restart one that is open) and run /klawde in Claude Code, or \$klawde in Codex."
if [ ! -f "$TARGET_DIR/guidelines.md" ]; then
  echo "guidelines.md is never written by an upgrade. If you do not have one and want it, copy template/guidelines.md from the klawde checkout."
elif ! cmp -s "$SCRIPT_DIR/template/guidelines.md" "$TARGET_DIR/guidelines.md"; then
  echo "guidelines.md is never written by an upgrade, and yours differs from klawde's current defaults. To compare them:"
  printf '  diff guidelines.md %q\n' "$SCRIPT_DIR/template/guidelines.md"
fi
if grep -q 'klawde-sql\.md' "$TARGET_DIR/guidelines.md" 2>/dev/null; then
  echo "Your guidelines.md still names klawde-sql.md in Core rule 2; the harness now writes its log through klawde-records.sh."
fi
