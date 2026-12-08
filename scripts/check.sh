#!/usr/bin/env bash
# Repo-side checks for klawde. Every check prints PASS, FAIL or SKIP; the script
# exits 1 when any check fails. Run from anywhere: scripts/check.sh
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT_DIR="$REPO"
cd "$REPO"
# shellcheck source=SCRIPTDIR/../lib.sh
. "$REPO/lib.sh"

FAILED=0
pass() { echo "PASS  $1"; }
skip() { echo "SKIP  $1"; }
fail() { echo "FAIL  $1"; FAILED=1; }
# Indented detail lines under the check that produced them.
detail() { sed 's/^/        /'; }

SCRIPTS=(setup.sh upgrade.sh lib.sh skills/klawde/protocol.sh template/klawde-records.sh)
for f in scripts/*.sh; do SCRIPTS+=("$f"); done
PROTOCOL=skills/klawde/protocol.sh
RECORDS=template/klawde-records.sh
SKILL_NAMES=()
for d in skills/*/; do d="${d%/}"; SKILL_NAMES+=("${d#skills/}"); done
SKILL_FILES=()
for s in "${SKILL_NAMES[@]}"; do SKILL_FILES+=("skills/$s/SKILL.md"); done
NAMES_RE="($(IFS='|'; echo "${KLAWDE_SKILLS[*]}"))"

# 1. Syntax, one bash -n per script (the flag takes one script).
for f in "${SCRIPTS[@]}"; do
  if out="$(bash -n "$f" 2>&1)"; then pass "bash -n $f"; else fail "bash -n $f"; printf '%s\n' "$out" | detail; fi
done

# 2. shellcheck, when installed.
if command -v shellcheck >/dev/null 2>&1; then
  for f in "${SCRIPTS[@]}"; do
    if out="$(shellcheck -x -s bash "$f" 2>&1)"; then pass "shellcheck $f"; else fail "shellcheck $f"; printf '%s\n' "$out" | detail; fi
  done
else
  skip "shellcheck (not installed)"
fi

# 3. One contract version: CONTRACT_MAJOR in protocol.sh equals VERSION's major, and no
# skill carries a version literal of its own. SCHEMA_VERSION in klawde-records.sh
# equals the schema's PRAGMA.
V="$(klawde_major 2>/dev/null || true)"
cm="$(sed -n 's/^CONTRACT_MAJOR=\([0-9][0-9]*\)$/\1/p' "$PROTOCOL" 2>/dev/null || true)"
pv="$(shipped_schema_version 2>/dev/null || true)"
sv="$(sed -n 's/^SCHEMA_VERSION=\([0-9][0-9]*\)$/\1/p' "$RECORDS" 2>/dev/null || true)"
lit="$(grep -l 'klawde:begin' "${SKILL_FILES[@]}" 2>/dev/null | tr '\n' ' ' || true)"
if [ -n "$V" ] && [ "$cm" = "$V" ] && [ -n "$pv" ] && [ "$sv" = "$pv" ] && [ -z "$lit" ]; then
  pass "contract v$V = CONTRACT_MAJOR in $PROTOCOL; schema v$pv = SCHEMA_VERSION in $RECORDS; no version literal in a SKILL.md"
else
  fail "versions: VERSION major '$V', CONTRACT_MAJOR '$cm', schema '$pv', SCHEMA_VERSION '$sv', SKILL.md with a klawde:begin literal: ${lit:-none}"
fi

# 4. The scripts install exactly the skill folders, each complete and named for its folder.
installed="$(printf '%s\n' "${KLAWDE_SKILLS[@]}" | LC_ALL=C sort)"
folders="$(printf '%s\n' "${SKILL_NAMES[@]}" | LC_ALL=C sort)"
bad=""
if [ "$installed" != "$folders" ]; then
  bad="$bad KLAWDE_SKILLS [$(echo "$installed" | tr '\n' ' ')] != folders [$(echo "$folders" | tr '\n' ' ')];"
