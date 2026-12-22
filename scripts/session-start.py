#!/usr/bin/env python3
"""session-start.py — SessionStart hook: what the assistant should know before the first message.

Prints, and Claude Code adds to the session context:
  0. a warning first, if auto-memory does not point at this repo's memory/ (setup.py never run,
     or the folder was moved) — otherwise Claude Code loads its memory index from ~/.claude/projects/…
     and a session never sees what this repo remembers;
     or setup.py ran after this Claude Code process started (cleared or compacted, not restarted);
     and if identity.md is still the empty template (onboarding not done);
  1. memory health — rebuilds the index (picks up writes the reindex hook never saw: Bash, pointers
     appended to MEMORY.md) and shows its status line, problems and warnings;
  2. open loops whose trigger date has come (cos/loops.md), plus rows that cannot be parsed.
Prints nothing about loops when none are due. Never fails the session: any error becomes a line of output.

  python3 scripts/session-start.py            plain text, to read by eye
  python3 scripts/session-start.py --hook     JSON, as the SessionStart hook runs it
  HARNESS_TODAY=2030-01-01 python3 ...        pretend it is another day (for tests)
"""
import datetime as dt, json, os, re, subprocess, sys, time

ROOT = os.environ.get("HARNESS_ROOT") or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOOPS = os.path.join(ROOT, "cos", "loops.md")
try:
    TODAY = dt.date.fromisoformat(os.environ.get("HARNESS_TODAY") or dt.date.today().isoformat())
except ValueError:
    TODAY = dt.date.today()
STATUS = re.compile(r"open|closed(?: (\d{4}-\d{2}-\d{2}))?")
SHOW_MAX = 7  # due loops
PROBLEMS_MAX = 6  # memory-index problem lines
BROKEN_MAX = 3  # unparsed loop rows
# Claude Code passes a hook's additionalContext whole up to 10,000 characters (measured, 2.1.353); past that the
# model sees only a ~2 KB preview. Counted in UTF-16 units, as JavaScript counts a string: an emoji outside the BMP
# is two — never fewer than characters, so the cap holds either way.
TEXT_MAX = 9000


def utf16(s):
    return len(s.encode("utf-16-le")) // 2
PENDING = os.path.join(ROOT, ".claude", ".restart-pending")  # setup.py touches it when it changes the memory path


RUNTIMES = {"node", "bun"}  # args are checked only for these: a shell or wrapper between Claude Code and the hook
# carries the hook command in its args, and the repo path may contain "claude"


def ps(pid, field):
    """→ one field of `ps` for a process, as text. LC_ALL=C: lstart in English, whatever the locale."""
    return subprocess.run(["ps", "-o", field + "=", "-p", str(pid)], capture_output=True, text=True, timeout=3,
                          env={**os.environ, "LC_ALL": "C"}).stdout.strip()


def claude_started():
    """→ when the Claude Code process running this hook started (epoch seconds, whole), or None if not found.
    Measured 19.12: the hook's parent chain holds the `claude` process — a fresh start and a --resume alike.
    Its executable path names claude (the native binary, the desktop app's copy); an npm install runs as `node`
    with claude in its arguments."""
    if os.environ.get("HARNESS_CLAUDE_STARTED"):  # tests
        return float(os.environ["HARNESS_CLAUDE_STARTED"])
    pid = os.getppid()
    for _ in range(6):
        comm = ps(pid, "comm")  # a full path on macOS, may hold spaces
        if not comm:
            return None
        name = os.path.basename(comm)
        if "claude" in comm.lower() or (name in RUNTIMES and "claude" in ps(pid, "args").lower()):
            return time.mktime(time.strptime(ps(pid, "lstart"), "%a %b %d %H:%M:%S %Y"))
        pid = int(ps(pid, "ppid") or 0)
        if pid <= 1:
            return None
    return None


