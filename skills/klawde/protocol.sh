#!/usr/bin/env bash
# The klawde commands' mechanical steps. Run from the project root:
#   bash <skill>/protocol.sh <subcommand> [args]
# Exit 0: done. Exit 1: stop; stderr holds the message to print. Exit 2: usage error.
# It performs fixed operations and exact measurements only; it judges no content.
set -euo pipefail
# Text tools compare bytes: under a UTF-8 locale, macOS tr, sed and awk stop at a
# byte that is not valid UTF-8 in a project file. The caller's value is kept for
# the browser survey-open starts.
CALLER_LC_ALL="${LC_ALL-}"
export LC_ALL=C

CONTRACT_MAJOR=3
KLAWDE_SKILLS=(klawde close interrogate survey kleanup)
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCHEMA="$HERE/changes-schema.sql"

stop() { printf '%s\n' "$1" >&2; exit 1; }
usage() {
  echo "Usage: bash protocol.sh <subcommand>" >&2
  echo "  gate [--records] [--clean-tree] | start | close-begin | close-end <serial>" >&2
  echo "  kleanup-scope [paths...] | kleanup-verify" >&2
  echo "  survey-hotspots | survey-path | survey-count <file> | survey-open <file>" >&2
  exit 2
}
is_int() { case "${1:-}" in ''|*[!0-9]*) return 1 ;; esac; }
# Joins stdin lines with ", "; prints <empty> for no lines.
join_lines() { awk -v e="$1" 'BEGIN { ORS = "" } NF { if (n++) print ", "; print } END { if (!n) print e; print "\n" }'; }
# One read of changes.db. -init /dev/null skips ~/.sqliterc, whose settings (headers,
# output modes) would change what is printed; stdin from /dev/null keeps sqlite3
# from announcing the init file as it would to a terminal.
q() { sqlite3 -init /dev/null -readonly changes.db "$1" < /dev/null; }

check_contract() {
  local f n newer=0 older=0
  for f in CLAUDE.md AGENTS.md; do
    [ -f "$f" ] || continue
    while IFS= read -r n; do
      [ -n "$n" ] || continue
      if [ "$n" -eq "$CONTRACT_MAJOR" ]; then return 0; fi
      if [ "$n" -gt "$CONTRACT_MAJOR" ]; then newer=1; else older=1; fi
    done <<EOF
$(tr -d '\r' < "$f" | sed -n 's/^<!-- klawde:begin v\([0-9][0-9]*\) .*/\1/p')
EOF
  done
  if [ "$newer" -eq 1 ]; then stop "The contract is newer than this harness; run upgrade.sh."; fi
  if [ "$older" -eq 1 ]; then stop "This project's klawde contract is older than this harness (needs v$CONTRACT_MAJOR). Run upgrade.sh from the klawde checkout, then retry."; fi
  stop "This project has no klawde contract. Run setup.sh from the klawde checkout (upgrade.sh for an install older than 2.0), then retry."
}

need_sqlite() {
  command -v sqlite3 >/dev/null 2>&1 || stop "The SQLite CLI is not installed; install it and retry."
}

need_records() {
  { [ -f BRIEFING.md ] && [ -f changes.db ]; } || stop "Run the \`klawde\` command first; it creates the records."
}

# records: present | missing <names>
records_state() {
  local m=""
  [ -f BRIEFING.md ] || m="BRIEFING.md"
  [ -f changes.db ] || m="${m:+$m, }changes.db"
  if [ -n "$m" ]; then echo "records: missing $m"; else echo "records: present"; fi
}

shipped_version() {
  [ -f "$SCHEMA" ] || stop "The klawde install is incomplete: changes-schema.sql is missing. Run upgrade.sh."
  sed -n 's/^PRAGMA user_version = \([0-9][0-9]*\);.*/\1/p' "$SCHEMA"
}

check_schema() {
  local have want
  want="$(shipped_version)" || exit 1
  have="$(q 'PRAGMA user_version;')" || stop "changes.db could not be read; see the error above."
  if [ "$have" -eq "$want" ]; then return 0; fi
  if [ "$have" -eq 0 ]; then stop "changes.db exists but holds no schema; remove it and run the \`klawde\` command again."; fi
  if [ "$have" -gt "$want" ]; then stop "changes.db is newer than this harness; run upgrade.sh."; fi
  stop "changes.db is schema v$have; this harness needs v$want. Migrate it with klawde 2.2 first: in the klawde checkout, check out commit 08b2a16, run its upgrade.sh and then its upgrade_klawde command; then upgrade to this version again."
}

in_git() { git rev-parse --is-inside-work-tree >/dev/null 2>&1; }
# Paths unquoted, so a non-ASCII name prints as itself.
gq() { git -c core.quotePath=false "$@"; }

dirty_state() {
  if ! in_git; then echo "not a git repo"; return 0; fi
  gq status --porcelain | cut -c4- | join_lines clean
}

# set | empty, for one brief field; a missing field line is empty.
field_state() {
  tr -d '\r' < BRIEFING.md | awk -v f="- $1:" '
    index($0, f) == 1 { v = substr($0, length(f) + 1); gsub(/[[:space:]]/, "", v); print (v == "" ? "empty" : "set"); found = 1; exit }
    END { if (!found) print "empty" }'
}

