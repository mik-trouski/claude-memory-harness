#!/usr/bin/env python3
"""PostToolUse hook: after a Write/Edit inside memory/, rebuild MEMORY.md and the hubs.

Also runs when the model edits MEMORY.md itself: Claude Code's built-in auto-memory appends a pointer
line there after saving a record, and the rebuild absorbs it — otherwise the index goes stale.
Silent on success, except a hint when the written file has a wiki link that looks like a typo of an
existing record's name (passed as additional context; the session stays green). When the index cannot be built — the written file is broken, the index is over
the ceiling, or memory-index crashed — it exits with code 2 and the reason goes back to the model.
Writes made through Bash are invisible here; session-start.py rebuilds at the next start.
"""
import json, os, subprocess, sys

root = os.environ.get("CLAUDE_PROJECT_DIR") or os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
mem = os.path.realpath(os.path.join(root, "memory"))
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
path = (data.get("tool_input") or {}).get("file_path") or ""
p = os.path.realpath(path) if path else ""
if not (p.startswith(mem + os.sep) and p.endswith(".md")):
    sys.exit(0)
rel = os.path.relpath(p, mem)
# No list of generated files here (it would be a second copy of the types in memory-index.py):
# a model edit of a hub-*.md also rebuilds, and the rebuild restores the hub.
r = subprocess.run([sys.executable, os.path.join(root, "scripts", "memory-index.py"), "--hint-for", rel],
                   capture_output=True, text=True, env={**os.environ, "HARNESS_ROOT": root})
out = r.stdout.splitlines() + r.stderr.splitlines()
# Only problems the model can fix in the file it just wrote — matched exactly, not by substring
# (user_x.md must not be blamed for user_x2.md). MEMORY.md problems belong to whoever edited it.
mine = [l for l in out if l.strip().startswith(f"❌ {rel}:") or (rel != "MEMORY.md" and l.strip().startswith(f"❌ {os.path.splitext(rel)[0]}:"))]
if rel == "MEMORY.md":
    mine = [l for l in out if l.strip().startswith("❌ MEMORY.md")]
# Index frozen (rules.toml unreadable): whatever was written stays out of the index — the model must know.
if any(l.strip().startswith("❌ MEMORY.md: not rebuilt") for l in out):
    mine += [l for l in out if l.strip().startswith(("❌ MEMORY.md: not rebuilt", "❌ rules.toml")) and l not in mine]
# exit 3 from the crash handler, or no status line at all (died before it could print one: SyntaxError, import)
crash = r.returncode not in (0, 1, 2) or not out or not out[0].startswith("memory-index:")
# Hints for the written file (a likely typo in a wiki link): told to the model, not an error.
hints = [l.strip().lstrip("⚠️ ").strip() for l in out if l.strip().startswith(f"⚠️  {rel}: wiki link")]
if r.returncode == 2 or mine or crash:
    why = (mine or [l for l in out if "❌" in l] or out[-5:]) + [f"  hint: {h}" for h in hints]
    print("memory-index: after writing " + rel + " —\n" + "\n".join(why[:10]), file=sys.stderr)
    sys.exit(2)
if hints:  # exit 0 + additionalContext: the model sees it (measured), the session stays green
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PostToolUse",
                                             "additionalContext": "memory-index: " + " · ".join(hints)}}))
sys.exit(0)
