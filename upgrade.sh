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
  echo "Usage: upgrade.sh [--claude|--codex|--both] [--backup|--no-backup] [--copy] [--replace-legacy] [--insert]"
  echo "  --claude          Upgrade a Claude Code install (the block in CLAUDE.md)"
  echo "  --codex           Upgrade a Codex install (the block in AGENTS.md)"
  echo "  --both            Upgrade both"
  echo "  --backup          Create .bak backups before overwriting (skip the prompt)"
  echo "  --no-backup       Do not create backups (skip the prompt); a pre-2.0 contract"
  echo "                    is backed up regardless"
  echo "  --copy            Refresh the skill copies in .claude/skills/ and/or .agents/skills/"
  echo "  --replace-legacy  Replace a pre-2.0 klawde contract that has your changes in it,"
  echo "                    without asking (your changes stay in the backup)"
  echo "  --insert          Insert the block at the top of a CLAUDE.md/AGENTS.md that is"
  echo "                    not klawde's, without asking"
  echo "  With no target flag, the existing install is detected and you are prompted."
}

TARGET=""
BACKUP=""
COPY="no"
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
    --copy)      COPY="yes" ;;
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

# Preflight: every destination this upgrade writes or removes. The records
# themselves are never touched here; the `upgrade_klawde` command migrates them.
for name in "${CONTRACT_NAMES[@]}"; do
  if [ -e "$TARGET_DIR/$name" ] || [ -L "$TARGET_DIR/$name" ]; then check_contract_dest "$TARGET_DIR/$name"; fi
done
for f in "${KLAWDE_ROOT_FILES[@]}"; do check_dest "$TARGET_DIR/$f"; done
for layout in "${LAYOUTS[@]}"; do
  if [ "$layout" = "claude" ]; then set -- "${LEGACY_CLAUDE[@]}"; else set -- "${LEGACY_CODEX[@]}"; fi
  for f in "$@"; do
    if [ -f "$TARGET_DIR/$f" ] && [ ! -w "$(dirname "$TARGET_DIR/$f")" ]; then
      bad_dest "cannot remove $f: its directory is not writable."
    fi
  done
done
if [ "$COPY" = "yes" ]; then
  while IFS= read -r root; do
    for s in "${KLAWDE_SKILLS[@]}"; do
      if [ -L "$root/skills/$s" ]; then
        bad_dest "$(rel "$root/skills/$s") is a symlink; remove it first."
      else
        check_dest "$root/skills/$s/SKILL.md"
      fi
    done
  done <<< "$(copy_roots "$TARGET")"
fi
gate_preflight

# Every question is asked before the first write.
decide_contracts upgrade

echo ""
echo "Upgrading klawde in $TARGET_DIR (target: $TARGET, backups: $BACKUP)"
echo ""

# klawde-sql.md is klawde's: overwritten, or restored when missing.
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
STALE_COPIES=""
while IFS= read -r root; do
  if [ "$COPY" = "yes" ]; then
    copy_skills "$root"
  elif [ -f "$root/skills/klawde/SKILL.md" ] && [ -f "$root/skills/klawde/agents/openai.yaml" ]; then
    STALE_COPIES="$STALE_COPIES $(rel "$root")/skills/"
  fi
done <<< "$(copy_roots "$TARGET")"

trap - EXIT
echo ""
echo "Done. Upgrade complete at $TARGET_DIR (target: $TARGET, source version: $(source_version))"
echo ""
if [ "$COPY" = "yes" ]; then
  echo "Commands come from the skill copies refreshed above. Pick one: the plugin or these copies; with both, every command appears twice."
else
  echo "Commands now come from the klawde plugin. If /klawde (Claude Code) or \$klawde:klawde (Codex) is not found, install it:"
  print_plugin_install "$TARGET"
  print_plugin_update "$TARGET"
  if [ -n "$STALE_COPIES" ]; then
    echo "Skill copies were found in:$STALE_COPIES and were not refreshed. Re-run with --copy to refresh them, or delete them if you use the plugin."
  fi
fi
echo ""
echo "The upgrade runs in three steps:"
echo "  1. Install or update the plugin (or re-run with --copy)."
echo "  2. Run upgrade.sh (this step, done)."
echo "  3. Start a session (restart one that is open) and run /klawde in Claude Code, or \$klawde:klawde in Codex (\$klawde with --copy). It sends you to /upgrade_klawde (\$klawde:upgrade_klawde) only if changes.db's schema is older than this version's."
echo "guidelines.md is never written by an upgrade. If you do not have one and want it, copy template/guidelines.md from the klawde checkout."
