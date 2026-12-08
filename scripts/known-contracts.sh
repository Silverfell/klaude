#!/usr/bin/env bash
# Regenerate KNOWN_CONTRACT_SHA256: the sha256 of every contract klawde shipped
# before 2.0. For each commit that touched template/CLAUDE.md: the raw file
# (installed as CLAUDE.md) and, when that commit's lib.sh or setup.sh defines
# rewrite_codex, the file through it (installed as AGENTS.md).
#
#   scripts/known-contracts.sh          print the array assignment, to paste into lib.sh
#   scripts/known-contracts.sh --check  exit 1 when lib.sh's array holds a different set
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT_DIR="$REPO"
# shellcheck source=SCRIPTDIR/../lib.sh
. "$REPO/lib.sh"

MODE="print"
case "${1:-}" in
  "") ;;
  --check) MODE="check" ;;
  -h|--help) sed -n '2,9p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) echo "Error: unknown argument '$1'." >&2; exit 1 ;;
esac

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# The rewrite_codex function as a commit defined it, or nothing.
rewrite_at() { # <commit>
  local src text
  for src in lib.sh setup.sh; do
    git -C "$REPO" cat-file -e "$1:$src" 2>/dev/null || continue
    text="$(git -C "$REPO" show "$1:$src")"
    if grep -q '^rewrite_codex() *{' <<< "$text"; then
      awk '/^rewrite_codex\(\) *\{/ { f = 1 } f { print } f && /^}/ { exit }' <<< "$text"
      return 0
    fi
  done
}

generate() {
  local c short fn seen=" " sum
  for c in $(git -C "$REPO" log --format=%H -- template/CLAUDE.md); do
    short="$(git -C "$REPO" rev-parse --short "$c")"
    # The commit that renamed or deleted the file has no copy of it.
    git -C "$REPO" cat-file -e "$c:template/CLAUDE.md" 2>/dev/null || continue
    git -C "$REPO" show "$c:template/CLAUDE.md" > "$WORK/raw"
    sum="$(sha256_file "$WORK/raw")"
    case "$seen" in *" $sum "*) ;; *) seen="$seen$sum "; echo "  $sum # $short CLAUDE.md" ;; esac
    fn="$(rewrite_at "$c")"
    if [ -n "$fn" ]; then
      ( eval "$fn"; rewrite_codex "$WORK/raw" ) > "$WORK/codex"
      sum="$(sha256_file "$WORK/codex")"
      case "$seen" in *" $sum "*) ;; *) seen="$seen$sum "; echo "  $sum # $short AGENTS.md" ;; esac
    fi
  done
}

LIST="$(generate)"
if [ "$MODE" = "print" ]; then
  echo "KNOWN_CONTRACT_SHA256=("
  printf '%s\n' "$LIST"
  echo ")"
  exit 0
fi

want="$(printf '%s\n' "$LIST" | awk '{ print $1 }' | LC_ALL=C sort -u)"
have="$(printf '%s\n' ${KNOWN_CONTRACT_SHA256[@]+"${KNOWN_CONTRACT_SHA256[@]}"} | LC_ALL=C sort -u)"
if [ "$want" = "$have" ]; then
  echo "KNOWN_CONTRACT_SHA256 matches history ($(printf '%s\n' "$want" | grep -c .) hashes)."
  exit 0
fi
echo "KNOWN_CONTRACT_SHA256 in lib.sh differs from history. Regenerate with scripts/known-contracts.sh and paste the array into lib.sh." >&2
comm -13 <(printf '%s\n' "$have") <(printf '%s\n' "$want") | sed 's/^/  missing from lib.sh: /' >&2
comm -23 <(printf '%s\n' "$have") <(printf '%s\n' "$want") | sed 's/^/  not in history: /' >&2
exit 1
