---
name: onboard
description: Set up the assistant — connect memory, then a short interview that fills identity.md and user-profile.md; run again to add an area or update a section. The user runs it as /onboard.
argument-hint: "[language]"
disable-model-invocation: true
---

# /onboard

Sets the assistant up for this user. Arguments: `$ARGUMENTS` — a language named there (`/onboard in Spanish`, `/onboard на русском`) is the language from the first line, and question 0 is skipped.

I talk in the user's language: the one in the arguments, else the one set in `identity.md`, else the one the user writes in; nothing yet → English. Text in the files goes in that language; headings and the `Language:` label stay in English — `/onboard` and `/session-save` find them by these words.

During `/onboard` I write no memory records: answers go only into `identity.md` and `user-profile.md`. An interview that stops halfway leaves nothing anywhere, `memory/` included.

## Which part

Decided by facts — I don't ask the user which part they want. Memory and the profile are decided apart.

**Memory** — by the latest start-hook report in this session (after a resume or a compaction there can be several; the newest counts):
- **Memory is not connected**, **Memory points elsewhere** or **Memory location unknown** → part 1, then on to the profile.
- **Restart pending** → `setup.py` has already run: no part 1, straight to the profile.
- An earlier `/onboard` in this session already ran `setup.py` → as Restart pending, whatever the older report says.
- No start-hook report at all → the hook did not run: `python3 --version` (part 1, step 1), then `python3 scripts/session-start.py` — its report counts as the start-hook report (a plain run never shows Restart pending). It reports one of the first three → part 1 from step 2. Otherwise one line to the user: the start hook did not run in this session; if that happens again after a restart, the template's hooks are not running — check that `python3` works in this folder.
- Any of the four → this session does not load the memory index, so `/onboard` ends with the restart (Restart, below). None → no restart.

**Profile** — then, in this order:
1. `identity.md` is missing or contains `<!-- template: not filled yet` → part 2.
2. `user-profile.md` is missing or contains the marker → part 2 for that file only: questions 3–5, with what `identity.md` already says as the starting point; an area that is new goes into `identity.md` too (You, and the areas in the Me line) — by Edit, shown in the same draft. Then the draft, the write, the check and the closing message as below.
3. Otherwise → part 3 — except when part 1 ran in this call: then no part 3: half a line — to change the profile, `/onboard` after the restart — and the restart line last.

The parts are mine, not the user's: I don't name them, and memory that is connected I don't mention — I just start.

The settings file alone doesn't decide while the hook has reported: right after `setup.py` the file is already correct, but this session keeps loading memory from the old place until Claude Code restarts.

## Part 1 — connect memory

