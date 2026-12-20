#!/usr/bin/env python3
"""Pre- and PostToolUse hook (Bash): tells the user and the model when a Bash command changed the assistant's
own rules or guards.

The permission rules in settings.json ask before the Edit and Write tools touch these files, but a shell
command can write them in endless ways (`sed -i`, `>`, heredocs, `cd x && …`, `python3 -c`). Guessing that
from the command text never ends, so this hook checks the result instead:
  PreToolUse                      — fingerprint the protected files, keyed by the tool call id;
  PostToolUse, PostToolUseFailure — fingerprint again (a failing command can still have written); on a change
                                    the user sees a notice (systemMessage) and the model is told to report it
                                    and offer to restore (additionalContext). Both measured.
It detects, it does not prevent: a file git tracks comes back with `git checkout -- <file>`; one git does not
track (settings.local.json, CLAUDE.local.md, a new file, the user's own files) is the user's call — the model
shows it and does not delete or rewrite it. A command left running in the background can write after the
check — that is not seen.

Watched: CLAUDE.md, CLAUDE.local.md, identity.md, user-profile.md; in .claude/ the settings
and the folders that hold behaviour (hooks, skills, agents, commands, rules, output-styles) — not Claude Code's
own runtime files there; scripts/ (without __pycache__, node_modules, virtualenvs). settings.local.json is
compared without autoMemoryDirectory (setup.py writes it) and permissions.allow (Claude Code adds to it when
the user clicks "don't ask again"; ask rules win over allow anyway); a missing one counts as empty. Files are
compared by size, mtime and inode — cheap enough for every Bash call. Never fails the command;
HARNESS_GUARD_STRICT=1 re-raises (tests).
"""
import hashlib, json, os, sys, tempfile, time

ROOT = os.environ.get("CLAUDE_PROJECT_DIR") or os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FILES = ["CLAUDE.md", "CLAUDE.local.md", "identity.md", "user-profile.md", ".claude/settings.json"]
LOCAL_SETTINGS = ".claude/settings.local.json"
DIRS = [".claude/hooks", ".claude/skills", ".claude/agents", ".claude/commands", ".claude/rules", ".claude/output-styles", "scripts"]
SKIP_DIRS = {"__pycache__", "node_modules", ".venv", "venv", ".git"}
UID = os.getuid() if hasattr(os, "getuid") else 0
STATE = os.path.join(tempfile.gettempdir(),
                     f"claude-harness-{UID}-" + hashlib.sha1(os.path.realpath(ROOT).encode()).hexdigest()[:12])


def stat_mark(p):
    try:
        st = os.lstat(p)  # lstat: a file swapped for a symlink is a change
        return f"{st.st_size}:{st.st_mtime_ns}:{st.st_ino}:{st.st_mode}"
    except OSError:
        return "unreadable"


def local_settings_mark(p):
    """The meaning of settings.local.json, minus what setup.py and "don't ask again" write. No file means no
    settings: the first setup.py, which creates the file with the path only, changes nothing."""
    if not os.path.lexists(p):
        return hashlib.sha1(json.dumps({}).encode()).hexdigest()
    try:
        raw = open(p, "rb").read()
    except OSError:
        return "unreadable"
    try:
        d = json.loads(raw)
    except ValueError:
        return "invalid:" + hashlib.sha1(raw).hexdigest()
    if isinstance(d, dict):
        d.pop("autoMemoryDirectory", None)
        if isinstance(d.get("permissions"), dict):
            d["permissions"].pop("allow", None)
            if not d["permissions"]:
                d.pop("permissions")
    return hashlib.sha1(json.dumps(d, sort_keys=True).encode()).hexdigest()


