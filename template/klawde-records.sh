#!/usr/bin/env bash
# klawde's write path for changes.db: every write to the log or the tasks goes
# through it. Run from the project root; text goes on stdin through a quoted heredoc.
#   bash klawde-records.sh log <decided|changed>   append an entry       -> entries <serial>
#   bash klawde-records.sh task add                add a task            -> tasks #<id>
#   bash klawde-records.sh task edit <id>          replace a task's text -> the task's line
#   bash klawde-records.sh task done <id>          log "#<id>: <text>" as done, delete row -> entries <serial>
#   bash klawde-records.sh task drop <id>          delete a row, no text -> dropped tasks #<id>
# Exit 0: written. Exit 1: nothing was written; stderr says why. Exit 2: usage error.
# Statements reach sqlite3 one per line: -bail stops at a failing line but runs
# the rest of that line. -init /dev/null skips ~/.sqliterc, whose settings
# (headers, output modes) would change the output this script parses.
set -euo pipefail

SCHEMA_VERSION=8

stop() { printf '%s\n' "$1" >&2; exit 1; }
usage() { sed -n '4,8p' "${BASH_SOURCE[0]}" | sed 's/^# //' >&2; exit 2; }

preflight() {
  local v
  command -v sqlite3 >/dev/null 2>&1 || stop "The SQLite CLI is not installed; install it and retry. Nothing was written."
  [ -f changes.db ] || stop "changes.db is missing; run the \`klawde\` command. Nothing was written."
  v="$(sqlite3 -init /dev/null -readonly changes.db 'PRAGMA user_version;' < /dev/null)" || stop "changes.db could not be read. Nothing was written."
  [ "$v" = "$SCHEMA_VERSION" ] || stop "changes.db is schema v$v; this harness writes v$SCHEMA_VERSION. Run the \`klawde\` command, which says what to do. Nothing was written."
}

# The text on stdin, SQL-quoted: trailing newlines dropped, apostrophes doubled.
# A text the log does not accept (blank, multi-line, over 600 characters) is
# refused by the database's triggers. sed runs bytewise (LC_ALL=C) so a byte that
# is not valid UTF-8 is quoted like any other instead of stopping sed.
read_text() {
  local t
  if [ -t 0 ]; then stop "Pass the text on stdin through a quoted heredoc. Nothing was written."; fi
  t="$(cat)"
  printf '%s' "$t" | LC_ALL=C sed "s/'/''/g"
}

# SQL on stdin, one statement per line; prints sqlite3's output.
run_sql() {
  local out
  out="$(sqlite3 -init /dev/null -bail changes.db)" || stop "Nothing was written."
  printf '%s\n' "$out"
}

id_arg() { case "${1:-}" in ''|*[!0-9]*) usage ;; esac; }

cmd_log() {
  local t serial
  [ $# -eq 1 ] || usage
  case "$1" in
    decided|changed) ;;
    done) stop "A done entry is written by \`task done <id>\`, which also deletes the task. Nothing was written." ;;
    *) usage ;;
  esac
  preflight
  t="$(read_text)" || exit 1
  serial="$(printf "INSERT INTO entries (type, description) VALUES ('%s', '%s');\nSELECT last_insert_rowid();\n" "$1" "$t" | run_sql)"
  echo "entries $serial"
}

cmd_task_add() {
  local t id
  preflight
  t="$(read_text)" || exit 1
  id="$(printf "INSERT INTO tasks (task) VALUES ('%s');\nSELECT last_insert_rowid();\n" "$t" | run_sql)"
  echo "tasks #$id"
}

cmd_task_edit() {
  local t out
  id_arg "${1:-}"
  preflight
  t="$(read_text)" || exit 1
  out="$(printf "UPDATE tasks SET task = '%s' WHERE id = %s;\nSELECT changes();\nSELECT line FROM task_lines WHERE id = %s;\n" "$t" "$1" "$1" | run_sql)"
  [ "$(printf '%s\n' "$out" | sed -n '1p')" = "1" ] || stop "No task #$1. Nothing was written."
  printf '%s\n' "$out" | sed -n '2p'
}

# The done entry starts with the task's id, taken from its row, so the link from
# the log to the approved task is the script's and not the model's.
cmd_task_done() {
  local t serial
  id_arg "${1:-}"
  preflight
  t="$(read_text)" || exit 1
  serial="$(printf "BEGIN;\nINSERT INTO entries (type, description) SELECT 'done', '#' || id || ': ' || '%s' FROM tasks WHERE id = %s;\nSELECT CASE changes() WHEN 1 THEN last_insert_rowid() ELSE 0 END;\nDELETE FROM tasks WHERE id = %s;\nCOMMIT;\n" "$t" "$1" "$1" | run_sql)"
  [ "$serial" != "0" ] || stop "No task #$1. Nothing was written."
  echo "entries $serial"
}

cmd_task_drop() {
  local n
  id_arg "${1:-}"
  preflight
  n="$(printf "DELETE FROM tasks WHERE id = %s;\nSELECT changes();\n" "$1" | run_sql)"
  [ "$n" = "1" ] || stop "No task #$1. Nothing was written."
  echo "dropped tasks #$1"
}

[ $# -ge 1 ] || usage
cmd="$1"
shift
case "$cmd" in
  log) cmd_log "$@" ;;
  task)
    [ $# -ge 1 ] || usage
    sub="$1"
    shift
    case "$sub" in
      add) [ $# -eq 0 ] || usage; cmd_task_add ;;
      edit) [ $# -eq 1 ] || usage; cmd_task_edit "$1" ;;
      done) [ $# -eq 1 ] || usage; cmd_task_done "$1" ;;
      drop) [ $# -eq 1 ] || usage; cmd_task_drop "$1" ;;
      *) usage ;;
    esac ;;
  *) usage ;;
esac
