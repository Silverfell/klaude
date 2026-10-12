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
  echo "Usage: setup.sh [--claude|--codex|--both] [--copy] [--insert] [--replace-legacy]"
  echo "  --claude          Install for Claude Code (the klawde block in CLAUDE.md)"
  echo "  --codex           Install for Codex (the klawde block in AGENTS.md)"
  echo "  --both            Install for both"
  echo "  --copy            Also copy the skills into .claude/skills/ and/or .agents/skills/,"
  echo "                    instead of installing the plugin. Pick one: plugin or copy."
  echo "  --insert          Insert the block at the top of an existing CLAUDE.md/AGENTS.md"
  echo "                    that is not klawde's, without asking"
  echo "  --replace-legacy  Replace a pre-2.0 klawde contract that has your changes in it,"
  echo "                    without asking (your changes stay in the backup)"
  echo "  With no target flag, you are prompted to choose."
}

TARGET=""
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
    --claude) set_target claude ;;
    --codex)  set_target codex ;;
    --both)   set_target both ;;
    --copy)   COPY="yes" ;;
    --insert) INSERT="yes" ;;
    --replace-legacy) REPLACE_LEGACY="yes" ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Error: unknown argument '$arg'." >&2; usage >&2; exit 1 ;;
  esac
done

if [ "$SCRIPT_DIR" = "$TARGET_DIR" ]; then
  echo "Error: you are already in the source directory. cd to your project first."
  exit 1
fi
require_sqlite

if [ -z "$TARGET" ]; then
  echo "Install for:"
  echo "[1] claude"
  echo "[2] codex"
  echo "[3] both"
  prompt_read sel
  case "$sel" in
    1|claude) TARGET="claude" ;;
    2|codex)  TARGET="codex" ;;
    3|both)   TARGET="both" ;;
    *) echo "Error: unrecognized selection '$sel'. Expected 1, 2, or 3." >&2; exit 1 ;;
  esac
fi

select_contracts "$TARGET"

# Refuse unwritable, blocked, symlinked-out and broken destinations before any write.
for name in "${CONTRACT_NAMES[@]}"; do check_contract_dest "$TARGET_DIR/$name"; done
check_dest "$TARGET_DIR/guidelines.md"
for f in "${KLAWDE_ROOT_FILES[@]}"; do check_dest "$TARGET_DIR/$f"; done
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

# Every question is asked before the first write, so a "no" or a closed stdin
# leaves the project as it was.
decide_contracts setup

# A file the template would replace: 0 = write, 1 = keep. Identical files are kept silently.
should_write() { # <src> <dst>
  if [ ! -e "$2" ]; then return 0; fi
  if cmp -s "$1" "$2"; then return 1; fi
  if confirm "$(rel "$2") already exists. Overwrite?"; then return 0; fi
  echo "Keeping $(rel "$2")."
  return 1
}
WRITE_GUIDELINES="no"
if should_write "$SCRIPT_DIR/template/guidelines.md" "$TARGET_DIR/guidelines.md"; then WRITE_GUIDELINES="yes"; fi
ROOT_WRITE=()
for f in "${KLAWDE_ROOT_FILES[@]}"; do
  if should_write "$SCRIPT_DIR/template/$f" "$TARGET_DIR/$f"; then ROOT_WRITE+=("$f"); fi
done
COPY_ROOTS=()
if [ "$COPY" = "yes" ]; then
  while IFS= read -r root; do
    differ=""
    for s in "${KLAWDE_SKILLS[@]}"; do
      if [ -e "$root/skills/$s" ] && ! dir_same "$SCRIPT_DIR/skills/$s" "$root/skills/$s"; then differ="$differ $s"; fi
    done
    if [ -z "$differ" ] || confirm "$(rel "$root")/skills/ already holds different copies of:$differ. Replace them?"; then
      COPY_ROOTS+=("$root")
    else
      echo "Keeping the skill copies in $(rel "$root")/skills/."
    fi
  done <<< "$(copy_roots "$TARGET")"
fi

# From the first write onward, an abort must say the install may be partial.
on_fail() {
  echo "" >&2
  echo "Error: the install did NOT complete; it may be partial. Fix the problem above and re-run setup.sh." >&2
}
trap 'if [ $? -ne 0 ]; then on_fail; fi' EXIT

apply_contracts
if [ "$WRITE_GUIDELINES" = "yes" ]; then
  cp "$SCRIPT_DIR/template/guidelines.md" "$TARGET_DIR/guidelines.md"
  echo "Copied guidelines.md."
fi
for f in ${ROOT_WRITE[@]+"${ROOT_WRITE[@]}"}; do
  cp "$SCRIPT_DIR/template/$f" "$TARGET_DIR/$f"
  echo "Copied $f."
done
for root in ${COPY_ROOTS[@]+"${COPY_ROOTS[@]}"}; do copy_skills "$root"; done

trap - EXIT
echo ""
echo "Done. Project initialized at $TARGET_DIR (target: $TARGET, source version: $(source_version))"
echo ""
if [ "$COPY" = "yes" ]; then
  echo "The klawde skills are copied into the project:"
  while IFS= read -r root; do echo "  $(rel "$root")/skills/"; done <<< "$(copy_roots "$TARGET")"
  echo "upgrade.sh --copy refreshes them. Pick one: the plugin or these copies; with both, every command appears twice."
else
  echo "Next, install the klawde plugin (skip this if it is already installed):"
  print_plugin_install "$TARGET"
  print_plugin_update "$TARGET"
fi
echo ""
if [ "$COPY" = "yes" ]; then codex_entry="\$klawde"; else codex_entry="\$klawde:klawde"; fi
echo "Then start a session (restart one that is open) and run /klawde in Claude Code, or $codex_entry in Codex; it creates BRIEFING.md and changes.db on its first run."
echo "guidelines.md at the project root is yours: edit it, or delete it to turn those code rules off. Upgrades never write it."
echo "klawde-sql.md at the project root is klawde's: upgrade.sh overwrites it."
