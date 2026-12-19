#!/usr/bin/env python3
"""setup.py — point Claude Code's built-in auto-memory at this repo's memory/ folder.

Claude Code accepts only an absolute path in `autoMemoryDirectory`, and that path differs on every
machine, so it goes into .claude/settings.local.json (not committed), not into settings.json.
Without it the model writes memories to ~/.claude/projects/<slug>/memory/, where the index hook
never sees them. Also allows the template's own two scripts. Safe to run again: other keys in settings.local.json are kept, nothing is added twice. A changed path also touches .claude/.restart-pending:
the start hook warns in any Claude Code process that started before it.

  python3 scripts/setup.py
"""
import json, os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOCAL = os.path.join(ROOT, ".claude", "settings.local.json")
mem = os.path.join(ROOT, "memory")

try:
    d = json.load(open(LOCAL, encoding="utf-8")) if os.path.exists(LOCAL) else {}
except json.JSONDecodeError as e:
    sys.exit(f"setup: {LOCAL} is not valid JSON ({e}) — fix it first, nothing changed")
if not isinstance(d, dict):
    sys.exit(f"setup: {LOCAL} is not a JSON object — fix it first, nothing changed")
old = d.get("autoMemoryDirectory")
d["autoMemoryDirectory"] = mem
# The template's own scripts run without a permission prompt: memory-index.py rebuilds the generated index,
# session-start.py reports and rebuilds it through memory-index.py — neither touches records or settings. An allow rule in the shared settings.json was not applied (measured 20.12, claude -p);
# the same rule in settings.local.json was.
perms = d.setdefault("permissions", {})
allow = perms.setdefault("allow", []) if isinstance(perms, dict) else None
if not isinstance(allow, list):
    print("setup: permissions.allow in settings.local.json is not a list — the template's scripts will still ask for permission")
else:
    for rule in ("Bash(python3 scripts/memory-index.py:*)", "Bash(python3 scripts/session-start.py:*)"):
        if rule not in allow:
            allow.append(rule)
os.makedirs(os.path.dirname(LOCAL), exist_ok=True)
if not isinstance(old, str) or not old or os.path.realpath(os.path.expanduser(old)) != os.path.realpath(mem):
    # a Claude Code already running here keeps the old path until it restarts: the start hook compares this mark with its start;
    # touched before the settings change, so a crash in between never leaves a changed path without it
    open(os.path.join(ROOT, ".claude", ".restart-pending"), "w").close()
with open(LOCAL, "w", encoding="utf-8") as f:
    json.dump(d, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f"setup: autoMemoryDirectory = {mem}" + ("" if old in (None, mem) else f" (was {old})"))
print("setup: restart Claude Code in this folder for it to take effect")