tasks_line() {
  local t
  t="$(q 'SELECT count(*) FROM tasks;')"
  if [ "$t" -eq 0 ]; then echo "Tasks: none"; else echo "Tasks: $t open"; fi
}

print_tail_and_tasks() {
  echo "-- last five entries"
  q "SELECT line FROM log_lines ORDER BY serial DESC LIMIT 5;"
  echo "-- open tasks"
  q "SELECT line FROM task_lines ORDER BY id;"
}

cmd_gate() {
  local records=0 clean=0 a
  for a in "$@"; do
    case "$a" in
      --records) records=1 ;;
      --clean-tree) clean=1 ;;
      *) usage ;;
    esac
  done
  check_contract
  if [ "$records" -eq 1 ]; then need_records; fi
  if [ "$clean" -eq 1 ]; then
    { in_git && [ -z "$(git status --porcelain)" ]; } || stop "kleanup needs a clean git tree; git is what makes a cut recoverable."
  fi
  echo "gate: passed"
  records_state
}

cmd_start() {
  local dirty created=""
  check_contract
  need_sqlite
  dirty="$(dirty_state)"
  if [ ! -f BRIEFING.md ]; then
    printf '# Briefing\n\n- Purpose:\n- Scope:\n- Key decisions:\n- Areas:\n' > BRIEFING.md
    created="BRIEFING.md"
  fi
  if [ ! -f changes.db ]; then
    [ -f "$SCHEMA" ] || stop "The klawde install is incomplete: changes-schema.sql is missing. Run upgrade.sh."
    sqlite3 -init /dev/null -bail changes.db < "$SCHEMA" || stop "changes.db could not be created; remove it and run the \`klawde\` command again."
    created="${created:+$created, }changes.db"
  fi
  check_schema
  echo "created: ${created:-none}"
  echo "brief: Purpose $(field_state Purpose), Scope $(field_state Scope)"
  tasks_line
  echo "Dirty: $dirty"
  print_tail_and_tasks
}

cmd_close_begin() {
  check_contract
  need_records
  need_sqlite
  check_schema
  echo "last: $(q 'SELECT coalesce(max(serial), 0) FROM entries;')"
  print_tail_and_tasks
}

cmd_close_end() {
  local n lo hi
  if [ $# -ne 1 ] || ! is_int "$1"; then usage; fi
  need_records
  read -r n lo hi <<EOF
$(q "SELECT count(*) || ' ' || coalesce(min(serial), 0) || ' ' || coalesce(max(serial), 0) FROM entries WHERE serial > $1;")
EOF
  if [ "$n" -eq 0 ]; then echo "changes.db: none"
  elif [ "$n" -eq 1 ]; then echo "changes.db: 1 new entry (serial $lo)"
  else echo "changes.db: $n new entries (serials $lo-$hi)"; fi
  tasks_line
}

# Records: never cut, never restored by kleanup.
is_record() { case "$1" in BRIEFING.md|changes.db) return 0 ;; esac; return 1; }
# Harness files and the user's rules: never cut; a change is restored.
is_harness() {
  local s
  case "$1" in guidelines.md|klawde-records.sh) return 0 ;; esac
  for s in "${KLAWDE_SKILLS[@]}"; do
    case "$1" in .claude/skills/"$s"/*|.agents/skills/"$s"/*) return 0 ;; esac
  done
  return 1
}
# klawde's backups, as the installers name them: <file>.bak.<YYYYMMDD-HHMMSS>[.<n>]
# beside a file, and skills.bak.<timestamp>/ beside skills/. Never cut; a change is restored.
is_backup() {
  local ts='[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9]'
  # shellcheck disable=SC2254
  case "$1" in
    *.bak.$ts|*.bak.$ts.*) return 0 ;;
    .claude/skills.bak.*/*|.agents/skills.bak.*/*) return 0 ;;
  esac
  return 1
}

cmd_kleanup_scope() {
  local f n=0
  in_git || stop "kleanup needs a git repository."
  while IFS= read -r -d '' f; do
    if is_record "$f" || is_harness "$f" || is_backup "$f"; then continue; fi
    printf '%s\n' "$f"
    n=$((n + 1))
  done < <(git grep -I -l -z -e '' -- "$@" || true)
  echo "Files: $n"
}

# The klawde block of a contract file, CR stripped; empty when there is none.
block_of() { tr -d '\r' | awk '/^<!-- klawde:begin v[0-9]+ / { f = 1 } f { print } /^<!-- klawde:end -->/ { f = 0 }'; }
block_changed() {
  case "$1" in CLAUDE.md|AGENTS.md) ;; *) return 1 ;; esac
  [ -f "$1" ] || return 0
  [ "$(git show "HEAD:./$1" 2>/dev/null | block_of)" != "$(block_of < "$1")" ]
}

# The gate left the tree clean, so whatever is staged under the project root was
# staged by kleanup. It is unstaged first: a diff against the index would not show
# it, and the documented undo restores from the index. Paths are relative to the
# project root, which may sit below the git root.
cmd_kleanup_verify() {
  local rec add rest del path reason restored="" records=""
  in_git || stop "kleanup needs a git repository."
  if git rev-parse --verify -q HEAD >/dev/null; then git restore --staged -- .; fi
  while IFS= read -r -d '' rec; do
    add="${rec%%	*}"; rest="${rec#*	}"; del="${rest%%	*}"; path="${rest#*	}"
    if is_record "$path"; then records="${records:+$records, }$path"; continue; fi
    reason=""
    if is_harness "$path"; then reason="harness file"
    elif is_backup "$path"; then reason="klawde backup"
    elif [ "$add" = "-" ]; then reason="binary"
    elif [ "$add" -gt "$del" ]; then reason="grew ($add added, $del removed)"
    elif block_changed "$path"; then reason="klawde block changed"
    fi
    if [ -n "$reason" ]; then
      git restore -- "$path"
      restored="${restored:+$restored; }$path: $reason"
    fi
  done < <(git diff --numstat -z --no-renames --relative)
  echo "Restored: ${restored:-none}"
  echo "Records changed: ${records:-none}"
  echo "Untracked: $(gq ls-files --others --exclude-standard | join_lines none)"
  echo "Diff: $(git diff --shortstat -- . ':!BRIEFING.md' ':!changes.db' | sed 's/^ *//' | join_lines none)"
  echo "Deleted files: $(gq diff --relative --name-only --diff-filter=D -- . ':!BRIEFING.md' ':!changes.db' | join_lines none)"
}

