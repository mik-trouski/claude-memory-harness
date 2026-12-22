#!/usr/bin/env bash
# tests/run.sh — regression for the memory mechanics on throwaway copies of the repo.
# Uses tests/fixtures/, not your memory/, so it keeps passing as your memory grows; examples/alex is checked as shipped, while it is there.
#   bash tests/run.sh                        → one line per case and "N/N"; exit 1 if anything fails
#   PY=/usr/bin/python3 bash tests/run.sh    → the same on another interpreter
set -u
PY="${PY:-python3}"
SRC="$(cd "$(dirname "$0")/.." && pwd)"
P=0; F=0; TMPS=()
trap 'rm -rf "${TMPS[@]}"' EXIT
ok()  { P=$((P+1)); echo "  ✅ $1"; }
skip() { echo "  ⏭  $1"; }
ROOT_USER=$([ "$(id -u)" = 0 ] && echo 1)  # root ignores chmod a-w: read-only cases would prove nothing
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
! grep -q "^## Rules" "$T/memory/MEMORY.md" && grep -q "tests-before-refactor" "$T/memory/MEMORY.md" && ok "no Rules section (rules live in CLAUDE.md); a former rule record is an ordinary index line" || bad "rules section: $(cat "$T/memory/MEMORY.md")"
grep -q "billing-migration" "$T/memory/MEMORY.md" && ok "load: index record has an index line" || bad "index line missing"
! grep -q "^\*\*episodic" "$T/memory/MEMORY.md" && grep -q "dual-writes-live" "$T/memory/hub-episodic.md" \
  && ok "episodic stays out of the index, is in its hub" || bad "episodic placement"
rec user_x.md user
out=$(idx --check 2>&1); [ $? -eq 1 ] && echo "$out" | grep -q "MEMORY.md does not match" && ok "--check flags a stale index, and says why" || bad "--check stale: $out"
idx >/dev/null 2>&1; echo "tampered" >> "$T/memory/hub-user.md"
idx --check 2>&1 | grep -q "hub-user.md is out of date" && ok "--check flags a stale hub" || bad "stale hub missed"

echo "== empty memory (a fresh clone)"
fresh
rm -f "$T"/memory/*.md
if [ -z "$(find "$SRC/memory" -name '*_*.md' -not -name 'hub-*' 2>/dev/null)" ]; then  # the repo as shipped: test the files a clone gets
  cp "$SRC/memory/MEMORY.md" "$T/memory/"; cp "$SRC/cos/loops.md" "$T/cos/"
  grep -q "<!-- template: not filled yet" "$SRC/identity.md" 2>/dev/null && cp "$SRC/identity.md" "$T/"  # the template a clone gets, not a missing file
  idx --check >/dev/null 2>&1 && ok "shipped root (MEMORY.md, loops.md) passes --check as is" || bad "shipped root: $(idx --check 2>&1)"
else  # your memory has records: the same case on stand-ins
  skip "shipped root files not tested: memory/ holds your records"
  printf '| slug | type | what | trigger | status | source |\n|---|---|---|---|---|---|\n' > "$T/cos/loops.md"
fi
out=$(idx 2>&1); code=$?
[ $code -eq 0 ] && idx --check >/dev/null 2>&1 && ok "no records → index builds, --check clean" || bad "empty build ($code): $out"
echo "$out" | head -1 | grep -q "records 0 · " && ok "status line with no records: no empty brackets" || bad "status line: $(echo "$out" | head -1)"
grep -q "_Nothing yet" "$T/memory/MEMORY.md" && grep -q "_No records yet._" "$T/memory/MEMORY.md" \
  && grep -q "_No sessions saved yet._" "$T/memory/MEMORY.md" && ok "every empty section says so (Index, Hubs, Recent)" || bad "empty sections: $(cat "$T/memory/MEMORY.md")"
! ls "$T"/memory/hub-*.md >/dev/null 2>&1 && ok "no hub files without records" || bad "hub written for nothing"
out=$(start)
echo "$out" | grep -q "Memory is not connected" && echo "$out" | grep -q "Profile not filled" && ! echo "$out" | grep -q -E "❌|🔴|crashed" \
  && ok "fresh clone start: only 'connect memory' and 'fill profile', no errors" || bad "fresh start: $out"
rec project_p.md project; idx >/dev/null 2>&1
grep -q "_Nothing yet" "$T/memory/MEMORY.md" && grep -q "\[project\](hub-project.md) 1" "$T/memory/MEMORY.md" \
  && ok "only search-type records → Index says nothing yet, Hubs list them" || bad "search-only: $(cat "$T/memory/MEMORY.md")"

echo "== example (examples/alex)"
if [ -d "$SRC/examples/alex" ]; then  # /onboard offers to delete the example
[ ! -e "$SRC/examples/alex/CLAUDE.md" ] && [ ! -e "$SRC/examples/alex/.claude" ] \
  && ok "the example has no CLAUDE.md or .claude/ (Claude Code would load Alex's rules into your session)" || bad "examples/alex has CLAUDE.md or .claude/"
E=$(mktemp -d); TMPS+=("$E"); cp -R "$SRC/examples/alex/." "$E/"  # a copy: --check takes a lock file in memory/
out=$(HARNESS_ROOT="$E" "$PY" "$SRC/scripts/memory-index.py" --check 2>&1)
[ $? -eq 0 ] && ok "example index and hubs match its records (regenerate: HARNESS_ROOT=examples/alex python3 scripts/memory-index.py)" || bad "example stale or broken: $out"
out=$(HARNESS_ROOT="$E" HARNESS_TODAY=2026-12-19 "$PY" "$SRC/scripts/session-start.py" 2>&1)
! echo "$out" | grep -q -E "not parsed|expected open or closed|no trigger date" && ok "example loops all parse" || bad "example loops: $out"
dups=$(ls "$E/memory" | sed -n 's/^episodic_\([0-9-]*\)_.*/\1/p' | sort | uniq -d)
[ -z "$dups" ] && ok "example episodes have distinct dates (same-day order depends on file time, which a clone resets)" || bad "same-day episodes: $dups"
missing=$("$PY" -c "import os,re,sys;b=sys.argv[1];print(' '.join(l for l in re.findall(r'\]\(([^)]+)\)',open(b+'/README.md').read()) if not os.path.exists(os.path.join(b,l))))" "$E")
[ -z "$missing" ] && ok "example README links resolve" || bad "example README links: $missing"
dangling=$("$PY" - "$E/memory" <<'EOF'
import glob, os, re, sys
b = sys.argv[1]; ps = glob.glob(b + "/**/*.md", recursive=True)
stems = {os.path.splitext(os.path.basename(p))[0] for p in ps}
print(" ".join(sorted({f"{os.path.relpath(p, b)}→{l}" for p in ps for l in re.findall(r"\[\[([^\]|#]+)", open(p, encoding="utf-8").read()) if l not in stems})))
EOF
)
rc=$?; [ $rc -eq 0 ] && [ -z "$dangling" ] && ok "every [[link]] in the example has a record (--check does not check wiki links)" || bad "example dangling links: $dangling"
evid=$("$PY" - "$E/memory" <<'EOF'
import glob, os, re, sys
b = sys.argv[1]; bad = []
for p in sorted(glob.glob(b + "/pattern_*.md")):
    s = open(p, encoding="utf-8").read(); n = os.path.basename(p)
    if "\n## Evidence\n" not in s: bad.append(f"{n}: no ## Evidence"); continue
    ev = re.split(r"^## ", s.split("\n## Evidence\n", 1)[1], flags=re.M)[0]
    lines = re.findall(r"^- (\d{4}-\d{2}-\d{2}): .*?(?:\[→ ([^\]]+)\])?$", ev, re.M)
    bad += [f"{n}: malformed evidence line {l[:30]}" for l in re.findall(r"^- .*$", ev, re.M) if not re.match(r"- \d{4}-\d{2}-\d{2}: ", l)]
    if len(lines) < 3: bad.append(f"{n}: {len(lines)} evidence lines")
    for date, src in lines:
        if not src or not os.path.exists(f"{b}/{src}.md"): bad.append(f"{n}: {date} has no source in memory")
        elif not src.startswith("episodic_" + date): bad.append(f"{n}: {date} linked to {src} — another day")
    cnt = re.search(r"evidence_count: (\d+)", s); last = re.search(r"last_evidence: (\S+)", s)
    h = re.search(r"hook: (.*)", s); times = h and re.search(r"\((\d+)×\)", h.group(1))
    if not cnt or int(cnt.group(1)) < len(lines): bad.append(f"{n}: evidence_count")
    elif times and times.group(1) != cnt.group(1): bad.append(f"{n}: hook ({times.group(1)}×) ≠ evidence_count {cnt.group(1)}")
    if not last or not lines or last.group(1) != lines[-1][0]: bad.append(f"{n}: last_evidence")
ids = [re.search(r"originSessionId: (\S+)", open(p, encoding="utf-8").read()) for p in glob.glob(b + "/episodic_*.md")]
if not all(ids) or len({i.group(1) for i in ids}) != len(ids): bad.append("episodes: originSessionId missing or repeated")
print("; ".join(bad))
EOF
)
rc=$?; [ $rc -eq 0 ] && [ -z "$evid" ] && ok "example patterns: 3+ evidence lines, each linked to that day's episode; count, hook and date agree; episodes carry distinct originSessionId" || bad "example evidence: $evid"

else skip "examples/alex removed — example checks skipped"
fi