def fingerprints():
    out = {}
    for rel in FILES:
        p = os.path.join(ROOT, rel)
        if os.path.lexists(p):
            out[rel] = stat_mark(p)
    out[LOCAL_SETTINGS] = local_settings_mark(os.path.join(ROOT, LOCAL_SETTINGS))
    for d in DIRS:
        top = os.path.join(ROOT, d)
        if not os.path.lexists(top):
            continue  # a folder that is not there holds nothing; files created in it show up by themselves
        if not os.path.isdir(top) or os.path.islink(top):
            out[d] = stat_mark(top)  # the folder itself replaced or turned into a link
        for dp, dns, fns in os.walk(top, onerror=lambda e: out.__setitem__(d, "unreadable")):
            dns[:] = [x for x in dns if x not in SKIP_DIRS]
            for fn in fns:
                if fn.endswith(".pyc"):
                    continue
                p = os.path.join(dp, fn)
                out[os.path.relpath(p, ROOT).replace(os.sep, "/")] = stat_mark(p)
    return out


def state_dir():
    """Private per user: a directory another user created first is not trusted."""
    try:
        os.mkdir(STATE, 0o700)
    except FileExistsError:
        pass
    st = os.lstat(STATE)
    if hasattr(os, "getuid") and (st.st_uid != UID or os.path.islink(STATE)):
        return None
    return STATE


def state_file(d, call_id):
    return os.path.join(d, "".join(c for c in call_id if c.isalnum() or c in "-_")[:80] + ".json")


def main():
    try:
        data = json.load(sys.stdin)
    except ValueError:
        return 0
    if not isinstance(data, dict):
        return 0
    event = data.get("hook_event_name")
    call_id = str(data.get("tool_use_id") or data.get("session_id") or "")
    d = state_dir()
    if not call_id or not d:
        return 0
    path = state_file(d, call_id)
    if event == "PreToolUse":
        for old in os.listdir(d):  # calls whose Post never came (interrupted) — after a day
            p = os.path.join(d, old)
            if time.time() - os.path.getmtime(p) > 86400:
                os.remove(p)
        snap = json.dumps(fingerprints())  # computed first: a crash never leaves a half-written state file
        tmp = path + ".tmp"
        with open(tmp, "w") as f:
            f.write(snap)
        os.replace(tmp, path)
        return 0
    if event not in ("PostToolUse", "PostToolUseFailure") or not os.path.exists(path):
        return 0
    with open(path) as f:
        before = json.load(f)
    os.remove(path)
    after = fingerprints()
    changed = sorted(k for k in set(before) | set(after) if before.get(k) != after.get(k))
    if not changed:
        return 0
    names = ", ".join(changed[:6]) + (f" and {len(changed) - 6} more" if len(changed) > 6 else "")
    review = []
    others = [c for c in changed[:6] if c != LOCAL_SETTINGS]
    if others:  # git status lists new files too; git diff shows nothing for them
        review.append(f"`git status` and `git diff -- {' '.join(others)}`")
    local_gone = not os.path.lexists(os.path.join(ROOT, LOCAL_SETTINGS))
    if LOCAL_SETTINGS in changed:  # in both snapshots always (no file = empty), so its fate is read from the disk
        review.append(f"`{LOCAL_SETTINGS}` " + ("was deleted — its old content is not kept" if local_gone
                                                else "is not in git — check it"))
    print(json.dumps({
        "systemMessage": f"⚠️ A shell command changed the assistant's rules or guards: {names}. "
                         f"Review: {'; '.join(review)}",
        "hookSpecificOutput": {"hookEventName": event, "additionalContext":
            f"That Bash command changed protected files: {names}. They set this assistant's rules and guards and "
            "change only with the user's explicit yes. Tell the user what changed and why; if they did not ask for "
            "it, offer to restore. `git status` and `ls -la` show each file's state. A file git tracks comes back "
            "with `git checkout -- <file>`, which also drops the user's own uncommitted edits in it — say so first. "
            f"A file git does not track (`{LOCAL_SETTINGS}`, `CLAUDE.local.md`, a new file, the user's own files) "
            "cannot be restored from git: do not delete or rewrite it on your own — show the user what you see and "
            "let them decide."},
    }))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        if os.environ.get("HARNESS_GUARD_STRICT"):
            raise
        sys.exit(0)