def restart_pending(profile_empty):
    """→ warning lines when setup.py changed the memory path after this Claude Code process started.
    Claude Code reads the setting only when it starts, so such a process — after /clear or a compaction too — still
    loads memory from the old place, though the settings file is already right (memory_location() sees no problem).
    Compared by time, not cleared on start: a --resume is a new process, and two sessions may run at once.
    Process not found (no `ps`, another launcher) → no warning, as before the mark."""
    try:
        mark = os.path.getmtime(PENDING)
        started = claude_started()
    except (OSError, ValueError, subprocess.SubprocessError):
        return []
    if started is None or mark < started + 2:  # lstart has whole seconds and on Linux can be one second early: benefit of the doubt
        return []
    return ["## ⚠️ Restart pending", "- setup.py set the memory path after this Claude Code process started: this session does not load this repo's memory index until a restart; records I write still go to memory/.",
            "- Tell the user: memory connects in a new Claude Code session in this folder (in a terminal: /exit, then claude); /clear is not enough."
            + (" /onboard need not wait for it." if profile_empty else "")]


def memory_location():
    """→ warning lines when autoMemoryDirectory is missing or points elsewhere; [] when it is right."""
    want = os.path.realpath(os.path.join(ROOT, "memory"))
    fix = "Tell the user before anything else: until memory is connected, a session does not see what is remembered — `/onboard` connects it (setup.py; a restart at the end)."
    try:
        d = json.load(open(os.path.join(ROOT, ".claude", "settings.local.json"), encoding="utf-8"))
        if not isinstance(d, dict):
            raise ValueError("not a JSON object")
        got = d.get("autoMemoryDirectory")
    except FileNotFoundError:
        got = None
    except (OSError, ValueError) as e:  # JSONDecodeError is a ValueError
        return ["## ⚠️ Memory location unknown", f"- .claude/settings.local.json cannot be read ({e}).", f"- {fix}"]
    if not got:
        return ["## ⚠️ Memory is not connected", "- autoMemoryDirectory is not set: Claude Code loads its memory index from ~/.claude/projects/…, not from this repo's memory/.", f"- {fix}"]
    if os.path.realpath(os.path.expanduser(got)) != want:
        return ["## ⚠️ Memory points elsewhere", f"- autoMemoryDirectory is {got}, this repo's memory is {want} (folder moved or copied?).", f"- {fix}"]
    return []


TEMPLATE_MARK = "<!-- template: not filled yet"  # /onboard removes it from identity.md


def profile_state():
    """→ warning lines while identity.md is missing or still the template; [] once onboarding filled it.
    Goes by the marker, not by which sections are filled: every section but the name is optional."""
    p = os.path.join(ROOT, "identity.md")
    try:
        filled = TEMPLATE_MARK not in open(p, encoding="utf-8", errors="replace").read()  # any encoding: never lose the start
    except OSError:
        filled = False
    if filled:
        return []
    return ["## ⚠️ Profile not filled", "- identity.md is still the template: I don't know who you are or who I am yet.",
            "- Tell the user before anything else: run `/onboard` to set up the assistant (a few minutes)."]


def memory_health():
    r = subprocess.run([sys.executable, os.path.join(ROOT, "scripts", "memory-index.py")],
                       capture_output=True, text=True, env={**os.environ, "HARNESS_ROOT": ROOT})
    lines = (r.stdout + r.stderr).splitlines()
    if not lines or not lines[0].startswith("memory-index:"):  # crashed before its status line
        return [f"- memory-index: 🔴 failed (exit {r.returncode}) — " + (lines[-1].strip() if lines else "no output")]
    out = ["- " + lines[0]]
    # errors before warnings, so a pile of archive warnings never pushes an error out of view
    probs = [l for l in lines[1:] if "❌" in l] + [l for l in lines[1:] if "⚠️" in l]
    out += ["  " + l.strip() for l in probs[:PROBLEMS_MAX]]
    if len(probs) > PROBLEMS_MAX:
        out.append(f"  … {len(probs) - PROBLEMS_MAX} more — run `python3 scripts/memory-index.py --check`")
    return out