echo "== schema"
fresh
rec user_link.md user d "" "see [missing](nowhere.md)"
idx 2>&1 | grep -q "❌ user_link.md: broken link → nowhere.md" && ok "broken link → error naming the file" || bad "broken link: $(idx 2>&1)"
rm "$T/memory/user_link.md"
printf -- '---\nname: ""\ndescription: d\nmetadata:\n  type: user\n---\nbody\n' > "$T/memory/user_ru.md"  # what Claude Code leaves of a Russian name
printf -- '---\ndescription: d\nmetadata:\n  type: user\n---\nbody\n' > "$T/memory/user_noname.md"
idx >/dev/null 2>&1; out=$(idx --check 2>&1)
[ $? -eq 0 ] && ! echo "$out" | grep -q "❌" && grep -q "user_ru.md" "$T/memory/hub-user.md" && grep -q "user_noname.md" "$T/memory/hub-user.md" \
  && ok "empty or missing name → no error, indexed by file name (Claude Code empties non-Latin names)" || bad "empty name: $out"
rm "$T/memory/user_ru.md" "$T/memory/user_noname.md"
mkdir -p "$T/memory/archive" "$T/memory/team/archive"
rec archive/user_old.md user d "  status: archived\n" "see [gone](gone.md)"
rec team/archive/user_old2.md user d "  status: archived\n" "see [gone](gone.md)"
out=$(idx 2>&1); [ $? -eq 0 ] && echo "$out" | grep -q "⚠️  archive/user_old.md: broken link" && echo "$out" | grep -q "⚠️  team/archive/user_old2.md: broken link" \
  && ok "archive/ at any depth: broken link is a warning, not an error" || bad "archive: $out"
rm -rf "$T/memory/archive" "$T/memory/team"
for v in '#1 priority for Alex' 'Alex prefers:' '"half" quoted' 'a: b'; do
  rec user_y.md user "$v"
  idx 2>&1 | grep -q "❌ user_y.md: \`description\` would be read differently" || { bad "unsafe YAML not flagged: $v"; continue; }
  ok "unsafe YAML flagged: $v"
done
for v in '"a" and "b"' "'it's'" '"a\"'; do
  rec user_y.md user "$v"
  idx 2>&1 | grep -q "❌ user_y.md: \`description\` would be read differently" && ok "quote inside the same quotes flagged: $v" || bad "inner quote missed: $v"
done
rec user_y.md user '?foo and "quoted \" inside"'
idx 2>&1 | grep -q "❌ user_y.md" && bad "false positive: ?foo" || ok "a leading ? without a space is plain text"
rec user_y.md user '"caf\u00e9 a\tb \"q\""'
idx >/dev/null 2>&1; grep -qF 'caf\u00e9 a\tb "q"' "$T/memory/MEMORY.md" && ok "front matter: \\\" unescaped, other escapes kept as written" || bad "fm escapes: $(grep user_y "$T/memory/MEMORY.md")"
rec user_y.md user "'it''s fine'"
idx >/dev/null 2>&1; grep -q "it's fine" "$T/memory/MEMORY.md" && ok "single-quoted '' is unescaped" || bad "'' escape"
rm "$T/memory/user_y.md"
printf '\xef\xbb\xbf---\nname: bom\ndescription: d\nmetadata:\n  type: user\n---\nbody\n' > "$T/memory/user_bom.md"
printf -- '---\r\nname: crlf\r\ndescription: d\r\nmetadata:\r\n  type: user\r\n---\r\nbody\r\n' > "$T/memory/user_crlf.md"
out=$(idx 2>&1); [ $? -eq 0 ] && grep -q "user_bom.md" "$T/memory/MEMORY.md" && grep -q "user_crlf.md" "$T/memory/MEMORY.md" \
  && ok "BOM and CRLF records are indexed" || bad "bom/crlf: $out"
rec user_t.md user d "" "inline ~~~ here [x](nope.md) and ~~~ there"
idx 2>&1 | grep -q "❌ user_t.md: broken link → nope.md" && ok "inline ~~~ in prose is not a code fence" || bad "tilde: $(idx 2>&1)"
rm "$T/memory/user_t.md"
rec user_w.md user d "" "see [[tests-befor-refactor]] and [[api-rate-limits]]"
! idx 2>&1 | grep -q "wiki link" && ok "without --hint-for: no typo check (fast, no repeating hint at every start)" || bad "typo check ran unasked"
out=$(idx --hint-for user_w.md 2>&1)
echo "$out" | grep -q "⚠️  user_w.md: wiki link \[\[tests-befor-refactor\]\] has no record — did you mean \[\[tests-before-refactor\]\]?" \
  && ok "wiki link that looks like a typo → hint naming the file and the likely target" || bad "wiki typo: $out"
! echo "$out" | grep -q "api-rate-limits" && ok "wiki link to a record not written yet → silent (as Claude Code's memory says)" || bad "future link flagged: $out"
rec user_w2.md user d "" "see [[2026-12-02_dual-writes-live]], [[billing-migration-v2]], [[tests-before-refactors]], [[project_billing-migration.md]]"
out=$(idx --hint-for user_w2.md 2>&1); ! echo "$out" | grep -q "wiki link" && ok "dated, versioned, plural and .md links are not called typos" || bad "false typo: $out"
rm "$T/memory/user_w2.md"
rec meta_x.md meta
idx 2>&1 | grep -q "❌ meta_x.md: type 'meta' is not one of" && ok "type meta is gone: six types" || bad "meta: $(idx 2>&1)"
rm "$T/memory/meta_x.md"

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

echo "== a record under the name of a generated hub"
for f in hub-feedback.md hub-pattern.md; do for kind in record plain; do  # feedback has records, pattern has none: overwritten in one case, deleted in the other
  fresh
  rm -f "$T"/memory/pattern_*.md; idx >/dev/null 2>&1
  rec "$f" project d "" "my own text"; [ $kind = plain ] && printf '# My notes\nmy own text\n' > "$T/memory/$f"
  err=$(hook "$T/memory/$f" 2>&1); code=$?
  [ $code -eq 2 ] && echo "$err" | grep -q "❌ $f: this name belongs to a generated hub" && ok "$f, $kind: the hook asks to rename it" || bad "$f, $kind: hook $code $err"
  grep -q "my own text" "$T/memory/$f" 2>/dev/null && ok "$f, $kind: the text is neither overwritten nor deleted" || bad "$f, $kind: the text is gone"
  out=$(idx --check 2>&1)
  echo "$out" | grep -q "❌ $f: this name belongs" && ! echo "$out" | grep -q -E "$f is out of date|$f — hub of a type" && ok "$f, $kind: --check names it once, not as a stale hub" || bad "$f, $kind: $out"
done; done
fresh
rm "$T/memory/hub-user.md" 2>/dev/null; printf '# My notes\nmy own text\n' > "$T/memory/Hub-User.md"; rec user_c.md user
out=$(idx 2>&1); grep -q "my own text" "$T/memory/Hub-User.md" && echo "$out" | grep -q "❌ Hub-User.md:" && ok "Hub-User.md: kept and named, whether or not the file system tells case apart" || bad "case: $out"

fresh
rec user_c.md user; idx >/dev/null 2>&1; rec hub-user.md user d "" "my own text"
err=$(hook "$T/memory/Hub-User.md" 2>&1); [ $? -eq 2 ] && echo "$err" | grep -q "❌ hub-user.md:" && ok "the hook matches the name whatever its case" || bad "hook case: $err"

echo "== load: always is not used (rules live in CLAUDE.md)"
fresh
rec feedback_x.md feedback d "  load: always\n"
out=$(idx 2>&1); code=$?
[ $code -eq 1 ] && echo "$out" | grep -q 'feedback_x.md: load: always is not used' && echo "$out" | grep -q '"My rules" in CLAUDE.md' \
  && ok "load: always → an error that points to \"My rules\" in CLAUDE.md" || bad "load always: $code $out"
! grep -q "feedback_x" "$T/memory/MEMORY.md" && ok "…and the record is not indexed until fixed" || bad "load always indexed"

echo "== concurrent rebuilds take turns"
fresh
"$PY" -c "import fcntl,sys,time;f=open(sys.argv[1],'a');fcntl.flock(f,fcntl.LOCK_EX);open(sys.argv[2],'w');time.sleep(1.5);open(sys.argv[3],'w')" \
  "$T/memory/.index.lock" "$T/held" "$T/released" &
for _ in $(seq 1 50); do [ -f "$T/held" ] && break; sleep 0.1; done
idx >/dev/null 2>&1; [ -f "$T/released" ] && ok "a rebuild waits for the one holding the lock" || bad "rebuild did not wait for the lock"
wait
rm -f "$T/held" "$T/released"; rec user_late.md user
"$PY" -c "import fcntl,sys,time;f=open(sys.argv[1],'a');fcntl.flock(f,fcntl.LOCK_EX);open(sys.argv[2],'w');time.sleep(3);open(sys.argv[3],'w')" \
  "$T/memory/.index.lock" "$T/held" "$T/released" &
for _ in $(seq 1 50); do [ -f "$T/held" ] && break; sleep 0.1; done
out=$(HARNESS_LOCK_WAIT=0.3 idx 2>&1)
[ ! -f "$T/released" ] && echo "$out" | grep -q "held for over 0.3 s — rebuilt without the lock" && grep -q "user_late.md" "$T/memory/MEMORY.md" \
  && ok "a stuck lock: waits its limit, then rebuilds with a warning" || bad "lock timeout: $out"
wait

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

