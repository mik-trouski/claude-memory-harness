#!/usr/bin/env bash
# tests/run.sh — regression for the memory mechanics on throwaway copies of the repo.
# Uses tests/fixtures/ (not the demo memory in memory/), so it keeps passing after you replace the demo.
#   bash tests/run.sh                        → one line per case and "N/N"; exit 1 if anything fails
#   PY=/usr/bin/python3 bash tests/run.sh    → the same on another interpreter
set -u
PY="${PY:-python3}"
SRC="$(cd "$(dirname "$0")/.." && pwd)"
P=0; F=0; TMPS=()
trap 'rm -rf "${TMPS[@]}"' EXIT
ok()  { P=$((P+1)); echo "  ✅ $1"; }
bad() { F=$((F+1)); echo "  ❌ $1"; }
fresh() {  # a copy of the scripts + fixture memory in a temp dir → $T, index already built
  T=$(mktemp -d); TMPS+=("$T")
  cp -R "$SRC/scripts" "$SRC/tests/fixtures/memory" "$SRC/tests/fixtures/cos" "$T/"
  mkdir -p "$T/.claude"; cp -R "$SRC/.claude/hooks" "$T/.claude/"
  idx >/dev/null 2>&1
}
idx()   { HARNESS_ROOT="$T" "$PY" "$T/scripts/memory-index.py" "$@"; }
hook()  { echo "{\"tool_input\":{\"file_path\":\"$1\"}}" | CLAUDE_PROJECT_DIR="$T" "$PY" "$T/.claude/hooks/memory-reindex.py"; }
start() { HARNESS_ROOT="$T" HARNESS_TODAY="${1:-2026-12-18}" "$PY" "$T/scripts/session-start.py"; }
rec()   { # file type [description] [extra metadata lines] [body]
  printf -- '---\nname: %s\ndescription: %s\nmetadata:\n  type: %s\n%b---\n%b\n' \
    "${1%.md}" "${3:-d}" "$2" "${4:-}" "${5:-body}" > "$T/memory/$1"
}
subst() { "$PY" -c "import sys;p=sys.argv[1];s=open(p).read();open(p,'w').write(s.replace(sys.argv[2],sys.argv[3]))" "$@"; }  # no sed -i: BSD and GNU differ

echo "== index"
fresh
idx --check >/dev/null 2>&1 && ok "fixture memory builds and --check is clean" || bad "build: $(idx 2>&1)"
grep -q "tests-before-refactor.*refactor only on green" "$T/memory/MEMORY.md" && ok "rule text from rules.toml is in MEMORY.md" || bad "rule text missing"
grep -q "billing-migration" "$T/memory/MEMORY.md" && ok "load: index record has an index line" || bad "index line missing"
! grep -q "^\*\*episodic" "$T/memory/MEMORY.md" && grep -q "dual-writes-live" "$T/memory/hub-episodic.md" \
  && ok "episodic stays out of the index, is in its hub" || bad "episodic placement"
rec user_x.md user
out=$(idx --check 2>&1); [ $? -eq 1 ] && echo "$out" | grep -q "MEMORY.md does not match" && ok "--check flags a stale index, and says why" || bad "--check stale: $out"
idx >/dev/null 2>&1; echo "tampered" >> "$T/memory/hub-user.md"
idx --check 2>&1 | grep -q "hub-user.md is out of date" && ok "--check flags a stale hub" || bad "stale hub missed"

echo "== schema"
fresh
rec user_link.md user d "" "see [missing](nowhere.md)"
idx 2>&1 | grep -q "❌ user_link.md: broken link → nowhere.md" && ok "broken link → error naming the file" || bad "broken link: $(idx 2>&1)"
rm "$T/memory/user_link.md"
mkdir -p "$T/memory/archive" "$T/memory/team/archive"
rec archive/user_old.md user d "  status: archived\n" "see [gone](gone.md)"
rec team/archive/user_old2.md user d "  status: archived\n" "see [gone](gone.md)"
out=$(idx 2>&1); [ $? -eq 0 ] && echo "$out" | grep -q "⚠️  archive/user_old.md: broken link" && echo "$out" | grep -q "⚠️  team/archive/user_old2.md: broken link" \
  && ok "archive/ at any depth: broken link is a warning, not an error" || bad "archive: $out"
rm -rf "$T/memory/archive" "$T/memory/team"
for v in '#1 priority for Alex' 'Alex prefers:' '"half" quoted' 'a: b'; do
  rec user_y.md user "$v"
  idx 2>&1 | grep -q "❌ user_y.md: unquoted \`description\`" || { bad "unsafe YAML not flagged: $v"; continue; }
  ok "unsafe unquoted YAML flagged: $v"