cmd_survey_hotspots() {
  if ! in_git; then echo "not a git repository"; return 0; fi
  if ! git rev-parse --verify -q HEAD >/dev/null; then echo "no commits"; return 0; fi
  gq log -n 200 --name-only --pretty=format: | awk 'NF' | sort | uniq -c | sort -rn | awk 'NR <= 30'
}

cmd_survey_path() {
  local dir="${TMPDIR:-${TEMP:-/tmp}}"
  printf '%s/survey-%s-%s.html\n' "${dir%/}" "$(basename "$PWD")" "$(date +%Y%m%d-%H%M%S)"
}

# Occurrences of a fixed string in a file, however many share a line.
occurrences() { { grep -oF -- "$1" "$2" || true; } | wc -l | tr -d ' '; }

cmd_survey_count() {
  local n a b c
  [ $# -eq 1 ] || usage
  [ -f "$1" ] || stop "No report at $1."
  n="$(occurrences '<article class="candidate"' "$1")"
  a="$(occurrences 'data-strength="strong"' "$1")"
  b="$(occurrences 'data-strength="exploring"' "$1")"
  c="$(occurrences 'data-strength="speculative"' "$1")"
  if [ $((a + b + c)) -ne "$n" ]; then
    stop "The report's counts disagree: $n candidates, but $a strong + $b exploring + $c speculative. Fix the markup to survey-report.md's Scaffold rules, then measure again."
  fi
  echo "Candidates: $n ($a strong, $b worth exploring, $c speculative)"
}

# Opens the report with the OS's default handler. Failing to open is reported, not
# fatal: the printed path is enough.
cmd_survey_open() {
  [ $# -eq 1 ] || usage
  [ -f "$1" ] || stop "No report at $1."
  case "$(uname -s)" in
    Darwin)
      if open "$1" 2>/dev/null; then echo "Opened: $1"; else echo "Not opened: $1"; fi ;;
    Linux)
      if command -v xdg-open >/dev/null 2>&1; then
        # In the background: some xdg-open setups wait until the browser exits.
        # The browser gets the caller's locale, not the scripts' C.
        (
          if [ -n "$CALLER_LC_ALL" ]; then export LC_ALL="$CALLER_LC_ALL"; else unset LC_ALL; fi
          xdg-open "$1" >/dev/null 2>&1 &
        )
        echo "Handed to xdg-open: $1"
      else
        echo "Not opened (no xdg-open): $1"
      fi ;;
    MINGW*|MSYS*|CYGWIN*)
      if MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' cmd.exe /c start "" "$(cygpath -w "$1")" 2>/dev/null; then
        echo "Opened: $1"
      else
        echo "Not opened: $1"
      fi ;;
    *) echo "Not opened (no opener for $(uname -s)): $1" ;;
  esac
}

[ $# -ge 1 ] || usage
cmd="$1"
shift
case "$cmd" in
  gate) cmd_gate "$@" ;;
  start) [ $# -eq 0 ] || usage; cmd_start ;;
  close-begin) [ $# -eq 0 ] || usage; cmd_close_begin ;;
  close-end) cmd_close_end "$@" ;;
  kleanup-scope) cmd_kleanup_scope "$@" ;;
  kleanup-verify) [ $# -eq 0 ] || usage; cmd_kleanup_verify ;;
  survey-hotspots) [ $# -eq 0 ] || usage; cmd_survey_hotspots ;;
  survey-path) [ $# -eq 0 ] || usage; cmd_survey_path ;;
  survey-count) cmd_survey_count "$@" ;;
  survey-open) cmd_survey_open "$@" ;;
  *) usage ;;
esac