echo "== writes"
fresh
if [ -n "$ROOT_USER" ]; then skip "atomic write (running as root)"; else
chmod a-w "$T/memory/MEMORY.md"; rec user_atomic.md user
out=$(idx 2>&1); code=$?
[ $code -eq 0 ] && grep -q "user_atomic.md" "$T/memory/MEMORY.md" && [ -z "$(ls "$T/memory" | grep '\.tmp$')" ] \
  && ok "MEMORY.md is replaced through a temp file (works over a read-only file, no .tmp left)" || bad "atomic write: $code $out"
fi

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
subst "$T/memory/MEMORY.md" "Memory dispatcher." "Memory dispatcher. See [Ghost](project_ghost.md) and [Billing](project_billing-migration.md).
- [Ghost](project_ghost.md)
Alex keeps this header.
- [Ext](https://example.com/guide.md)
- [Up](HTTPS://example.com/x.md)
~~~
- [y](memory/bar.md)
~~~
\`\`\`
- [x](memory/foo.md)
\`\`\`"
out=$(idx 2>&1); echo "$out" | grep -q "❌ MEMORY.md: pointer above the markers to a missing record project_ghost.md" && grep -q "Alex keeps this header" "$T/memory/MEMORY.md" \
  && [ "$(echo "$out" | grep -c "pointer above the markers")" = 1 ] \
  && ok "header is kept; a dead pointer in it is an error; URLs and code are not" || bad "header: $out"
fresh
grep -v "AUTO:END" "$T/memory/MEMORY.md" > "$T/m" && mv "$T/m" "$T/memory/MEMORY.md"
out=$(idx 2>&1); [ "$(grep -c "AUTO:START" "$T/memory/MEMORY.md")" = 1 ] && rm "$T/memory/MEMORY.md.before-repair" && idx --check >/dev/null 2>&1 && echo "$out" | grep -q "❌ MEMORY.md: AUTO:END marker missing" \
  && ok "END marker lost → repaired, one generated block, error" || bad "lost END: $out"
fresh
grep -v "AUTO:END" "$T/memory/MEMORY.md" > "$T/m" && mv "$T/m" "$T/memory/MEMORY.md"
err=$(hook "$T/memory/MEMORY.md" 2>&1); [ $? -eq 2 ] && echo "$err" | grep -q "as MEMORY.md.before-repair" && ok "…and the hook tells the model where the previous file is" || bad "lost marker silent in hook: $err"
fresh
printf 'My own header line.\n\n## Index of the house\n\n## Index\n\nmine\n\n## Notes\n' > "$T/m"; grep -v "AUTO:START" "$T/memory/MEMORY.md" >> "$T/m" && mv "$T/m" "$T/memory/MEMORY.md"
out=$(idx 2>&1); [ "$(grep -c "^## Index$" "$T/memory/MEMORY.md")" = 2 ] && grep -q "## Notes" "$T/memory/MEMORY.md" && rm "$T/memory/MEMORY.md.before-repair" && idx --check >/dev/null 2>&1 \
  && ok "START marker lost → repaired, header kept" || bad "lost START: $out $(cat "$T/memory/MEMORY.md")"
for lost in END START BOTH BROKEN NO-INDEX NO-RECENT; do  # NO-*: the marker went together with the heading next to it
  fresh
  "$PY" - "$T/memory/MEMORY.md" "$lost" <<'PYEOF'
import re, sys
p, lost = sys.argv[1:]
s = open(p, encoding="utf-8").read()
s = "My header.\n\n" + s + "\nmine 1\n\n## Index\n\nmine 2\n\n## Recent\n\nmine 3\n"
if lost in ("END", "BOTH", "NO-RECENT"): s = s.replace("<!-- AUTO:END -->", "")
if lost in ("START", "BOTH", "NO-INDEX"): s = re.sub(r"<!-- AUTO:START.*?-->\n", "", s)
if lost == "NO-INDEX": s = s.replace("## Index\n", "", 1)
if lost == "NO-RECENT": s = s.replace("## Recent\n", "", 1)
if lost == "BROKEN": s = s.replace("AUTO:START — ", "AUTO:START - ")
open(p, "w", encoding="utf-8").write(s)
PYEOF
  cp "$T/memory/MEMORY.md" "$T/before"
  idx --check >/dev/null 2>&1; [ ! -f "$T/memory/MEMORY.md.before-repair" ] && cmp -s "$T/before" "$T/memory/MEMORY.md" && ok "marker lost ($lost): --check writes nothing" || bad "$lost: --check wrote"
  for n in 1 2 3 4 5 6 7; do echo broken > "$T/memory/user_bad$n.md"; done  # a session start shows the first 6 problems only
  rec user_other.md user; err=$(hook "$T/memory/user_other.md" 2>&1); code=$?
  [ $code -eq 2 ] && echo "$err" | grep -q "marker missing" && ok "marker lost ($lost): told after a write to any record" || bad "$lost: hook $code $err"
  cmp -s "$T/before" "$T/memory/MEMORY.md.before-repair" && ok "marker lost ($lost): the previous file is kept whole" || bad "$lost: no backup"
  [ "$(grep -c "AUTO:" "$T/memory/MEMORY.md")" = 2 ] && [ "$(grep -c "^## Hubs" "$T/memory/MEMORY.md")" = 1 ] && grep -q "user_other" "$T/memory/MEMORY.md" \
    && ok "marker lost ($lost): one block, rebuilt" || bad "$lost: $(cat "$T/memory/MEMORY.md")"
  [ "$lost" = NO-INDEX ] || { grep -q "^My header" "$T/memory/MEMORY.md" && ok "marker lost ($lost): the header stays" || bad "$lost: $(cat "$T/memory/MEMORY.md")"; }
  start 2>&1 | grep -q "MEMORY.md.before-repair: MEMORY.md as it was" && ok "marker lost ($lost): every session start names the backup, above other problems" || bad "$lost: $(start 2>&1)"
done
grep -v "AUTO:END" "$T/memory/MEMORY.md" > "$T/m" && mv "$T/m" "$T/memory/MEMORY.md"; idx >/dev/null 2>&1
cmp -s "$T/before" "$T/memory/MEMORY.md.before-repair" && [ -f "$T/memory/MEMORY.md.before-repair-2" ] && ok "a second repair does not overwrite the first backup" || bad "backups: $(ls "$T/memory")"
fresh
grep -v "AUTO:END" "$T/memory/MEMORY.md" > "$T/m" && mv "$T/m" "$T/memory/MEMORY.md"; printf '\nprecious text\nnever remove <!-- AUTO:END --> by hand\n' >> "$T/memory/MEMORY.md"
idx >/dev/null 2>&1; grep -q "precious text" "$T/memory/MEMORY.md.before-repair" 2>/dev/null && ok "a marker quoted in prose is not a marker: the lost one is noticed" || bad "quoted END: $(cat "$T/memory/MEMORY.md")"
fresh
rm -f "$T"/memory/*_*.md "$T"/memory/hub-*.md; idx >/dev/null 2>&1; grep -v "AUTO:" "$T/memory/MEMORY.md" > "$T/m" && mv "$T/m" "$T/memory/MEMORY.md"
idx 2>&1 | grep -q "marker missing" && [ "$(grep -c "^## Hubs" "$T/memory/MEMORY.md")" = 1 ] && ok "both markers lost with no records → repaired too" || bad "both lost, empty: $(cat "$T/memory/MEMORY.md")"
fresh
grep -v "AUTO:" "$T/memory/MEMORY.md" > "$T/m" && mv "$T/m" "$T/memory/MEMORY.md"; printf '\n## Index\n\nsee [mine](hub-user.md)\n' >> "$T/memory/MEMORY.md"
idx >/dev/null 2>&1; [ "$(grep -c "^## Hubs" "$T/memory/MEMORY.md")" = 1 ] && ok "both markers lost, own Index below → the old block does not stay as a header" || bad "own Index below: $(cat "$T/memory/MEMORY.md")"
fresh
echo "from an editor" > "$T/memory/MEMORY.md.bak"; idx --check >/dev/null 2>&1 && ok "somebody's own MEMORY.md.bak is not taken for ours" || bad "foreign .bak: $(idx --check 2>&1)"
fresh
{ printf -- '---\ntags: x\n---\n\n'; cat "$T/memory/MEMORY.md"; } > "$T/m" && mv "$T/m" "$T/memory/MEMORY.md"
rec user_fm.md user; hook "$T/memory/user_fm.md" >/dev/null 2>&1 && grep -q "user_fm.md" "$T/memory/MEMORY.md" && idx --check >/dev/null 2>&1 && ok "a header that starts with --- does not freeze the index" || bad "--- header: $(idx --check 2>&1)"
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
echo "tampered" >> "$T/memory/hub-feedback.md"
hook "$T/memory/hub-feedback.md" >/dev/null 2>&1 && idx --check >/dev/null 2>&1 && ! grep -q tampered "$T/memory/hub-feedback.md" \
  && ok "model edit of a generated hub → rebuild restores it" || bad "hub edit: $(idx --check 2>&1)"
fresh
rec user_x2.md bogus; rec user_x.md user
hook "$T/memory/user_x.md" >/dev/null 2>&1 && ok "user_x.md is not blamed for user_x2.md" || bad "substring blame"
fresh
if [ -n "$ROOT_USER" ]; then skip "crash on a read-only memory/ (running as root)"; else
rec user_new.md user; chmod a-w "$T/memory"
err=$(hook "$T/memory/user_new.md" 2>&1); code=$?
[ $code -eq 2 ] && echo "$err" | grep -q "crashed: PermissionError.*(at memory-index.py:" && ok "memory-index crash → hook exit 2, reason with file:line" || bad "crash swallowed: $code $err"
out=$(start); echo "$out" | grep -q "^- memory-index: 🔴 crashed" && ! echo "$out" | grep -q "🟢" \
  && ok "write fails → session start says crashed, never 🟢" || bad "crash at start: $out"
chmod u+w "$T/memory"
fi
fresh
printf '\xff\n' >> "$T/memory/MEMORY.md"
idx 2>&1 | grep -q "crashed: UnicodeDecodeError.*(at memory-index.py:[0-9]*)" && ok "crash inside the stdlib → points at the line of memory-index.py" || bad "frame: $(idx 2>&1)"
fresh
rm -f "$T/memory/.index.lock"; chmod a-w "$T/memory"
out=$(idx 2>&1); code=$?; chmod u+w "$T/memory"
[ $code -eq 0 ] && echo "$out" | grep -q "nothing changed" && ok "read-only memory/ with an up-to-date index → clean, no crash" || bad "read-only: $code $out"
fresh
mkdir "$T/scripts.bak"; cp "$T/scripts/memory-index.py" "$T/scripts.bak/"; echo "def (" >> "$T/scripts/memory-index.py"
rec user_new.md user
hook "$T/memory/user_new.md" >/dev/null 2>&1; [ $? -eq 2 ] && ok "memory-index dies before its status line → hook exit 2" || bad "SyntaxError swallowed by the hook"
cp "$T/scripts.bak/memory-index.py" "$T/scripts/"
fresh
mkdir -p "$T/memory/team"; rec team/feedback_a.md feedback d "  load: always\n"
err=$(hook "$T/memory/team/feedback_a.md" 2>&1); code=$?
[ $code -eq 2 ] && echo "$err" | grep -q "team/feedback_a.md: load: always is not used" && ok "a load: always error of a record in a subfolder reaches the hook" || bad "subfolder rule: $code $err"

echo "== session start"
fresh
rec user_bash.md user
start >/dev/null; idx --check >/dev/null 2>&1 && ok "session start rebuilds an index left stale by a Bash write" || bad "start did not rebuild"
rec user_bad.md bogus
start | grep -q "❌ user_bad.md: type 'bogus'" && ok "record errors are shown at session start" || bad "errors hidden: $(start)"
fresh
mkdir -p "$T/memory/archive"; rec archive/user_old.md user d "  status: archived\n" "see [gone](gone.md)"
start | grep -q "⚠️  archive/user_old.md: broken link" && ok "warnings are shown at session start" || bad "warnings hidden: $(start)"
mkdir -p "$T/memory/archive"
for i in 1 2 3 4 5 6 7; do rec "archive/feedback_old$i.md" feedback d "  status: archived\n" "see [x](nope$i.md)"; done
rec user_bad.md bogus
out=$(start); echo "$out" | grep -q "❌ user_bad.md" && echo "$out" | grep -q "… [0-9]* more — run" \
  && ok "errors are shown before warnings; the cut says how many more" || bad "errors hidden behind warnings: $out"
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
"$PY" "$T/scripts/setup.py" >/dev/null
"$PY" -c "import json,sys;d=json.load(open(sys.argv[1]));assert d['permissions']=={'allow':['Bash(ls)']}" \
  "$T/.claude/settings.local.json" 2>/dev/null && ok "setup run twice leaves the user's permissions as they were" || bad "setup touched permissions: $(cat "$T/.claude/settings.local.json")"
echo '[]' > "$T/.claude/settings.local.json"
out=$("$PY" "$T/scripts/setup.py" 2>&1); [ $? -ne 0 ] && echo "$out" | grep -q "not a JSON object" && [ "$(cat "$T/.claude/settings.local.json")" = "[]" ] \
  && ok "settings.local.json not an object → refuses, file untouched" || bad "setup on []: $out"

echo "== memory location warning at session start"
fresh
start | grep -q "Memory is not connected" && ok "setup never run → warning" || bad "no warning without setup"
out=$(start); echo "$out" | grep -q "memory index" && ! echo "$out" | grep -q -i "outside this repo\|memories go to\|reach this repo" \
  && ok "not connected → says the memory index is not loaded, not that records go elsewhere (measured: they land in memory/)" || bad "not-connected wording: $out"
"$PY" "$T/scripts/setup.py" >/dev/null
! start | grep -q "⚠️ Memory" && ok "after setup → no warning" || bad "warning after setup: $(start | head -5)"
OLD=$T; fresh; cp "$OLD/.claude/settings.local.json" "$T/.claude/"
out=$(start); echo "$out" | grep -q "Memory points elsewhere" && echo "$out" | grep -q "/onboard" \
  && ok "folder moved (path points to old copy) → warning with the fix" || bad "moved folder: $out"
hookjson() { HARNESS_ROOT="$T" HARNESS_TODAY=2026-12-18 HARNESS_CLAUDE_STARTED=9999999999 "$PY" "$T/scripts/session-start.py" --hook </dev/null; }
hookjson | "$PY" -c "import json,sys;d=json.load(sys.stdin);assert '/onboard' in d['systemMessage'] and 'Session start' in d['hookSpecificOutput']['additionalContext']" 2>/dev/null \
  && ok "--hook: warning goes to the user (systemMessage), full text to the model" || bad "--hook json: $(hookjson)"
"$PY" "$T/scripts/setup.py" >/dev/null
hookjson | "$PY" -c "import json,sys;d=json.load(sys.stdin);assert 'Profile not filled' in d['systemMessage']" 2>/dev/null \
  && ok "--hook: memory connected, profile empty → systemMessage says /onboard" || bad "--hook profile: $(hookjson)"
printf '# Who I am\n\n## Me — the assistant\nJuno.\n' > "$T/identity.md"
hookjson | "$PY" -c "import json,sys;d=json.load(sys.stdin);assert 'systemMessage' not in d" 2>/dev/null \
  && ok "--hook: no warning → no systemMessage" || bad "--hook clean: $(hookjson)"
echo '{broken' > "$T/.claude/settings.local.json"
out=$(start); code=$?; [ $code -eq 0 ] && echo "$out" | grep -q "cannot be read" && ok "broken settings.local.json → warning, session starts" || bad "broken json: $code $out"
echo '[]' > "$T/.claude/settings.local.json"
out=$(start); [ $? -eq 0 ] && echo "$out" | grep -q "not a JSON object" && echo "$out" | grep -q "## Memory" \
  && ok "settings.local.json not an object → warning, rest of the start intact" || bad "start on []: $out"

echo "== restart pending (setup.py changed the path after Claude Code started)"
fresh
M="$T/.claude/.restart-pending"
hs() { HARNESS_ROOT="$T" HARNESS_TODAY=2026-12-18 HARNESS_CLAUDE_STARTED="$1" "$PY" "$T/scripts/session-start.py" --hook </dev/null; }
js() { "$PY" -c "import json,sys;d=json.load(sys.stdin);c=d['hookSpecificOutput']['additionalContext'];m=d.get('systemMessage','');$1" 2>/dev/null; }
"$PY" "$T/scripts/setup.py" >/dev/null
[ -f "$M" ] && ok "setup.py changed the path → restart mark" || bad "no restart mark after setup"
MT=$("$PY" -c "import os,sys;print(int(os.path.getmtime(sys.argv[1])))" "$M")
hs $((MT-60)) | js "assert 'Restart pending' in c and 'Memory is not connected' not in c and '/clear is not enough' in m and 'run /onboard' in m and 'then run' not in m and 'setup.py' not in m and 'memory index' in c and 'still go to memory/' in c and 'need not wait' in c and 'before anything else' not in c.split('## ⚠️ Profile')[0]" \
  && ok "Claude Code started before the mark (/clear, compaction) → 'Restart pending': a new session; /onboard need not wait (profile empty)" || bad "pending: $(hs $((MT-60)))"
printf '# Who I am\n\n## Me — the assistant\nJuno.\n' > "$T/identity.md"
hs $((MT-60)) | js "assert 'Restart pending' in c and '/onboard' not in m and '/onboard' not in c.split('## Memory')[0]" && ok "Restart pending, profile filled → a new session only, no /onboard" || bad "pending filled: $(hs $((MT-60)))"
rm "$T/identity.md"
hs $((MT+5)) | js "assert 'Session start' in c and 'Restart pending' not in c" \
  && ok "started after the mark (a restart, a --resume, another session) → clean" || bad "after restart warned: $(hs $((MT+5)))"
hs $((MT-1)) | js "assert 'Restart pending' not in c" && hs $((MT-2)) | js "assert 'Restart pending' in c" \
  && ok "start time read one second early (Linux ps) → clean; two seconds → warning" || bad "tolerance: $(hs $((MT-1)))"
out=$(HARNESS_ROOT="$T" HARNESS_TODAY=2026-12-18 HARNESS_CLAUDE_STARTED=$((MT-60)) "$PY" "$T/scripts/session-start.py")
echo "$out" | grep -q "Session start" && ! echo "$out" | grep -q "Restart pending" && ok "outside a hook the mark is ignored" || bad "plain run: $out"
HARNESS_ROOT="$T" HARNESS_TODAY=2026-12-18 "$PY" "$T/scripts/session-start.py" --hook </dev/null | js "assert 'Session start' in c" \
  && ok "the real process lookup (ps) → valid start, whatever it finds" || bad "ps path broke the hook"
touch -t 202001010000 "$M"; out=$("$PY" "$T/scripts/setup.py" 2>&1); rc=$?
[ $rc -eq 0 ] && echo "$out" | grep -q autoMemoryDirectory && [ "$("$PY" -c "import os,sys;print(int(os.path.getmtime(sys.argv[1])))" "$M")" -lt 1600000000 ] && ok "setup.py again, path unchanged → mark untouched" || bad "mark touched on an unchanged path"
rm "$M"; hs 0 | js "assert 'Restart pending' not in c" && ok "no mark → clean" || bad "warned without a mark"
if ps -o lstart= -p $$ >/dev/null 2>&1; then
ln -s "$(command -v bash)" "$T/claude"  # a stand-in Claude Code, found by its path through ps (a copied system binary will not run on macOS)
"$T/claude" -c "sleep 4; touch '$M'; HARNESS_ROOT='$T' HARNESS_TODAY=2026-12-18 '$PY' '$T/scripts/session-start.py' --hook </dev/null; true" | js "assert 'Restart pending' in c" \
  && ok "the real lookup: ps finds the claude parent, mark newer → warning" || bad "ps lookup did not find the stand-in claude"
"$T/claude" -c "HARNESS_ROOT='$T' HARNESS_TODAY=2026-12-18 '$PY' '$T/scripts/session-start.py' --hook </dev/null; true" | js "assert 'Restart pending' not in c" \
  && ok "the real lookup: claude started after the mark → clean" || bad "ps lookup: a later claude warned"
else skip "ps without lstart (busybox?) — real lookup not tested; the hook stays silent there"; fi

echo "== profile at session start"
fresh
start | grep -q "## ⚠️ Profile not filled" && ok "no identity.md → 'profile not filled'" || bad "missing identity: $(start | head -8)"
printf '<!-- template: not filled yet — run /onboard -->\n# Who I am\n\n## Me — the assistant\n\n## You\n' > "$T/identity.md"
start | grep -q "## ⚠️ Profile not filled" && ok "template identity.md → 'profile not filled'" || bad "template identity: $(start | head -8)"
printf '# Who I am\n\n## Me — the assistant\nJuno.\n' > "$T/identity.md"
! start | grep -q "Profile not filled" && ok "filled identity.md (sections optional) → no warning" || bad "filled identity warned"

printf '\xcf\xf0\xe8\xe2\xe5\xf2\n' > "$T/identity.md"  # cp1251, not UTF-8
out=$(HARNESS_ROOT="$T" HARNESS_TODAY=2026-12-18 HARNESS_CLAUDE_STARTED=9999999999 "$PY" "$T/scripts/session-start.py" --hook </dev/null)
echo "$out" | "$PY" -c "import json,sys;d=json.load(sys.stdin);assert '## Memory' in d['hookSpecificOutput']['additionalContext']" 2>/dev/null \
  && ok "identity.md not in UTF-8 → start still complete (JSON, memory health)" || bad "non-utf8 identity: $out"
rm "$T/identity.md"
out=$(HARNESS_ROOT="$T" HARNESS_TODAY=2026-12-18 HARNESS_CLAUDE_STARTED=9999999999 "$PY" "$T/scripts/session-start.py" --hook </dev/null)
echo "$out" | "$PY" -c "import json,sys;m=json.load(sys.stdin)['systemMessage'];assert 'Memory is not connected' in m and 'profile not filled' in m and m.count('/onboard')==1 and 'setup.py' not in m" 2>/dev/null \
  && ok "--hook: memory not connected and profile empty → one line, one command: /onboard" || bad "systemMessage priority: $out"

echo "== start report fits the hook limit (Claude Code shows a 2 KB preview past 10,000 characters)"
fresh
cp "$T/cos/loops.md" "$T/loops.orig"
ctx() { HARNESS_ROOT="$T" HARNESS_TODAY=2026-12-18 HARNESS_CLAUDE_STARTED=9999999999 "$PY" "$T/scripts/session-start.py" --hook </dev/null | js "$1"; }
ctx "assert 'cut to fit' not in c" && ok "a normal report is not cut" || bad "normal report cut"
"$PY" -c "import sys;open(sys.argv[1],'a').write(''.join(f'| long-{i} | promise | {\"y\"*1500} | 2026-12-01 | open | ep |\n' for i in range(7)))" "$T/cos/loops.md"
ctx "assert len(c.encode('utf-16-le'))//2<=9000 and '## Memory' in c and 'long-0' in c and c.rstrip().endswith('\`python3 scripts/session-start.py\`')" \
  && ok "7 loops of 1,500 characters → cut at 9,000, memory and first loop kept, note says how to see all" || bad "long loops: $(ctx 'print(len(c))')"
[ "$(start | wc -c)" -gt 10000 ] && ok "a plain run prints the full report" || bad "plain run cut too"
cp "$T/loops.orig" "$T/cos/loops.md"
"$PY" -c "import sys;open(sys.argv[1],'a').write(''.join(f'| emoji-{i} | promise | {chr(0x1F525)*1500} | 2026-12-01 | open | ep |\n' for i in range(7)))" "$T/cos/loops.md"
ctx "assert len(c.encode('utf-16-le'))//2<=9000 and 'emoji-0' in c and 'cut to fit' in c" \
  && ok "emoji outside the BMP count twice, as JavaScript counts them → still under 9,000" || bad "emoji loops: $(ctx 'print(len(c.encode(\"utf-16-le\"))//2)')"
cp "$T/loops.orig" "$T/cos/loops.md"
"$PY" -c "import sys;open(sys.argv[1],'a').write(''.join(f'| broken-{i} | promise | too few columns |\n' for i in range(120)))" "$T/cos/loops.md"
ctx "assert c.count('columns instead of 6')==3 and '117 more unparsed rows' in c and 'cut to fit' not in c" \
  && ok "120 unparsed rows → 3 shown and a count, no cut needed" || bad "broken rows: $(ctx 'print(c[-600:])')"
cp "$T/loops.orig" "$T/cos/loops.md"

echo "== harness rules (.claude/rules/harness.md, loaded by Claude Code itself)"
H="$SRC/.claude/rules/harness.md"
grep -qx "@../../identity.md" "$H" && [ -f "$(dirname "$H")/../../identity.md" ] && ok "harness.md brings in identity.md, and the relative path resolves" || bad "harness.md does not load identity.md"
miss=""; for h in "## Session start" "## Language" "## Memory" "## Loops" "## Boundaries"; do grep -qx "$h" "$H" || miss="$miss $h"; done
[ -z "$miss" ] && ok "harness.md keeps the sections the skills and the start hook point to" || bad "harness.md lost:$miss"
n=$(grep -c '`.claude/rules/harness.md` § Memory' "$SRC/.claude/skills/session-save/SKILL.md"); ! grep -q '`CLAUDE.md` § Memory' "$SRC/.claude/skills/session-save/SKILL.md" && [ "$n" -ge 3 ] \
  && ok "/session-save points to .claude/rules/harness.md § Memory ($n places)" || bad "session-save points elsewhere ($n)"
grep -qx "## My rules" "$SRC/CLAUDE.md" && ok "CLAUDE.md has the \"## My rules\" heading (/session-save adds lines under it)" || bad "CLAUDE.md: no \"## My rules\" heading"
! grep -rqE "rules\.toml|load: always" "$SRC/.claude" && ok "no rules.toml or load: always left in the harness texts" || bad "rules.toml or load: always in .claude: $(grep -rlE "rules\.toml|load: always" "$SRC/.claude")"
if git -C "$SRC" rev-parse --git-dir >/dev/null 2>&1; then
  git -C "$SRC" ls-files --error-unmatch CLAUDE.md .claude/rules/harness.md >/dev/null 2>&1 && ok "CLAUDE.md and the harness rules are in git (a clone gets them)" || bad "CLAUDE.md or .claude/rules/harness.md not in git"
else skip "not a git folder — tracked files not checked"; fi

echo "== hint to the model after a write"
fresh
rec user_h.md user d "" "see [[tests-befor-refactor]]"
out=$(hook "$T/memory/user_h.md" 2>/dev/null); code=$?
[ $code -eq 0 ] && echo "$out" | "$PY" -c "import json,sys;d=json.load(sys.stdin)['hookSpecificOutput'];assert d['hookEventName']=='PostToolUse' and 'did you mean [[tests-before-refactor]]' in d['additionalContext']" 2>/dev/null \
  && ok "likely typo in the written file → exit 0 + additionalContext hint" || bad "hint: $code $out"
rec user_h2.md user d "" "see [[api-rate-limits]]"
out=$(hook "$T/memory/user_h2.md" 2>/dev/null); [ $? -eq 0 ] && [ -z "$out" ] && ok "no typo → hook silent" || bad "hook not silent: $out"

echo "== bash guard"
gb() { "$PY" -c 'import json,sys;print(json.dumps({"cwd":sys.argv[2],"tool_input":{"command":sys.argv[1]}}))' "$1" "$SRC" \
  | TMPDIR="${TMPDIR:-/tmp}" CLAUDE_PROJECT_DIR="$SRC" HARNESS_GUARD_STRICT=1 "$PY" "$SRC/.claude/hooks/guard-bash.py"; }
while IFS= read -r c; do c=$(printf '%b' "$c")
  gb "$c" | grep -q '"permissionDecision": "ask"' && ok "asks: $(echo "$c" | head -1)" || bad "bash guard missed: $c"
done <<'CASES'
git commit -m x
git -C /tmp/r commit -m x
git -c a=b push
cd x && git reset --hard
git --git-dir=/x/.git clean -fd
FOO=1 git commit
bash -c "git add -A && git commit"
bash -lc 'cd r; git push'
git -C repo \\\n  commit -m "msg"
cd repo && (git push)
{ git commit -m x; }
if true; then git push; fi
function f { git push; }
x=$(git commit)
echo "$(git commit -m y)"
timeout 60 git push
timeout 0.5 git push
env -u X git commit
sudo -u me git push
nice -n 5 git commit
eval "git push"
git commit -m -h
git clean -fd
git checkout -- .
git checkout scripts/setup.py
git checkout -f main
git switch --discard-changes main
git restore src/a.ts
git rm scripts/setup.py
git stash drop
cat <<'EOF' > memory/x.md && git add memory && git commit -m note\nbody\nEOF
python3 - <<'PY' && git push\nprint(1)\nPY
bash <<'EOF'\ngit push\nEOF
bash -s <<EOF\nrm -rf memory\nEOF
cat <<EOF > x.md\n$(git push)\nEOF
rm memory/junk.md
/bin/rm memory/junk.md
rm CLAUDE.md
rm .claude/rules/harness.md
unlink identity.md
rm -rf scripts
rm -rf .
rm -rf *
rm -rf mem*
rm "$X"
cd memory && rm x.md
rm -rf /
rm -rf --no-preserve-root /
rm -rf "$CLAUDE_PROJECT_DIR"/memory
pushd memory; rm x
rm -rf $PWD/memory
rm -rf ${PWD}/scripts
rm -rf $OLDPWD/memory
ls | xargs rm
find memory -name x.md -delete
find . -name '*.tmp' -exec rm {} +
find . -name '*.tmp' -ok rm {} ';'
trash memory/a.md
/usr/bin/trash -v memory
trash-put cos/loops.md
gio trash identity.md
ls memory | xargs trash
find memory -name '*.md' -exec trash {} +
xargs -I{} rm "$CLAUDE_PROJECT_DIR"/memory/{}
cd /usr && ls | xargs -I{} rm "$CLAUDE_PROJECT_DIR"/memory/{}
mv memory /tmp/x
mv memory/a.md ~/.Trash/
mv -f CLAUDE.md memory/a.md /tmp/
mv -- memory/a.md /tmp/
mv . /tmp/x
mv memory ../
mv memory/*.md /tmp/
mv -t /tmp memory/a.md
mv -ft /tmp memory/a.md
mv -t/tmp memory/a.md
mv --target-directory=/tmp memory/a.md
mv --target-directory /tmp memory/a.md
mv --target=/tmp memory/a.md
mv -S .bak memory/a.md /tmp/
mv memory "$X"
mv memory "$X"/old
mv memory "$(mktemp -d)"
mv memory ~nobody/
mv memory ~-/
cd memory && mv a.md "$X"
mv memory/a.md /tmp/ -S .bak
mv memory "$CLAUDE_PROJECT_DIR$X"
cd memory && mv a.md ../../
cd "$X" && mv a.md ../b.md
cd "$X" && mv a.md /tmp/
cd "$X" && mv "$CLAUDE_PROJECT_DIR"/memory old
mv "$f" /tmp/
mv "$f" "$f/../../x"
mv "$f" "$foo"
ls memory/*.md | xargs -I{} mv {} /tmp/
ls memory/*.md | xargs -J % mv % /tmp/
ls memory/*.md | xargs mv -t /tmp
echo /tmp | xargs mv memory
find memory -name '*.md' -exec mv {} /tmp/ ';'
find memory -name '*.md' -exec mv -t /tmp {} +
rsync -a --delete /tmp/e/ memory/
rsync -a --del /tmp/e/ memory
rsync -a --delete-after /tmp/e/ .
rsync -a /tmp/e/ memory/ --delete --exclude x
rsync -a -e ssh --delete host:e/ memory/
rsync -a host:e/ memory/ --delete -e ssh
rsync -a --delete /tmp/e/ "$X"
rsync -a --remove-source-files memory/ /tmp/b/
rsync -a --remove-source-files memory/ host:b/
mv memory/a.md /tmp/ 2>/dev/null
mv memory /tmp/x >/dev/null 2>&1
mv memory/a.md /tmp/ >> log 2>&1
mv memory/a.md /tmp/ >&2
mv memory/a.md /tmp/ 0<&3
ls memory/*.md | xargs -I{} mv {} /tmp/ 2>/dev/null
rsync -a --delete /tmp/e/ memory/ 2>&1 | tail -5
rsync -a --remove-source-files memory/ /tmp/b/ 2>&1
mv $(ls memory/*.md) /tmp/
mv `ls memory/*.md` /tmp/
mv $(find memory -name '*.md' -mtime +30) /tmp/old/
rsync -a --delete $(pwd)/x/ memory/
echo "$(git push $(cat r))"
echo "$(bash -c 'git push')"
bash -c 'x=$(git push)'
find memory \\( -name '*.md' -o -name '*.txt' \\) -exec mv {} /tmp/ \\;
find memory \\( -name '*.md' -o -name '*.txt' \\) -delete
find memory '(' -name '*.md' ')' -exec mv {} /tmp/ ";"
(find memory -exec mv {} /tmp/ \\;)
find memory -name '*.md' -exec cp {} /tmp/ \\; -exec rm {} \\;
find memory -name '*.md' -exec echo {} \\; -exec mv {} /tmp/ \\;
find memory -name '*.md' -exec sh -c 'mv "$1" /tmp/' _ {} \\;
find memory -exec echo {} ";" -exec mv {} /tmp/ ";"
find \\( -name a -o -name b \\) -delete
echo $(bash -c 'git push')
echo "`git push`"
rsync -a --delete /tmp/e/ memory/ --stderr all
find build -name x -exec ls {} \\; ; git push
for f in memory/*.md; do mv "$f" /tmp/; done
for f in a b; do mv "$f" /tmp/; done
for f in memory/*.md; do mv "$f" "${f/memory//tmp}"; done
for f in memory/*.md; do mv "$f" "${f%/*}/../../x"; done
D=memory; rm -rf "$D"
D=/tmp/x; D=$(pick); rm -rf "$D"
D=/tmp/x; mv memory "$D"
D=memory; [ -n "$1" ] && D=/tmp/x; rm -rf "$D"
D=/tmp/x; if [ -n "$1" ]; then D=memory; fi; rm -rf "$D"
D=/tmp/x; export D=memory; rm -rf "$D"
for f in /tmp/a*; do rm "$f"; done; ls memory/*.md | while read -r f; do rm "$f"; done
FILES="docs/a.md memory/b.md"; rm $FILES
echo "a \\`"; rm -rf memory; echo "`date`"
echo `git push \\\n  origin main`
echo \\\\`git push`
mv --target-directory "" memory/a.md
# don't touch main\ngit checkout -- .\n# that's it
# don't forget the tag\ngit push origin main
echo "don't" && echo "$(git push)" && echo 'x'
grep x <<< "$v"\ngit push
x=$(( 1 << 4 ))\ngit push
node -e 'console.log(1<<3)'\ngit push
git log --format='%h <<%an>>'\ngit push
cat <<-'EOF' > x\n\tbody\n\tEOF\ngit push
git -C scripts checkout setup.py
cd scripts && git checkout setup.py
git checkout '*.py'
git checkout main scripts/setup.py
git checkout main src/a.ts src/b.ts
cd "$CLAUDE_PROJECT_DIR" && git checkout tests/run.sh
git -C "$REPO" checkout tests/run.sh
cd scripts; cd -; git checkout tests/run.sh
(cd scripts) && git checkout tests/run.sh
cd ~/x && git checkout tests/run.sh
git restore --staged --worktree a.ts
git switch -f main
git stash clear
git checkout .
git merge feature
git -C repo pull
git pull --rebase origin main
git rebase main
git rebase --continue
git cherry-pick abc123
git revert HEAD
git am fix.patch
git filter-branch --tree-filter 'rm x' HEAD
git branch -D old
git branch -df old
git branch --delete --force old
git branch -f main HEAD~1
git branch -M new
git tag -d v1
git tag --delete v1
git tag -f v1
git tag -fa v1
git tag --force v1
git tag --del v1
git tag --forc v1
git branch --delete -f old
git branch --forc old
git branch --copy -f a b
git branch -C a b
git -c x=y merge feature
git --no-pager -c x=y branch -D a
git merge --abort
git switch -C main HEAD~2
git switch --force-create main
git checkout -B main HEAD~2
git checkout -B main
git update-ref -d refs/heads/x
git reflog expire --expire=now --all
CASES
while IFS= read -r c; do c=$(printf '%b' "$c")
  out=$(gb "$c") && [ -z "$out" ] && ok "passes: $(echo "$c" | head -1)" || bad "bash guard false alarm: $c"
done <<'CASES'
git status
git log --grep commit
git diff
git add -A
echo git commit
git show HEAD:commit.txt
git commit --dry-run
git push --dry-run
git clean -n
git clean -nf
git commit --help
git restore --staged a.ts
git rm --cached x
git checkout main
cd scripts && git checkout main
git checkout -b scripts
git switch -c feature
git branch
git branch -a
git branch feature
git branch -d merged
git branch --delete merged
git branch --show-current
git merge-base main HEAD
git merge --help
git pull --dry-run
git tag
git tag -l 'v*'
git tag -a v1 -m release
git branch -vv
git branch -avv
git branch --format='%(refname)'
git branch --contains abc
git branch --sort=-committerdate
git branch -dr origin/x
git branch -m a b
git branch -u origin/x
git tag -n
git tag -n5
git tag --list
git tag -l --sort=-creatordate
git cherry main
git checkout -b feature
git switch main
git reflog
echo "a; git commit later"
echo 'literal $(git push) text'
cat > notes.md <<EOF\ngit push origin main\nEOF
cat > memory/feedback_no-force.md <<'EOF'\nNever run `git push --force` or `rm -rf node_modules`.\nEOF
cat <<'END-NOTE' > x.md\nrm old entries\nEND-NOTE
python3 - <<'PY'\nprint("git commit; rm x")\nPY
echo hi > memory/user_note.md
sed -i '' 's/a/b/' scripts/memory-index.py
cp a.md b.md
grep -rn rm scripts/
python3 scripts/memory-index.py
npm test
# just a comment: git push later
echo hi # rm -rf everything
rm -rf /tmp/scratch
rm -rf /tmp/x*
rm -f build/out.o
rm -rf build/*
cd /usr/share && rm -rf *
find build -name '*.o' -delete
rm -rf examples
rm -rf ~/Downloads/x
rm -- -weird
rm -rf "$TMPDIR/x"
rm -rf scripts/__pycache__ .pytest_cache tests/__pycache__
trash /tmp/x.md
trash build/out.o
mv memory/a.md memory/b.md
mv memory/a.md memory/archive/
mv -t memory/archive memory/a.md
mv -ft memory/archive memory/a.md
mv memory/a.md "$CLAUDE_PROJECT_DIR"/memory/archive/
mv memory/a.md "memory/archive/$(date +%F).md"
mv memory/a.md .
cd memory && mv a.md archive/
cd memory && mv a.md ../
mv /tmp/new.md memory/
mv /tmp/a /tmp/b
mv build/out.o /tmp/
mv examples /tmp/
mv scripts/__pycache__ /tmp/
mv --help
cd "$X" && mv a b
for f in memory/*.md; do mv "$f" "$f.bak"; done
for f in memory/*.md; do mv "$f" "${f%.md}.txt"; done
ls memory/*.md | xargs -I{} mv {} {}.bak
ls memory/*.md | xargs -I{} mv {} memory/archive/
find memory -name '*.md' -exec mv {} memory/archive/ ';'
find memory -name '*.md' -exec mv {} {}.bak ';'
find build -name '*.o' -exec mv {} /tmp/ ';'
rsync -a memory/ /tmp/b/
rsync -a /tmp/e/ memory/
rsync -a --delete memory/ /tmp/b/
rsync -a --delete memory/ host:memory/
cd "$X" && rsync -a --delete a/ host:b/
cd "$X" && rsync -a --remove-source-files host:a/ /tmp/b/
rsync -an --delete /tmp/e/ memory/
rsync -a --dry-run --delete /tmp/e/ memory/
rsync -a --delay-updates /tmp/e/ memory/
rsync -a --delete /tmp/e/ docs/
rsync -a --remove-source-files memory/a.md memory/archive/
rsync -a --remove-source-files /tmp/e/ memory/
mv memory/a.md memory/archive/ 2>/dev/null
rsync -a --delete memory/ /tmp/b/ 2>&1 | tail -5
rsync -a --delete --list-only /tmp/e/ memory/
ls memory/*.md | xargs mv -t old
git checkout "$(git describe --tags --abbrev=0)"
git checkout $(git branch --show-current)
git checkout main 2>/dev/null
command -v trash || brew install trash
trash --help
rm --help
gio trash --list
for f in memory/*.md; do mv "$f" "${f/foo/bar}"; done
for f in memory/*.md; do mv "$f" "${f//_/-}"; done
find build \\( -name '*.o' -o -name '*.a' \\) -exec mv {} /tmp/ \\;
find memory -name '*.md' -exec grep x {} \\; -exec mv {} memory/archive/ \\;
find memory -name '*.md' -exec sh -c 'mv "$1" "${1%.md}.txt"' _ {} \\;
find build -name '*.o' -exec sh -c 'rm "$1"' _ {} \\;
find memory -name '*.md' -exec grep -l x {} + 2>/dev/null
CASES
if [ "$(uname)" = Darwin ]; then
  for c in 'rm -rf MEMORY' 'rm CLAUDE.MD' 'rm Memory/x.md' 'mv MEMORY /tmp/x'; do
    gb "$c" | grep -q '"ask"' && ok "asks (macOS ignores case): $c" || bad "case bypass: $c"; done
fi
out=$(echo '{"cwd":"/","tool_input":{"command":"mv /x/assist/*.txt /tmp/"}}' | CLAUDE_PROJECT_DIR=/x/assistant HARNESS_GUARD_STRICT=1 "$PY" "$SRC/.claude/hooks/guard-bash.py") && [ -z "$out" ] \
  && ok "passes: mv of files in a sibling folder whose name starts ours" || bad "sibling folder asks"
ln -s "$SRC/memory" "$SRC/.link-$$" && { gb "rm -rf .link-$$/not-there.md" | grep -q '"ask"' && ok "asks: rm through a symlink into memory/, leaf missing" || bad "symlink bypass"; rm "$SRC/.link-$$"; }
printf '{"tool_input":{"command":"git commit"' | HARNESS_GUARD_STRICT= "$PY" "$SRC/.claude/hooks/guard-bash.py" >/dev/null 2>&1 \
  && ok "bash guard: broken input → exit 0, Bash not blocked" || bad "bash guard broke on bad input"

echo "== protected files changed through Bash"
fresh
cp -R "$SRC/.claude/settings.json" "$T/.claude/"; echo "# p" > "$T/CLAUDE.md"; mkdir -p "$T/tmp"
wp() { echo "{\"hook_event_name\":\"$1\",\"tool_use_id\":\"$2\"}" | TMPDIR="$T/tmp" HARNESS_GUARD_STRICT=1 CLAUDE_PROJECT_DIR="$T" "$PY" "$T/.claude/hooks/watch-protected.py"; }
wp PreToolUse c1; echo x >> "$T/CLAUDE.md"; sed -i.bak 's/import/import /' "$T/scripts/setup.py" && rm "$T/scripts/setup.py.bak"
out=$(wp PostToolUse c1)
echo "$out" | "$PY" -c "import json,sys;d=json.load(sys.stdin);m=d['systemMessage'];c=d['hookSpecificOutput']['additionalContext'];assert '\`git diff -- CLAUDE.md scripts/setup.py\`' in m and 'git checkout' in c and 'let them decide' in c" 2>/dev/null \
  && ok "CLAUDE.md and a script changed in the shell → user notice + note to the model" || bad "watch: $out"
wp PreToolUse c1f; echo y >> "$T/CLAUDE.md"
out=$(wp PostToolUseFailure c1f); echo "$out" | "$PY" -c "import json,sys;d=json.load(sys.stdin);assert d['hookSpecificOutput']['hookEventName']=='PostToolUseFailure' and 'CLAUDE.md' in d['systemMessage']" 2>/dev/null \
  && ok "a failing command that changed CLAUDE.md → still reported (PostToolUseFailure)" || bad "failure not watched: $out"
mkdir -p "$T/.claude/rules"; echo r > "$T/.claude/rules/harness.md"; wp PreToolUse c1h; echo z >> "$T/.claude/rules/harness.md"
out=$(wp PostToolUse c1h); echo "$out" | grep -q "rules/harness.md" && ok "the harness rules changed in the shell → reported" || bad "harness rules not watched: $out"
[ -e "$T/.claude/settings.local.json" ] && bad "fixture: settings.local.json exists before the first setup.py"
wp PreToolUse c1s; "$PY" "$T/scripts/setup.py" >/dev/null
out=$(wp PostToolUse c1s) && [ -z "$out" ] && ok "first setup.py creates settings.local.json with the path only → silent" || bad "watch alarm on first setup: $out"
wp PreToolUse c2; echo note > "$T/memory/user_n.md"
"$PY" - "$T/.claude/settings.local.json" <<'PY'
import json,sys
d=json.load(open(sys.argv[1])); d["autoMemoryDirectory"]="/elsewhere"; d.setdefault("permissions",{})["allow"]=["Bash(npm test)"]
json.dump(d,open(sys.argv[1],"w"))
PY
mkdir -p "$T/scripts/__pycache__" "$T/scripts/node_modules/x" "$T/.claude/worktrees/w1"
echo b > "$T/scripts/__pycache__/x.pyc"; echo m > "$T/scripts/node_modules/x/i.js"; echo w > "$T/.claude/worktrees/w1/CLAUDE.md"
out=$(wp PostToolUse c2) && [ -z "$out" ] && ok "memory records, setup.py's path, 'don't ask again', caches, worktrees → silent" || bad "watch false alarm: $out"
wp PreToolUse c2b
"$PY" - "$T/.claude/settings.local.json" <<'PY'
import json,sys
d=json.load(open(sys.argv[1])); d["disableAllHooks"]=True; json.dump(d,open(sys.argv[1],"w"))
PY
wp PostToolUse c2b | grep -q "settings.local.json" && ok "settings.local.json: disableAllHooks → reported" || bad "local settings change missed"
rm "$T/.claude/settings.local.json"; wp PreToolUse c2c; echo '{"disableAllHooks":true}' > "$T/.claude/settings.local.json"
out=$(wp PostToolUse c2c); echo "$out" | "$PY" -c "import json,sys;d=json.load(sys.stdin);m=d['systemMessage'];assert '\`.claude/settings.local.json\` is not in git' in m and 'git diff' not in m and 'git status' not in m" 2>/dev/null \
  && ok "settings.local.json created with disableAllHooks → reported, no git advice for it" || bad "new local settings: $out"
rm "$T/.claude/settings.local.json"; "$PY" "$T/scripts/setup.py" >/dev/null
wp PreToolUse c2d; rm "$T/.claude/settings.local.json"
out=$(wp PostToolUse c2d) && [ -z "$out" ] && ok "settings.local.json with the path only deleted → silent" || bad "path-only delete: $out"
echo '{"hooks":{}}' > "$T/.claude/settings.local.json"; wp PreToolUse c2e; rm "$T/.claude/settings.local.json"
out=$(wp PostToolUse c2e); echo "$out" | "$PY" -c "import json,sys;d=json.load(sys.stdin);m=d['systemMessage'];c=d['hookSpecificOutput']['additionalContext'];assert 'was deleted' in m and 'check it' not in m" 2>/dev/null \
  && ok "settings.local.json with hooks deleted → reported as deleted, old content not kept" || bad "local settings delete: $out"
wp PreToolUse c2f; echo '{broken' > "$T/.claude/settings.local.json"
out=$(wp PostToolUse c2f); echo "$out" | grep -q "settings.local.json" && ok "settings.local.json created as broken JSON → reported" || bad "broken local settings: $out"
rm "$T/.claude/settings.local.json"; "$PY" "$T/scripts/setup.py" >/dev/null
wp PreToolUse c3; echo new > "$T/identity.md"; rm "$T/.claude/hooks/memory-reindex.py"
out=$(wp PostToolUse c3); echo "$out" | "$PY" -c "import json,sys;d=json.load(sys.stdin);m=d['systemMessage'];c=d['hookSpecificOutput']['additionalContext'];assert 'identity.md' in m and 'memory-reindex.py' in m" 2>/dev/null \
  && ok "a protected file created or deleted → reported" || bad "watch create/delete: $out"
wp PreToolUse c3n; mkdir -p "$T/.claude/skills/new"; echo s > "$T/.claude/skills/new/SKILL.md"
out=$(wp PostToolUse c3n); echo "$out" | "$PY" -c "import json,sys;d=json.load(sys.stdin);m=d['systemMessage'];c=d['hookSpecificOutput']['additionalContext'];assert '.claude/skills/new/SKILL.md' in m and '.claude/skills,' not in m and '\`git status\`' in m " 2>/dev/null \
  && ok "a new file in .claude/skills → git status in the notice, the folder itself not listed" || bad "new skill file: $out"
if [ -z "$ROOT_USER" ]; then
  mkdir -p "$T/.claude/skills/locked"; chmod 000 "$T/.claude/skills/locked"
  wp PreToolUse c3u; echo z >> "$T/CLAUDE.md"
  out=$(wp PostToolUse c3u); chmod 755 "$T/.claude/skills/locked"
  echo "$out" | grep -q "CLAUDE.md" && ! echo "$out" | grep -q "skills" && ok "an unreadable folder does not switch the watch off" || bad "unreadable: $out"
fi
[ -z "$(wp PostToolUse c-unknown)" ] && ok "PostToolUse without a matching PreToolUse → silent" || bad "watch without snapshot"
wp PreToolUse c4; wp PreToolUse c5; echo y >> "$T/CLAUDE.md"
[ -n "$(wp PostToolUse c4)" ] && [ -n "$(wp PostToolUse c5)" ] && ok "two calls at once: each compares its own snapshot" || bad "parallel calls"
[ -z "$(ls "$T"/tmp/claude-harness-*/ 2>/dev/null)" ] && ok "state files removed after each call" || bad "state left: $(ls "$T"/tmp/claude-harness-*/)"
d=$(ls -d "$T"/tmp/claude-harness-* | head -1); [ "$(stat -c %a "$d" 2>/dev/null || stat -f %Lp "$d")" = 700 ] \
  && ok "state directory is private (0700)" || bad "state dir mode"

echo "== MEMORY.md guard"
fresh
mg() { "$PY" -c 'import json,sys;print(json.dumps({"tool_name":sys.argv[1],"tool_input":json.loads(sys.argv[2])}))' "$1" "$2" \
  | HARNESS_GUARD_STRICT=1 CLAUDE_PROJECT_DIR="$T" "$PY" "$T/.claude/hooks/guard-memory-index.py"; }
M="$T/memory/MEMORY.md"
cur=$(cat "$M")
j() { "$PY" -c 'import json,sys;print(json.dumps(dict(zip(sys.argv[1::2],sys.argv[2::2]))))' "$@"; }
[ -z "$(mg Write "$(j file_path "$M" content "$cur
- [Billing](project_billing-migration.md) — appended")")" ] && ok "Write that only appends a pointer → allowed" || bad "pointer append asked"
mg Write "$(j file_path "$M" content "$cur
Alex is on call this week.")" | grep -q '"ask"' && ok "Write that adds prose → ask" || bad "prose not caught"
mg Edit "$(j file_path "$M" old_string "Memory dispatcher." new_string "Memory dispatcher. Notes: Alex on call.")" | grep -q '"ask"' \
  && ok "Edit of the header → ask" || bad "header edit not caught"
mg Edit "$(j file_path "$M" old_string "## Recent" new_string "## Recent
- [Billing](project_billing-migration.md) — inserted")" | grep -q '"ask"' && bad "pointer insert asked" || ok "Edit that inserts a pointer line → allowed"
mg Edit "$(j file_path "$M" old_string "## Recent" new_string "## Latest")" | grep -q '"ask"' && ok "Edit inside the generated block → ask" || bad "generated edit not caught"
line=$(grep -m1 "^- \[" "$M")
mg Edit "$(j file_path "$M" old_string "$line" new_string "- [Billing](project_billing-migration.md) — swapped")" | grep -q '"ask"' \
  && ok "Edit that swaps a line for another pointer → ask" || bad "swap not caught"
mg Edit "$(j file_path "$M" old_string "$line
" new_string "")" | grep -q '"ask"' && ok "Edit that deletes a line → ask" || bad "delete not caught"
[ -z "$(mg Edit "$(j file_path "$T/memory/user_x.md" old_string a new_string b)")" ] && ok "other files → guard silent" || bad "guard touched another file"
mg Edit "$(j file_path "$M" old_string "no such text" new_string x)" | grep -q '"ask"' && ok "edit the guard cannot check → ask" || bad "unchecked edit allowed"
mg Edit "$(j file_path "$M" old_string "# Memory" new_string "# Memory
- [Billing](project_billing-migration.md) — in the header")" | grep -q '"ask"' && ok "pointer inserted into the user's header → ask" || bad "header pointer allowed"
"$PY" - "$M" > "$T/me.json" <<'PY'
import json,sys
print(json.dumps({"file_path":sys.argv[1],"edits":[{"old_string":"## Recent","new_string":"## Recent\n- [B](project_billing-migration.md) — x"}]}))
PY
[ -z "$(mg MultiEdit "$(cat "$T/me.json")")" ] && ok "MultiEdit that inserts a pointer → allowed" || bad "MultiEdit pointer asked"
"$PY" - "$M" > "$T/me.json" <<'PY'
import json,sys
print(json.dumps({"file_path":sys.argv[1],"edits":[{"old_string":"## Recent","new_string":"## Recent\n- [B](project_billing-migration.md) — x"},{"old_string":"# Memory","new_string":"# Memory\nnote"}]}))
PY
mg MultiEdit "$(cat "$T/me.json")" | grep -q '"ask"' && ok "MultiEdit with prose in a later edit → ask" || bad "MultiEdit prose allowed"
mg Write "$(j file_path "$T/memory/memory.md" content "anything")" | grep -q '"ask"' && ok "memory.md in another case → still guarded" || bad "case bypass"
rm "$M"; mg Write "$(j file_path "$M" content "# Memory
notes")" | grep -q '"ask"' && ok "MEMORY.md does not exist yet: a Write with prose → ask" || bad "fresh MEMORY.md allowed"

echo "== settings"
"$PY" - "$SRC/.claude/settings.json" <<'PY' && ok "settings: allow, ask rules and both guards are wired" || bad "settings changed: ask rules or guards missing"
import json,sys
s=json.load(open(sys.argv[1])); ask=set(s["permissions"]["ask"])
need={"Edit(/CLAUDE.md)","Edit(/CLAUDE.local.md)","Edit(/identity.md)","Edit(/user-profile.md)","Edit(/.claude/**)","Edit(/scripts/**)",
      "Edit(**/scripts/memory-index.py)","Edit(**/scripts/session-start.py)"}  # allowed to run below: a look-alike elsewhere must not be written silently
# the two scripts run without a prompt: shared allow works once the folder is trusted (measured 20.12, interactive); not in claude -p
# accepted risk: the rule matches the command text, so a scripts/memory-index.py in another current folder (a nested clone) also runs unasked
assert s["permissions"]["allow"]==["Bash(python3 scripts/memory-index.py:*)","Bash(python3 scripts/session-start.py:*)"], s["permissions"].get("allow")
assert "Bash(rm:*)" not in ask, "rm is judged by guard-bash (paths), a prefix rule would ask for every rm"
assert need <= ask, need-ask
cmds=" ".join(h["command"] for g in s["hooks"]["PreToolUse"] for h in g["hooks"])
assert "guard-bash.py" in cmds and "guard-memory-index.py" in cmds and "watch-protected.py" in cmds
post=" ".join(h["command"] for g in s["hooks"]["PostToolUse"] if g["matcher"]=="Bash" for h in g["hooks"])
assert "watch-protected.py" in post
fail=" ".join(h["command"] for g in s["hooks"].get("PostToolUseFailure",[]) if g["matcher"]=="Bash" for h in g["hooks"])
assert "watch-protected.py" in fail
PY

echo; echo "$P/$((P+F))"
[ $F -eq 0 ]