done
rec user_y.md user "'it''s fine'"
idx >/dev/null 2>&1; grep -q "it's fine" "$T/memory/MEMORY.md" && ok "single-quoted '' is unescaped" || bad "'' escape"
rm "$T/memory/user_y.md"
printf '\xef\xbb\xbf---\nname: bom\ndescription: d\nmetadata:\n  type: user\n---\nbody\n' > "$T/memory/user_bom.md"
printf -- '---\r\nname: crlf\r\ndescription: d\r\nmetadata:\r\n  type: user\r\n---\r\nbody\r\n' > "$T/memory/user_crlf.md"
out=$(idx 2>&1); [ $? -eq 0 ] && grep -q "user_bom.md" "$T/memory/MEMORY.md" && grep -q "user_crlf.md" "$T/memory/MEMORY.md" \
  && ok "BOM and CRLF records are indexed" || bad "bom/crlf: $out"
rec user_w.md user d "" "see [[nobody_here]]"
idx 2>&1 | grep -q "⚠️  wiki links with no record: 1 — user_w.md → \[\[nobody_here\]\]" && ok "wiki link without a record → warning naming the file" || bad "wiki: $(idx 2>&1)"

long='**18.12 — a long hook**: '$(printf 'word %.0s' $(seq 1 20))'`some code here` and [a link](project_billing-migration.md) at the end'
rec episodic_2026-12-18_long.md episodic d "  hook: \"${long//\"/\\\"}\"\n  created: 2026-12-18\n"
idx >/dev/null 2>&1; line=$(grep "episodic_2026-12-18_long.md" "$T/memory/MEMORY.md")
[ ${#line} -lt 200 ] && echo "$line" | grep -q "…$" && [ $(( $(echo "$line" | tr -cd '`' | wc -c) % 2 )) -eq 0 ] \
  && [ $(( $(echo "$line" | grep -o '\*\*' | wc -l) % 2 )) -eq 0 ] && ok "long hook in Recent is clipped with …, markup balanced" || bad "clip: $line"

echo "== hub-* records and folders"
fresh
rec hub-and-spoke.md reference
mkdir "$T/memory/hub-old"
out=$(idx 2>&1); [ $? -eq 0 ] && [ -f "$T/memory/hub-and-spoke.md" ] && grep -q "hub-and-spoke.md" "$T/memory/hub-reference.md" \
  && ok "a record named hub-*.md is indexed and never deleted; a hub-* folder does not crash" || bad "hub-*: $out"
rm "$T/memory/episodic_"*.md; idx >/dev/null 2>&1
[ ! -f "$T/memory/hub-episodic.md" ] && ok "hub of a type with no records left is removed" || bad "stale hub kept"

echo "== rules both ways"
fresh
subst "$T/memory/feedback_tests-before-refactor.md" "load: always" "load: index"
idx 2>&1 | grep -q "no record with load: always" && ok "rule text without a load: always record is an error" || bad "orphan rule: $(idx 2>&1)"
fresh
printf '[rules]\n' > "$T/memory/rules.toml"
idx 2>&1 | grep -q "rules.toml has no text" && ok "load: always without rule text is an error" || bad "missing rule: $(idx 2>&1)"

echo "== rules.toml parser (no tomllib)"
fresh
printf '# c\n[rules]\n"feedback_tests-before-refactor" = "Say \\"green\\" first # not a comment"  # comment\n' > "$T/memory/rules.toml"
out=$(idx 2>&1); echo "$out" | grep -q "🟢" && grep -q 'Say "green" first # not a comment' "$T/memory/MEMORY.md" \
  && ok "escaped quote and # inside text survive, trailing comment dropped" || bad "parser: $out"
printf '[rules]\n"feedback_tests-before-refactor" = """multi\nline"""\n' > "$T/memory/rules.toml"
idx 2>&1 | grep -q 'rules.toml:2: not a one-line' && ok "multi-line string → error with line number, not skipped" || bad "multiline: $(idx 2>&1)"
printf '[rules]\n"feedback_tests-before-refactor" = "a"\n"feedback_tests-before-refactor" = "b"\n[other]\n' > "$T/memory/rules.toml"
out=$(idx 2>&1); echo "$out" | grep -q "defined twice" && echo "$out" | grep -q "only the \[rules\] table" \
  && ok "duplicate key and foreign table → errors" || bad "dup/table: $out"

echo "== budget (bytes, as Claude Code counts)"
fresh
cjk=$(printf '記憶%.0s' $(seq 1 70))
for i in $(seq 1 60); do rec "user_c$i.md" user "$cjk"; done
before=$(cat "$T/memory/MEMORY.md"); out=$(idx 2>&1); code=$?
[ $code -eq 2 ] && [ "$before" = "$(cat "$T/memory/MEMORY.md")" ] && echo "$out" | grep -q "🔴" \
  && ok "under 12,000 characters but over 24,000 bytes → exit 2, status 🔴, nothing written" || bad "bytes: exit $code $(echo "$out" | head -2)"
fresh
{ for i in $(seq 1 200); do echo "header line $i"; done; cat "$T/memory/MEMORY.md"; } > "$T/memory/M" && mv "$T/memory/M" "$T/memory/MEMORY.md"
idx >/dev/null 2>&1; [ $? -eq 2 ] && ok "over 200 lines → exit 2" || bad "line ceiling"

echo "== MEMORY.md edited by the model"
fresh
printf -- '\n- [Billing](project_billing-migration.md) — appended by the model\n- [Ghost](project_ghost.md) — missing\n' >> "$T/memory/MEMORY.md"
out=$(idx 2>&1)
echo "$out" | grep -q "absorbed model pointers: 1" && ! grep -q "appended by the model" "$T/memory/MEMORY.md" && ok "pointer to an existing record is absorbed" || bad "absorb: $out"
echo "$out" | grep -q "pointer to a missing record project_ghost.md" && grep -q "project_ghost.md" "$T/memory/MEMORY.md" \
  && ok "pointer to a missing record stays in the file and is an error" || bad "dangling: $out"
fresh
printf -- '\n## Notes\nAlex is on call this week.\n' >> "$T/memory/MEMORY.md"
idx 2>&1 | grep -q "❌ MEMORY.md: 2 line(s) below the markers are not pointers" && ok "prose below the markers is an error" || bad "prose: $(idx 2>&1)"
fresh
rec user_p.md user; hook "$T/memory/user_p.md" >/dev/null 2>&1
printf -- '- [User p](user_p.md) — saved\n' >> "$T/memory/MEMORY.md"
hook "$T/memory/MEMORY.md" >/dev/null 2>&1 && idx --check >/dev/null 2>&1 && ok "hook on a MEMORY.md edit absorbs the pointer, index stays fresh" || bad "MEMORY.md hook: $(idx --check 2>&1)"

echo "== reindex hook"
fresh
rec feedback_broken.md opinion
err=$(hook "$T/memory/feedback_broken.md" 2>&1); code=$?
[ $code -eq 2 ] && echo "$err" | grep -q "feedback_broken.md: type 'opinion'" && ok "bad type → exit 2, reason names the file" || bad "hook on bad record: $code $err"
rm "$T/memory/feedback_broken.md"
rec user_ok.md user
hook "$T/memory/user_ok.md" >/dev/null 2>&1 && grep -q "user_ok.md" "$T/memory/MEMORY.md" && ok "good record → silent, index rebuilt" || bad "hook on good record"
rec user_z.md user; echo "---" > "$T/README.md"
hook "$T/README.md" >/dev/null 2>&1; code=$?
[ $code -eq 0 ] && ! grep -q "user_z.md" "$T/memory/MEMORY.md" && ok "file outside memory/ → hook does nothing" || bad "hook ran for a non-memory file"
fresh
rec user_x2.md bogus; rec user_x.md user
hook "$T/memory/user_x.md" >/dev/null 2>&1 && ok "user_x.md is not blamed for user_x2.md" || bad "substring blame"
fresh
printf '[rules]\n"feedback_tests-before-refactor" = "caf\xe9"\n' > "$T/memory/rules.toml"
rec user_new.md user
err=$(hook "$T/memory/user_new.md" 2>&1); code=$?
[ $code -eq 2 ] && echo "$err" | grep -q "crashed" && ok "memory-index crash → hook exit 2 with the reason, not silence" || bad "crash swallowed: $code $err"
start | grep -q "crashed" && ok "crash is visible at session start" || bad "crash hidden at start: $(start)"

echo "== session start"
fresh
rec user_bash.md user
start >/dev/null; idx --check >/dev/null 2>&1 && ok "session start rebuilds an index left stale by a Bash write" || bad "start did not rebuild"
rec user_bad.md bogus
start | grep -q "❌ user_bad.md: type 'bogus'" && ok "record errors are shown at session start" || bad "errors hidden: $(start)"
fresh
rec user_w.md user d "" "see [[nobody_here]]"
start | grep -q "⚠️  wiki links with no record" && ok "warnings are shown at session start" || bad "warnings hidden: $(start)"
rm -rf "$T/memory"; out=$(start); code=$?
[ $code -eq 0 ] && echo "$out" | grep -q "memory/ is missing" && ok "no memory/ folder → said plainly, session starts" || bad "no memory: $code $out"

echo "== loops"
fresh
out=$(start 2026-12-18)
echo "$out" | grep -q "billing-cutover-check" && ok "due loop is shown" || bad "due loop missing: $out"
! echo "$out" | grep -q "mongo-shutdown" && ok "future loop is hidden" || bad "future loop shown"
! echo "$out" | grep -q "diff-job-alert" && ok "closed loop is hidden" || bad "closed loop shown"
out=$(start 2026-12-01); ! echo "$out" | grep -q "Due loops" && ok "nothing due → no loops section" || bad "empty section: $out"
printf '  | indented | remind | Indented row | 2026-12-01 | open | x |\n\n## Archive\n\n| slug | type | what | trigger | status | source |\n|---|---|---|---|---|---|\n' >> "$T/cos/loops.md"
out=$(start); echo "$out" | grep -q "Indented row" && ! echo "$out" | grep -q "⚠️ loop" \
  && ok "indented row is read; a second table's header is not a broken loop" || bad "tables: $out"
echo "| half | row |" >> "$T/cos/loops.md"
start | grep -q "loop row not parsed" && ok "broken row is reported" || bad "broken row silent"
rm "$T/cos/loops.md"; out=$(start); code=$?
[ $code -eq 0 ] && echo "$out" | grep -q "loops are off" && ok "no loops file → session still starts" || bad "no loops: $code $out"
out=$(HARNESS_ROOT="$T" HARNESS_TODAY=not-a-date "$PY" "$T/scripts/session-start.py"); [ $? -eq 0 ] && echo "$out" | grep -q "Session start" \
  && ok "bad HARNESS_TODAY → today, no traceback" || bad "bad date: $out"

echo "== setup"
fresh
printf '{"permissions":{"allow":["Bash(ls)"]}}' > "$T/.claude/settings.local.json"
"$PY" "$T/scripts/setup.py" >/dev/null
"$PY" -c "import json,sys;d=json.load(open(sys.argv[1]));assert d['autoMemoryDirectory']==sys.argv[2] and d['permissions']" \
  "$T/.claude/settings.local.json" "$T/memory" 2>/dev/null && ok "absolute memory path written, other keys kept" || bad "setup.py: $(cat "$T/.claude/settings.local.json")"
echo '[]' > "$T/.claude/settings.local.json"
out=$("$PY" "$T/scripts/setup.py" 2>&1); [ $? -ne 0 ] && echo "$out" | grep -q "not a JSON object" && [ "$(cat "$T/.claude/settings.local.json")" = "[]" ] \
  && ok "settings.local.json not an object → refuses, file untouched" || bad "setup on []: $out"

echo "== memory location warning at session start"
fresh
start | grep -q "Memory is not connected" && ok "setup never run → warning" || bad "no warning without setup"
"$PY" "$T/scripts/setup.py" >/dev/null
! start | grep -q "⚠️ Memory" && ok "after setup → no warning" || bad "warning after setup: $(start | head -5)"
OLD=$T; fresh; cp "$OLD/.claude/settings.local.json" "$T/.claude/"
out=$(start); echo "$out" | grep -q "Memory points elsewhere" && echo "$out" | grep -q "scripts/setup.py" \
  && ok "folder moved (path points to old copy) → warning with the fix" || bad "moved folder: $out"
hookjson() { HARNESS_ROOT="$T" HARNESS_TODAY=2026-12-18 "$PY" "$T/scripts/session-start.py" --hook; }
hookjson | "$PY" -c "import json,sys;d=json.load(sys.stdin);assert 'setup.py' in d['systemMessage'] and 'Session start' in d['hookSpecificOutput']['additionalContext']" 2>/dev/null \
  && ok "--hook: warning goes to the user (systemMessage), full text to the model" || bad "--hook json: $(hookjson)"
"$PY" "$T/scripts/setup.py" >/dev/null
hookjson | "$PY" -c "import json,sys;d=json.load(sys.stdin);assert 'systemMessage' not in d" 2>/dev/null \
  && ok "--hook: no warning → no systemMessage" || bad "--hook clean: $(hookjson)"
echo '{broken' > "$T/.claude/settings.local.json"
out=$(start); code=$?; [ $code -eq 0 ] && echo "$out" | grep -q "cannot be read" && ok "broken settings.local.json → warning, session starts" || bad "broken json: $code $out"
echo '[]' > "$T/.claude/settings.local.json"
out=$(start); [ $? -eq 0 ] && echo "$out" | grep -q "not a JSON object" && echo "$out" | grep -q "## Memory" \
  && ok "settings.local.json not an object → warning, rest of the start intact" || bad "start on []: $out"

echo; echo "$P/$((P+F))"
[ $F -eq 0 ]