def due_loops():
    """→ (due loops, open count, broken rows) or None when there is no loops file."""
    try:
        rows = [l.strip() for l in open(LOOPS, encoding="utf-8") if l.lstrip().startswith("|")]
    except OSError:
        return None
    due, n_open, broken = [], 0, []
    for l in rows:
        c = [x.strip() for x in l.strip("|").split("|")]
        if c[0].lower() == "slug" or not c[0].strip("-: "):  # a table header or separator, any table
            continue
        if len(c) != 6:
            broken.append(f"loop row not parsed ({len(c)} columns instead of 6; no `|` inside text): {l[:80]}")
            continue
        slug, kind, what, trig, status = c[:5]
        m = STATUS.fullmatch(status.lower())
        if not m:
            broken.append(f"loop `{slug}`: status '{status}' — expected open or closed YYYY-MM-DD")
            continue
        if m.group() != "open":
            continue
        n_open += 1
        try:
            d = dt.date.fromisoformat(trig)
        except ValueError:
            broken.append(f"loop `{slug}` has no trigger date")
            continue
        if d <= TODAY:
            due.append((d, f"- [{kind}] {what} (trigger {d.isoformat()}, `{slug}`)"))
    return [x for _, x in sorted(due)], n_open, broken


def main():
    location = memory_location()
    profile = profile_state()
    pending = [] if location or "--hook" not in sys.argv else restart_pending(bool(profile))  # a plain run is not the session
    where = location or pending
    out = [f"# Session start · {TODAY.isoformat()}", ""] + (where + [""] if where else []) + (profile + [""] if profile else []) \
        + ["## Memory"] + memory_health()
    got = due_loops()
    if got is None:
        out += ["", "_No cos/loops.md — loops are off._"]
    else:
        due, n_open, broken = got
        if due or broken:
            out += ["", f"## Due loops ({len(due)} due of {n_open} open)"]
            out += due[:SHOW_MAX] + ([f"- … {len(due) - SHOW_MAX} more — see `cos/loops.md`"] if len(due) > SHOW_MAX else [])
            out += [f"- ⚠️ {b}" for b in broken[:BROKEN_MAX]]
            out += [f"- ⚠️ … {len(broken) - BROKEN_MAX} more unparsed rows — see `cos/loops.md`"] if len(broken) > BROKEN_MAX else []
    text = "\n".join(out)
    if "--hook" not in sys.argv:
        print(text)
        return 0
    if utf16(text) > TEXT_MAX:  # setup and memory come first, so the cut falls on loops
        note = "\n\n… cut to fit the hook limit — the full report: `python3 scripts/session-start.py`"
        kept, size = [], utf16(note)
        for line in text.split("\n"):  # whole lines only
            size += utf16(line) + 1
            if size > TEXT_MAX:
                break
            kept.append(line)
        text = "\n".join(kept) + note
    # As a hook: the text goes to the model as context. A setup warning also goes straight to the user
    # (systemMessage): a live run showed the model may answer the question and never mention it.
    res = {"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": text}}
    notes = []  # both, setup first: /onboard connects memory, then fills the profile
    if pending:  # setup is done, only the restart is missing
        notes.append("⚠️ Restart pending: memory connects only in a new Claude Code session in this folder (/clear is not enough)"
                     + ("; profile not filled — run /onboard." if profile else "."))
    elif where:  # /onboard connects memory first, then fills the profile: one command for the user
        notes.append("⚠️ " + where[0].lstrip("# ⚠️") + (", profile not filled" if profile else "") + " — run /onboard.")
    elif profile:
        notes.append("⚠️ Profile not filled — run /onboard.")
    if notes:
        res["systemMessage"] = " ".join(notes)
    print(json.dumps(res, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as e:  # the hook must never block a session
        print(f"session-start: failed — {type(e).__name__}: {e}")
        sys.exit(0)