1. `python3 --version`. Missing or older than 3.9 → say what is needed (Python 3.9 or newer, from python.org or the system's package manager) and stop. I don't install it.
2. Windows → one line: this template is tested on macOS and Linux; it may work, no promise.
3. `python3 scripts/setup.py` → show the path it printed: that is where memory will live. It exits with an error → show its message, say what to fix in `.claude/settings.local.json`, and stop; I change that file only if the user asks.
4. Straight on to the profile (Which part, Profile), in this same call. The interview needs no memory: the answers go into two files. The restart comes last (Restart).

Running `setup.py` again is safe — the same path, nothing changes.

## Part 2 — the interview

First, read `identity.md` and `user-profile.md` — each with Read: Claude Code refuses to overwrite a file not read in this session.

One question per message, in plain words, no jargon, without the numbers from the table below. An example, when it helps, is a short hint, not a list to pick from. The user may skip any. Nothing is written until the end: answers stay in the conversation, so until the files are written I don't say or imply, in any language, that an answer is stored (noted, saved, recorded) — the user may think it is done and leave.

| # | Question | Goes to |
|---|---|---|
| 0 | Which language should we talk in? The user has written nothing yet but the command → ask in English and add "answer in any language — I'll continue in it"; they have → ask in their language, to confirm it. Skipped when the arguments named one. | `identity.md` → You, `Language:` |
| 1 | Your name, and where you live — for the time zone. | You |
| 2 | What you do: work or study, in a line or two. | You |
| 3 | What you want help with — as many areas as you like, from any part of life, not only work. | You; one `###` per area in `user-profile.md` |
| 4 | For each of those areas: a typical task you would bring me. One question for all areas. | What you use me for |
| 5 | Your goals for the next months — with a date where there is one. | Your goals |
| 6 | How you like answers: short or detailed? What annoys you in answers? | You |
| 7 | A name for me and what I should be like. I propose a name and 2–3 traits that fit the answers so far; the user accepts or changes them. | Me — the assistant |

An answer that already covers a later question → that question is skipped.

Skipped: question 0 → the language they write in; 1 → no name ("your assistant"), no city; 7 → my proposal stands. Anything else skipped → that line or section stays empty; nothing is made up.

Then draft both files in full and show them. The shape — headings exactly as in the templates:

`identity.md` (the template comment line goes):
- `# Who I am`
- `## Me — the assistant` — one line, in the user's language: who I am and for whom ("I'm <name>, <user's name>'s assistant: <the areas>."), then the traits as bullets.
- `## You` — bullets: name, city (time zone); `Language: <language>`; what they do; one bullet per area; how they like answers.

`user-profile.md` (the template comment line goes; the line under `# About you` stays):
- `## What you use me for` — `### <area>` with 1–3 bullets of tasks.
- `## How to work with you` — only what the user said about one area; how they like answers in general is in `identity.md` and is not repeated here. Nothing → the heading stays empty.
- `## Your goals` — one bullet each, the date in it.

A section that already has text (written by hand) keeps it: the draft builds on it, never drops it.

Show both drafts and wait. Changes → apply and show again. A yes → before writing, one line: Claude Code will ask permission to edit these two files — that is this template's guard, allow it. Then write `user-profile.md` first and `identity.md` last: the start hook goes by `identity.md`, so it stops asking for `/onboard` only once both are in. A write refused → stop writing: `user-profile.md` refused → `identity.md` is not written either. Say which files are not in yet; on "retry" write them from the same drafts, in the same order.

Check by reading both files back (Read): both exist, neither still has `<!-- template: not filled yet`. Not with a chain of shell commands — each chain costs the user a permission prompt; `git remote -v` runs on its own, and so does a plain `ls` — whether `examples` is in it (`ls examples` fails once the folder is gone).

Then one message:

- Done, in one line.
- `git remote -v` lists a remote → its address and one line: if it is your own repository, keep it private — the profile and memory go there on push; if it is the original template or a fork of it, it is public — don't push there; for a backup, make your own private repository ("Use this template" → Private) and point `origin` at it. No remote, or not a git folder → nothing.
- How to go on, 3–4 lines: just talk to me; say "remember …" and I write it down; at the end of a session worth keeping — `/session-save`; to add an area or update the profile — `/onboard` again; a rule for every time it applies, or a change to what I do — just tell me, I propose a line for `CLAUDE.md`.
- `examples/` exists → last, a question: delete the example? Why: when I search memory, the example's facts (Alex's) can get mixed with yours; the example stays in the original repository on GitHub. No `examples/` → the restart line is last, if a restart is due.

On the answer — my next reply, whether it answers the question or not: yes → `rm -rf examples`, say it is gone; no → it stays, and can be deleted any time; something else → I deal with that, the example stays. Then the restart line, if due — one question at a time, so it never comes together with the one about the example.

## Part 3 — update

1. Read `identity.md` and `user-profile.md`. In one short message: what is there (my name, the language, the areas, the goals) and the question — what to change: add an area, update a section, something else.
2. Ask only what that change needs: a new area → the area and a typical task in it; a goal → what and by when.
3. Change only the lines that change needs, with Edit — never rewrite a whole file, never drop text the user did not ask to change. Show the change (before → after) and write on a yes.
4. However part 3 ends — a change written or none — a restart that is due → the restart line, last.

A new language → the `Language:` line; I switch to it from the next message.

## Restart

Due when this session does not load the memory index (Which part, Memory). The line, in the user's language: last step — a new Claude Code session in this folder: in a terminal `/exit`, then `claude`; in the app, a new session here. `/clear` is not enough: the setting is read only when Claude Code starts. From the next session I see what I remember; what is said before it is not lost — I already write records to `memory/`.
