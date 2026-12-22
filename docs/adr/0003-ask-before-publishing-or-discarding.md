# ADR-0003. The assistant asks before it commits, publishes or discards work

- **Status:** accepted
- **Date:** 2026-12-21

## Context

The assistant runs shell commands, often in auto mode, where most tool calls go through without a question. Some of them are not the assistant's to run on its own:

- a push publishes work that may not be ready;
- a commit, merge or rebase decides what enters the user's history, or rewrites it — the user's call (ADR-0002);
- `reset`, `clean`, `restore` drop changes that were never committed;
- deleting `memory/` or the rules erases what the assistant knows.

Claude Code permission rules can ask first, but they match the start of a command: `git -C repo commit` does not start with `git commit` and goes through (measured).

## Decision

A PreToolUse hook, `.claude/hooks/guard-bash.py`, answers "ask" for two classes of command:

- git commands that write or rewrite history, publish, or discard work;
- deleting the files the assistant is made of — the user's rules and profile, its memory and loops, the harness — or a folder that holds them, or moving them out of the assistant's folder. A move inside it, such as archiving a note, passes.

The exact list lives in the hook's docstring, the single source. The hook finds the program and the git subcommand in every command of a line — `&&`, `;`, pipes, subshells, `$(…)`, `bash -c`, `eval`, a script fed to a shell through a heredoc — so wrapping a command does not hide it.

Claude Code then asks the user in every permission mode, bypass included (measured). In `claude -p` nobody can answer, so the command is refused. Prefix `ask` rules for `git commit`, `push`, `reset`, `clean` stay in `settings.json` as a second line; deletion has none, since a prefix rule would ask on every `rm`. `harness.md` tells the assistant not to route around a guard.

## Considered options

1. **A prose rule only.** By ADR-0002 these actions call for a mechanism.
2. **Permission `ask` rules only.** Prefix matching lets `git -C` and compound lines through.
3. **Deny.** A user who wants the assistant to commit could not have it. Whether to commit is the user's call, command by command.
4. **A commit card with a per-request gate**: the assistant shows files, message and a recommendation, and the commit goes through only after a yes to that card. Tying a yes to one exact commit needs state carried across tool calls and a gate of its own, while Claude Code's prompt already shows the exact command. Deferred; a candidate for a separate plugin.

## Consequences

- The guarded commands get a question whenever the guard recognizes them, in auto and bypass modes too.
- One more question per commit.
- Insurance, not a lock: `python3 -c "…"` can still delete anything; overwriting a file in place (`> file`) looks like an ordinary edit and passes; a crash lets the command through.
- Parsing shell syntax has a maintenance cost; a new risky subcommand needs a line in the guard.
- In `claude -p` and CI the assistant cannot commit.
