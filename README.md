# claude-memory-harness

[![tests](https://github.com/mik-trouski/claude-memory-harness/actions/workflows/tests.yml/badge.svg)](https://github.com/mik-trouski/claude-memory-harness/actions/workflows/tests.yml)
[![Python 3.9+](https://img.shields.io/badge/python-3.9%2B-blue)](#quick-start)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

A Claude Code template that gives your assistant a long-term memory: who you are, how you like to work, and what it promised to do.

Under the hood it's a harness that extends Claude Code's built-in auto-memory: typed records with a generated index, plus hooks that enforce the rules prose alone can't guarantee.

Claude Code already remembers a little: `CLAUDE.md` holds your rules, and its built-in auto-memory adds one index line per note. That works for dozens of notes. An assistant you keep for months collects hundreds — corrections, decisions, what it promised — and the index outgrows what Claude Code loads: on the author's own memory of 566 notes, only about 120–150 stayed in view. A rule written in prose still gets skipped now and then. This template is for people who want one assistant across work and life, not a memory for a single codebase.

**[300+ tests](tests/run.sh)** on Python 3.9 and 3.14, macOS and Linux · standard library only — no Obsidian, MCP, vector database or external service · [three architecture decisions](docs/adr/), each with the options it rejected · Claude Code limits measured, not assumed (Claude Code 2.1.353)

## Quick start

**Requirements:** Claude Code (tested on 2.1.353), Python 3.9+, macOS or Linux — Windows is untested.

1. **Make your copy** — "Use this template" on GitHub → **Private** (your profile and notes will live in it), then clone it. (A zip download works too, but without git there is no history to restore a note from, and you update by hand.)
2. **Know what will run.** Trusting the folder lets four hooks and a start script run — Python, standard library only, no network. They write only inside this folder, plus file fingerprints in your temp folder. [What each one does](#what-runs-on-your-machine) — worth a look before you say yes.
3. **Start and onboard:**
   ```bash
   cd <your-repo>
   claude
   ```
   then `/onboard` — it connects memory, asks up to eight short questions, writes your profile (`identity.md`, `user-profile.md`), and ends by asking you to restart Claude Code once (`/clear` is not enough).
4. **See it remember.** In the new session, tell it something worth keeping — "in a summary, put the decision first", or "remind me on Friday to renew the domain". A note appears in `memory/`, or a row in `cos/loops.md`. A reminder comes up when you start a session on or after that day — it is not a notification. For a preference it may also offer a line for your rules in `CLAUDE.md` — yes or no, the note stays. Start one more session and ask "how do I like my summaries?" — it answers from the note.

**Session 1** — you say it once:

![Session 1. The user: "When you write me a summary, put the decision first, then the reasons." Claude Code: "Wrote 1 memory". The assistant: "Got it: decision first, then the reasons. I saved this to memory."](docs/images/session-1-told.png)

**Session 2** — a new one, and it knows ("short with no filler" comes from the profile):

![Session 2. The user: "How do I like my summaries?" The assistant: "Decision first, then the reasons. And, as with all my answers, short with no filler."](docs/images/session-2-remembers.png)

**What to expect**
- The first start warns that memory is not connected and the profile is empty — that is what `/onboard` fixes.
- Until the restart, Claude Code asks before each memory note is written: it doesn't treat the memory folder as its own yet. After the restart it stops asking.
- Writing your profile and rules always asks first, even in auto mode — so do commits, and deleting the assistant's files or moving them out of the folder. That's the guards, by design.
- If a prompt offers "don't ask again" for `python3` commands, decline: it would also let any `python3 -c "…"` run unasked, and the guards don't read inside it.

*Shortcut from a terminal:* run `python3 scripts/setup.py` before the first `claude` — then no restart is needed.

## Using it

To see what this looks like after six weeks, browse [examples/alex](examples/alex/) — a fictional user with four areas of life and about twenty notes, each labelled with what it shows.

- **It notes things as you work.** You don't say "remember this": a correction or preference, a decision, a fact about you, where something lives — each becomes a note in `memory/`, and the index rebuilds itself. In a note, your words stay apart from the assistant's reading of them, so you can tell which is which.
- **It keeps its promises.** "I'll check that on Friday", "remind me" — each becomes a loop in `cos/loops.md` (cos — chief of staff) with a date; due loops come up at the start of the next session, and a loop closes with evidence, not silently.
- **`/session-save` sums a session up.** Run it after a session worth keeping: it catches notes missed along the way, records open loops, and writes a short episode the assistant can find later.
- **Your rules go in `CLAUDE.md`.** A rule for every session is a line under "My rules" — write it yourself, or tell the assistant and it proposes the line, linked to the note that keeps your reason. Your rules win over the harness's — except that they can't switch off a guard.
- **It asks before changing who it is.** Edits to `identity.md` and `user-profile.md` come as a proposed diff; nothing changes without your yes.

## Compared to Claude Code's built-in memory

| | Built-in auto-memory | This template |
|---|---|---|
| Where notes live | `~/.claude/projects/…`, outside your repo | `memory/` in your repo — versioned, moves with it |
| Index | one line per note, appended by the model | generated; the notes that matter every session, the rest in per-type lists (hubs) |
| When it grows | lines past the first 200 (or 25 KB) don't load; Claude is told to shorten the index | a ceiling the generator enforces: it warns at 12 KB and refuses past 24 KB, so you notice before notes drop out of view |
| Checks | index size | format, links and index, after every write with the edit tools |
| Rules | prose in `CLAUDE.md` | prose, plus hooks for what must not slip |
| Promises | — | loops with dates, raised at session start |
| Setup | none | Python 3.9+, `/onboard`, one restart |

On the author's 566 notes the built-in index hit the 25 KB limit, and which notes dropped out depended on where their lines sat. This template's generator decides by note type instead: for the same notes it builds a 25-line index that describes 95 of them directly. The other 471 are not in context — they're listed in per-type hubs, which the assistant reads or searches when a task needs them.

**When the built-in memory is enough:** one project, a few dozen notes, nothing to follow up later. It needs no setup, and this template would only add moving parts.

**What the template costs:** the setup again on every machine, four hooks and a start script worth understanding before you trust them, and an opinionated memory layout — types, statuses and a format the generator checks.

## How it works

### What loads, and when

Four tiers, all on Claude Code's own mechanisms, no custom loader ([ADR-0001](docs/adr/0001-what-loads-into-context.md)):
- *every session:* `CLAUDE.md`, `.claude/rules/harness.md`, `identity.md`;
- *the index:* `memory/MEMORY.md`, generated — the notes that matter every session;
- *today's facts:* the start hook's report — memory status, due loops;
- *on demand:* hubs, every note, `user-profile.md`.

### Prose or code

A rule gets a hook when a slip would be irreversible, silent, or take a decision that is yours; judgment stays prose ([ADR-0002](docs/adr/0002-rules-enforced-by-code.md)). Hooks *prevent*, *generate*, *report* or *detect* — [each one is listed below](#what-runs-on-your-machine). The guards ask rather than block: the call stays yours ([ADR-0003](docs/adr/0003-ask-before-publishing-or-discarding.md)).

### What's yours, what's the harness

```
CLAUDE.md          yours     your rules, under "My rules"
identity.md        yours     who the assistant is, who you are, the language
user-profile.md    yours     your areas, how to work with you, goals
memory/            yours     notes; MEMORY.md and hub-*.md are generated
cos/loops.md       yours     promises, waits, reminders
.claude/           harness   rules, hooks, skills, settings
                             (yours: your own skills, and settings.local.json —
                             per machine, not in git)
scripts/           harness   index generator, start report, setup
tests/             harness   run.sh
docs/              template  architecture decisions, how to update
.github/           template  its CI; does nothing in your copy
examples/          template  a filled-in example; /onboard offers to delete it
```
The harness is in English; your profile, notes and rules are in your language — `/onboard` asks which.

### What runs on your machine

- `session-start.py` (*report*) — at every start, rebuilds the memory index and tells the assistant whether memory is connected, whether your profile is filled in, and which loops are due.
- `guard-bash.py` (*prevent*) — before a shell command, asks you first if it commits, rewrites or publishes git history, discards changes, or deletes the assistant's files or moves them out of the folder.
- `watch-protected.py` (*detect*) — after a shell command, tells you if it changed the assistant's rules or guards.
- `guard-memory-index.py` (*prevent*) — asks you before anything but a pointer line goes into the memory index.
- `memory-reindex.py` (*generate*) — checks a note after it's written and rebuilds the memory index and hubs.

They write only the memory index and hubs (plus a lock file and Python's `__pycache__`), and file fingerprints in your system's temp folder; `/onboard` runs `scripts/setup.py` once to point Claude Code's memory at this folder — it writes `.claude/settings.local.json` and a restart mark. Permission rules in `.claude/settings.json` also ask before your rules, your profile, `.claude/` or `scripts/` are edited.

## What it doesn't do

- **No integrations** — no email, calendar or task tracker; anything sent outside is a draft you send yourself.
- **Nothing in the background** — it works only in a session you start; due loops come up at the next start.
- **No semantic search** — the index, hubs and text search; no database to keep running.
- **No automatic cleanup** — outdated notes are marked stale, never deleted on their own.
- **Not a second brain** — it remembers you and its own promises, not your documents or reading notes.

## Limitations

**Guards are insurance, not a lock.**
- A command run through another program — `python3 -c "…"`, a git alias — isn't parsed, and a hook that crashes lets the command through.
- Overwriting a file in place — `> file`, `cp` or `mv` onto it — looks like an ordinary edit and passes. Changes to the rules and guards are at least reported afterwards; `memory/` and `cos/` aren't watched, so commit regularly — git is how you get a note back.
- A background command that writes after the check slips past the watch hook.
- Notes written through the shell are checked only at the next start; the assistant writes them with its edit tools, which are checked at once.

**Setup**
- The memory path is per machine and lives only in `.claude/settings.local.json`, outside git. On another machine or after moving the folder, run `/onboard` again; a path set anywhere else reads as "not connected".
- In `claude -p` nobody can answer a guard, so guarded commands are refused. The hooks run there even in a folder you never trusted, but the project's `allow` rules don't apply until you trust it — run `claude` there once and accept the trust prompt.

## Updating

There is no update script. The harness comes from the template through git; your files are never touched — [what's yours, what's the harness](#whats-yours-whats-the-harness). For each release: commit your work, read its changelog, restore the harness paths, review the diff. The commands and caveats are in [docs/updating.md](docs/updating.md).

## License

[MIT](LICENSE). The license covers the template; what you write into your copy — profile, notes, rules — is yours.