fi
pk="$(sed -n 's/^KLAWDE_SKILLS=(\(.*\))$/\1/p' "$PROTOCOL" | tr ' ' '\n' | LC_ALL=C sort)"
if [ "$pk" != "$installed" ]; then bad="$bad KLAWDE_SKILLS in $PROTOCOL differs from lib.sh;"; fi
for s in "${SKILL_NAMES[@]}"; do
  [ -f "skills/$s/SKILL.md" ] || bad="$bad skills/$s has no SKILL.md;"
  [ -f "skills/$s/agents/openai.yaml" ] || bad="$bad skills/$s has no agents/openai.yaml;"
  if [ -f "skills/$s/SKILL.md" ]; then
    got="$(awk 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit } NR > 1 && /^name:/ { sub(/^name:[[:space:]]*/, ""); gsub(/["\r]/, ""); print; exit }' "skills/$s/SKILL.md")"
    [ "$got" = "$s" ] || bad="$bad skills/$s/SKILL.md name is '$got';"
  fi
done
if [ -z "$bad" ]; then pass "KLAWDE_SKILLS (lib.sh, protocol.sh) equals skills/*/, each with SKILL.md, agents/openai.yaml and a matching name"; else fail "KLAWDE_SKILLS and skill folders:$bad"; fi

# 5. Harness-neutral text: no harness paths, no harness spelling of a command,
# no harness file name. The scripts are code and may name the harness folders.
NEUTRAL_FILES=()
while IFS= read -r f; do NEUTRAL_FILES+=("$f"); done < <(find skills -type f -name '*.md' | LC_ALL=C sort)
NEUTRAL_FILES+=(template/contract.md)
hits=""
for f in "${NEUTRAL_FILES[@]}"; do
  h="$(grep -nE '\.claude/|\.agents/' "$f" || true)
$(grep -nE "\`/$NAMES_RE([^a-z_]|\$)" "$f" || true)
$(grep -nE "\\\$$NAMES_RE([^a-z_]|\$)" "$f" || true)
$(grep -nE 'CLAUDE\.md|AGENTS\.md' "$f" || true)"
  h="$(printf '%s\n' "$h" | grep . || true)"
  if [ -n "$h" ]; then hits="$hits$(printf '%s\n' "$h" | sed "s#^#$f:#")"$'\n'; fi
done
if [ -z "$hits" ]; then pass "harness-neutral text in skills/**/*.md, template/contract.md"; else fail "harness-neutral text"; printf '%s' "$hits" | detail; fi

# 6. protocol.sh is reached through <skill>: as <skill>/protocol.sh from the klawde
# command and as <skill>/../klawde/protocol.sh from the others. A bare path reads as
# relative to the project root, and Codex took it so. The schema is reached only
# through protocol.sh, beside it.
bad=""
for f in "${SKILL_FILES[@]}"; do
  if [ "$f" = skills/klawde/SKILL.md ]; then want='<skill>/protocol\.sh'; else want='<skill>/\.\./klawde/protocol\.sh'; fi
  n_all="$(grep -o 'protocol\.sh' "$f" | grep -c . || true)"
  n_ok="$(grep -oE "$want" "$f" | grep -c . || true)"
  if [ "$n_all" != "$n_ok" ]; then bad="$bad $f(protocol.sh: $n_all, through the right <skill> path: $n_ok);"; fi
  if grep -q 'changes-schema\.sql' "$f"; then bad="$bad $f names changes-schema.sql;"; fi
done
if [ ! -f skills/klawde/changes-schema.sql ] || [ ! -f "$PROTOCOL" ]; then bad="$bad skills/klawde lacks changes-schema.sql or protocol.sh;"; fi
if [ -z "$bad" ]; then pass "every SKILL.md reaches protocol.sh through its <skill> path; none names the schema"; else fail "protocol.sh paths:$bad"; fi

