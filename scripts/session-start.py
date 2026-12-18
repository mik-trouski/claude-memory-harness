#!/usr/bin/env python3
"""session-start.py — SessionStart hook: what the assistant should know before the first message.

Prints, and Claude Code adds to the session context:
  0. a warning first, if auto-memory does not point at this repo's memory/ (setup.py never run,
     or the folder was moved) — otherwise memories silently go to ~/.claude/projects/…;
     and if identity.md is still the empty template (onboarding not done);
  1. memory health — rebuilds the index (picks up writes the reindex hook never saw: Bash, pointers
     appended to MEMORY.md) and shows its status line, problems and warnings;
  2. open loops whose trigger date has come (cos/loops.md), plus rows that cannot be parsed.
Prints nothing about loops when none are due. Never fails the session: any error becomes a line of output.

  python3 scripts/session-start.py            plain text, to read by eye
  python3 scripts/session-start.py --hook     JSON, as the SessionStart hook runs it
  HARNESS_TODAY=2030-01-01 python3 ...        pretend it is another day (for tests)
"""
import datetime as dt, json, os, re, subprocess, sys

ROOT = os.environ.get("HARNESS_ROOT") or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOOPS = os.path.join(ROOT, "cos", "loops.md")
try:
    TODAY = dt.date.fromisoformat(os.environ.get("HARNESS_TODAY") or dt.date.today().isoformat())
except ValueError:
    TODAY = dt.date.today()
STATUS = re.compile(r"open|closed(?: (\d{4}-\d{2}-\d{2}))?")
SHOW_MAX = 7  # due loops
PROBLEMS_MAX = 6  # memory-index problem lines


def memory_location():
    """→ warning lines when autoMemoryDirectory is missing or points elsewhere; [] when it is right."""
    want = os.path.realpath(os.path.join(ROOT, "memory"))
    fix = "Tell the user before anything else: memories will not reach this repo until they run `python3 scripts/setup.py` and restart Claude Code."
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
        return ["## ⚠️ Memory is not connected", "- autoMemoryDirectory is not set: memories go to ~/.claude/projects/…, outside this repo.", f"- {fix}"]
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
    where, profile = memory_location(), profile_state()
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
            out += [f"- ⚠️ {b}" for b in broken]
    text = "\n".join(out)
    if "--hook" not in sys.argv:
        print(text)
        return 0
    # As a hook: the text goes to the model as context. A setup warning also goes straight to the user
    # (systemMessage): a live run showed the model may answer the question and never mention it.
    res = {"hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext": text}}
    notes = []  # both, setup first: onboarding needs connected memory
    if where:
        notes.append("⚠️ " + where[0].lstrip("# ⚠️") + " — run: python3 scripts/setup.py, then restart Claude Code.")
    if profile:
        notes.append("⚠️ Profile not filled — run /onboard" + (" after that." if where else "."))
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
