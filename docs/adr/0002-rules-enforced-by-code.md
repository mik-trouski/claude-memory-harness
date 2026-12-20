# ADR-0002. Rules whose miss is irreversible, silent or takes the user's decision are enforced by code

- **Status:** accepted
- **Date:** 2026-12-21

## Context

A rule in prose is followed most of the time, not every time. Three kinds of misses are expensive:

- **irreversible** — a push, deleted memory or rules, uncommitted work thrown away;
- **silent** — an index that drifts from its records, memory that is not connected, a rule or guard changed through the shell. The user finds out much later, if at all;
- **the user's decision taken** — what enters their git history, what their rules and profile say. A wrong commit can be undone, but the user should not have to discover and undo it.

Most of the assistant's work is judgment: what is worth remembering, which type a record is, tone, when to ask. A hook cannot make those calls.

## Decision

A rule gets a mechanism when a miss is irreversible, silent, or takes a decision that belongs to the user. What belongs to the user is named, not open-ended: their git history, their rules (`CLAUDE.md`, `CLAUDE.local.md`), their profile (`identity.md`, `user-profile.md`), and the harness's own rules and guards (`.claude/`, `scripts/`): a guard the model can edit guards nothing. Memory records and loops are the assistant's to write (the hand-written header of `MEMORY.md` excepted). Everything else stays prose in `.claude/rules/harness.md`. Mechanisms come in four kinds:

| Kind | What it does | In this template |
|---|---|---|
| Prevent | asks the user before the action | `guard-bash.py` (ADR-0003); `ask` rules in `settings.json` for edits to the user's files, `.claude/` and `scripts/`, and for `git commit`, `push`, `reset`, `clean` |
| Generate | derived files are never maintained by hand | `memory-index.py` builds `MEMORY.md` and hubs; `memory-reindex.py` rebuilds after each Write or Edit in `memory/` (shell writes: at the next session start); `guard-memory-index.py` asks before anything but a pointer line goes into `MEMORY.md` |
| Report | tells the model what it cannot know | `session-start.py`: setup state, index problems, due loops |
| Detect | catches what cannot be prevented | `watch-protected.py` fingerprints rules and guards before and after each Bash call and reports a change |

Guards answer "ask", not "deny": the user stays in charge. A guard that crashes lets the action through: breaking every tool call would be worse.

## Considered options

1. **Prose, with emphasis on the important rules.** Emphasis changes the odds, not the outcome. One case decided it: Claude Code's built-in memory tells the model to append a pointer line to `MEMORY.md` after saving a record. A prose rule "don't edit the index" would contradict the platform's own instruction; the generator absorbs the line instead.
2. **Everything by mechanism.** Judgment cannot be a hook, and every hook can raise false alarms — the watch hook had to learn that `setup.py` writing `settings.local.json` is expected.
3. **Promote a rule to a mechanism after it has been broken.** Needs telemetry and a history of misses. A new template has neither, so it decides up front, by the cost of a miss.

## Consequences

- The guarded actions get a question or a report even when the model's attention drifts; the prose rules stay short.
- Four hooks and three scripts to maintain, with a regression suite (`tests/run.sh`) run on Python 3.9 and 3.14.
- False alarms are possible, and each one is a bug to fix.
- Guards are insurance, not locks; the limits are in ADR-0003 and in each hook's docstring.
- Python 3.9 or newer, standard library only — the version macOS command-line tools ship.
