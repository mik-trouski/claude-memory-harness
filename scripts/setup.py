#!/usr/bin/env python3
"""setup.py — point Claude Code's built-in auto-memory at this repo's memory/ folder.

Claude Code accepts only an absolute path in `autoMemoryDirectory`, and that path differs on every
machine, so it goes into .claude/settings.local.json (not committed), not into settings.json.
Without it Claude Code loads its memory index from ~/.claude/projects/<slug>/memory/, so a session
never sees what this repo's memory/ holds. Safe to run again: other keys in settings.local.json are kept. A changed path also touches .claude/.restart-pending:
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
os.makedirs(os.path.dirname(LOCAL), exist_ok=True)
if not isinstance(old, str) or not old or os.path.realpath(os.path.expanduser(old)) != os.path.realpath(mem):
    # a Claude Code already running here keeps the old path until it restarts: the start hook compares this mark with its start;
    # touched before the settings change, so a crash in between never leaves a changed path without it
    open(os.path.join(ROOT, ".claude", ".restart-pending"), "w").close()
with open(LOCAL, "w", encoding="utf-8") as f:
    json.dump(d, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f"setup: autoMemoryDirectory = {mem}" + ("" if old in (None, mem) else f" (was {old})"))
print("setup: Claude Code sessions started from now on use it; one already running needs a restart (/clear is not enough)")
