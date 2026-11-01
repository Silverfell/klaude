#!/usr/bin/env bash
# Repo-side checks for klawde. Every check prints PASS, FAIL or SKIP; the script
# exits 1 when any check fails. Run from anywhere: scripts/check.sh
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT_DIR="$REPO"
cd "$REPO"
# shellcheck source=../lib.sh
. "$REPO/lib.sh"

FAILED=0
pass() { echo "PASS  $1"; }
skip() { echo "SKIP  $1"; }
fail() { echo "FAIL  $1"; FAILED=1; }
# Indented detail lines under the check that produced them.
detail() { sed 's/^/        /'; }

SCRIPTS=(setup.sh upgrade.sh lib.sh)
for f in scripts/*.sh; do SCRIPTS+=("$f"); done
SKILL_NAMES=()
for d in skills/*/; do d="${d%/}"; SKILL_NAMES+=("${d#skills/}"); done
SKILL_FILES=()
for s in "${SKILL_NAMES[@]}"; do SKILL_FILES+=("skills/$s/SKILL.md"); done
NAMES_RE='(klawde|close|upgrade_klawde|interrogate|survey|kleanup)'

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

# 3. Every skill checks the contract version VERSION carries, and no other, through
# a pipe: given a missing file, the ugrep wrapper in Claude Code's shell exits 2 on a match.
V="$(klawde_major 2>/dev/null || true)"
if [ -z "$V" ]; then
  fail "contract version: no version in VERSION"
else
  bad=""
  for f in "${SKILL_FILES[@]}"; do
    [ -f "$f" ] || continue
    n="$(grep -cF "2>/dev/null | grep -q '^<!-- klawde:begin v$V '" "$f" || true)"
    other="$(grep -E 'klawde:begin v[0-9]' "$f" | grep -vc "klawde:begin v$V " || true)"
    if [ "$n" -ne 1 ] || [ "$other" -ne 0 ]; then bad="$bad $f(v$V lines: $n, other versions: $other)"; fi
  done
  if [ -z "$bad" ]; then pass "contract version v$V in every SKILL.md"; else fail "contract version v$V:$bad"; fi
fi

# 4. The scripts install exactly the skill folders, each complete and named for its folder.
installed="$(printf '%s\n' "${KLAWDE_SKILLS[@]}" | LC_ALL=C sort)"
folders="$(printf '%s\n' "${SKILL_NAMES[@]}" | LC_ALL=C sort)"
bad=""
if [ "$installed" != "$folders" ]; then
  bad="$bad KLAWDE_SKILLS [$(echo "$installed" | tr '\n' ' ')] != folders [$(echo "$folders" | tr '\n' ' ')];"
fi
for s in "${SKILL_NAMES[@]}"; do
  [ -f "skills/$s/SKILL.md" ] || bad="$bad skills/$s has no SKILL.md;"
  [ -f "skills/$s/agents/openai.yaml" ] || bad="$bad skills/$s has no agents/openai.yaml;"
  if [ -f "skills/$s/SKILL.md" ]; then
    got="$(awk 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit } NR > 1 && /^name:/ { sub(/^name:[[:space:]]*/, ""); gsub(/["\r]/, ""); print; exit }' "skills/$s/SKILL.md")"
    [ "$got" = "$s" ] || bad="$bad skills/$s/SKILL.md name is '$got';"
  fi
done
if [ -z "$bad" ]; then pass "KLAWDE_SKILLS equals skills/*/, each with SKILL.md, agents/openai.yaml and a matching name"; else fail "KLAWDE_SKILLS and skill folders:$bad"; fi

# 5. Harness-neutral text: no harness paths, no harness spelling of a command,
# no harness file name except on each SKILL.md's one version-check line.
NEUTRAL_FILES=()
while IFS= read -r f; do NEUTRAL_FILES+=("$f"); done < <(find skills -type f -name '*.md' | LC_ALL=C sort)
NEUTRAL_FILES+=(template/contract.md template/klawde-sql.md)
hits=""
for f in "${NEUTRAL_FILES[@]}"; do
  h="$(grep -nE '\.claude/|\.agents/' "$f" || true)
$(grep -nE "\`/$NAMES_RE([^a-z_]|\$)" "$f" || true)
$(grep -nE "\\\$$NAMES_RE([^a-z_]|\$)" "$f" || true)"
  names="$(grep -nE 'CLAUDE\.md|AGENTS\.md' "$f" || true)"
  if [ -n "$names" ]; then
    case "$f" in
      */SKILL.md)
        if [ "$(printf '%s\n' "$names" | grep -c .)" -ne 1 ] || ! printf '%s\n' "$names" | grep -qF "| grep -q '^<!-- klawde:begin v"; then h="$h
$names"; fi ;;
      *) h="$h
$names" ;;
    esac
  fi
  h="$(printf '%s\n' "$h" | grep . || true)"
  if [ -n "$h" ]; then hits="$hits$(printf '%s\n' "$h" | sed "s#^#$f:#")"$'\n'; fi
done
if [ -z "$hits" ]; then pass "harness-neutral text in skills/**/*.md, template/contract.md, template/klawde-sql.md"; else fail "harness-neutral text"; printf '%s' "$hits" | detail; fi

# 6. One schema, reached by upgrade_klawde through its sibling path. A command names
# it through <skill>/: a bare path reads as relative to the project root, and Codex took it so.
bare="$(grep -nE "(< |' )(\.\./klawde/)?changes-schema\.sql" "${SKILL_FILES[@]}" || true)"
if [ -f skills/klawde/changes-schema.sql ] && grep -q '<skill>/\.\./klawde/changes-schema\.sql' skills/upgrade_klawde/SKILL.md && [ -z "$bare" ]; then
  pass "skills/klawde/changes-schema.sql exists, upgrade_klawde names <skill>/../klawde/changes-schema.sql, no command names it bare"
else
  fail "schema file missing, upgrade_klawde does not name <skill>/../klawde/changes-schema.sql, or a command names it bare"
  if [ -n "$bare" ]; then printf '%s\n' "$bare" | detail; fi
fi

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

echo ""
if [ "$FAILED" -eq 0 ]; then echo "check.sh: all checks passed."; else echo "check.sh: FAILED."; fi
exit "$FAILED"