# 7. The schema spells its version exactly once.
n="$(grep -cE 'user_version = [0-9]+' skills/klawde/changes-schema.sql 2>/dev/null || true)"
if [ "$n" = "1" ]; then pass "schema has one 'user_version = N' line ($(grep -oE 'user_version = [0-9]+' skills/klawde/changes-schema.sql))"; else fail "schema has ${n:-0} 'user_version = N' lines, expected 1"; fi

# 8. Every skill is user-invoked in both harnesses.
bad=""
for s in "${SKILL_NAMES[@]}"; do
  grep -qE '^disable-model-invocation:[[:space:]]*true[[:space:]]*$' "skills/$s/SKILL.md" 2>/dev/null || bad="$bad skills/$s/SKILL.md;"
  grep -qE '^[[:space:]]*allow_implicit_invocation:[[:space:]]*false[[:space:]]*$' "skills/$s/agents/openai.yaml" 2>/dev/null || bad="$bad skills/$s/agents/openai.yaml;"
done
if [ -z "$bad" ]; then pass "disable-model-invocation: true and allow_implicit_invocation: false on every skill"; else fail "invocation flags missing:$bad"; fi

# 9. Codex may truncate a long skill body.
bad=""
for f in "${SKILL_FILES[@]}"; do
  [ -f "$f" ] || continue
  b="$(wc -c < "$f" | tr -d ' ')"
  if [ "$b" -gt 7500 ]; then bad="$bad $f($b)"; fi
done
if [ -z "$bad" ]; then pass "every SKILL.md is at most 7,500 bytes"; else fail "SKILL.md over 7,500 bytes:$bad"; fi

# 10. The known-contract list matches history.
if out="$(bash scripts/known-contracts.sh --check 2>&1)"; then pass "known-contracts.sh --check: $out"; else fail "known-contracts.sh --check"; printf '%s\n' "$out" | detail; fi

# 11. contract.md is the block's body: one final newline, no marker lines.
f=template/contract.md
last="$(tail -c 2 "$f" | od -An -tx1 | tr -d ' \n')"
if [ "${last#??}" = "0a" ] && [ "$last" != "0a0a" ] && ! grep -qE '^<!-- klawde:(begin|end)' "$f"; then
  pass "template/contract.md ends with exactly one newline and has no marker lines"
else
  fail "template/contract.md must end with exactly one newline and hold no marker lines"
fi

# 12. Every subcommand the skills and the contract call is a case label in its script.
miss=""
labels=" $(sed -n 's/^  \([a-z][a-z-]*\)).*/\1/p' "$PROTOCOL" | tr '\n' ' ')"
for c in $(grep -ohE 'protocol\.sh [a-z][a-z-]*' "${SKILL_FILES[@]}" | awk '{ print $2 }' | LC_ALL=C sort -u || true); do
  case "$labels" in *" $c "*) ;; *) miss="$miss protocol.sh $c;" ;; esac
done
labels=" $(sed -n 's/^  \([a-z][a-z-]*\)).*/\1/p' "$RECORDS" | tr '\n' ' ')"
for c in $(grep -ohE 'bash klawde-records\.sh [a-z]+' template/contract.md "${SKILL_FILES[@]}" | awk '{ print $3 }' | LC_ALL=C sort -u || true); do
  case "$labels" in *" $c "*) ;; *) miss="$miss klawde-records.sh $c;" ;; esac
done
labels=" $(sed -n 's/^      \([a-z][a-z-]*\)).*/\1/p' "$RECORDS" | tr '\n' ' ')"
for c in $(grep -ohE '`task [a-z]+' template/contract.md "${SKILL_FILES[@]}" | awk '{ print $2 }' | LC_ALL=C sort -u || true); do
  case "$labels" in *" $c "*) ;; *) miss="$miss klawde-records.sh task $c;" ;; esac
done
if [ -z "$miss" ]; then pass "every protocol.sh and klawde-records.sh subcommand named in the skills and the contract exists"; else fail "subcommands named but not defined:$miss"; fi

echo ""
if [ "$FAILED" -eq 0 ]; then echo "check.sh: all checks passed."; else echo "check.sh: FAILED."; fi
exit "$FAILED"
