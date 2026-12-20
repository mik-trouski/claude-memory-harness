---
name: session-save
description: Save this session to memory — records missed along the way, pattern evidence, open loops, an episode. The user runs it as /session-save.
disable-model-invocation: true
---

# /session-save

Sums this session up into memory. This session's id: `${CLAUDE_SESSION_ID}`.

Records follow the format and rules of `.claude/rules/harness.md` § Memory and are written in the language set in `identity.md`; field names and section headings stay in English. Write and edit them with Write or Edit, not the shell.

The run does not stop to wait for answers: what needs the user — a proposed pattern, a loop without a date, a line proposed for "My rules" in `CLAUDE.md`, a change proposed for `identity.md` or `user-profile.md` — goes into the report as a question (step 7).

## 1. Is the session worth saving?

Worth it: what `.claude/rules/harness.md` § Memory calls a session worth saving. Not worth it: a question or two, only reading or searching.

Not worth it → steps 3 and 5 only (a correction or a promise must not be lost even in a short session; a loop's source is then the record it belongs to, else `session <YYYY-MM-DD>`), then step 7 without the episode line, and stop.

## 2. Which episode

Search `memory/episodic_*.md` for `originSessionId: ${CLAUDE_SESSION_ID}`. Episodes only: Claude Code stamps the same id on every record this session touched. The id above is not a UUID (it was not filled in) → skip the search: a new episode, without the `originSessionId` line.

- **Found** → this session was saved before; step 6 extends that file. More than one → the newest; the report names the others. Nothing new since that save → the episode stays as it is, and the report says so.
- **Not found** → step 6 writes a new one. Its file name, picked now because steps 4 and 5 link to it: `episodic_<YYYY-MM-DD>_<topic>` — today's date, the topic in 2–3 words, kebab-case, ASCII. A file by that name exists → another topic.

## 3. Records missed along the way

Go through the session for what `.claude/rules/harness.md` § Memory says to write and was not written: a correction or a stated preference (`feedback`), a decision with its reason (`project`), something about the user that will matter later (`user`), a place outside this folder (`reference`).

Write them now, without asking — `.claude/rules/harness.md` already allows these. A record on the same thing exists → update it instead. Each one goes into the report. How we talk (language, form of address, answer length) or a new area of the user's life is not a record: not yet proposed in this session → the report asks, with the change proposed for `identity.md` or `user-profile.md` (`.claude/rules/harness.md` § Boundaries). A rule the user wants every time it applies, or a change or cancel of what the harness does — a rule of `.claude/rules/harness.md`, a step of a skill, what a hook reports ("stop reminding me about …") — needs a line under "My rules" in `CLAUDE.md` (`.claude/rules/harness.md` § Boundaries says which): not yet proposed in this session → the report asks, with the line, linking to the record that keeps the reason if there is one. A change or cancel of what the harness does gets no record — only the line.

## 4. Patterns

**Evidence.** Read `memory/pattern_*.md`. This session shows the behaviour a pattern describes, and its `## Evidence` has no line linked to this session's episode yet → add `- <the episode's date>: <what happened> [→ <the episode's file name, no .md>]`. A session that runs past midnight keeps its episode's date. Then `evidence_count` +1; `last_evidence` — the episode's date; `updated` — today; a count `(N×)` in the `hook` → the new `evidence_count`. Keep the 7 latest lines: an eighth → delete the oldest; `evidence_count` keeps the total. Only what happened — no stretching to fit.

**A new pattern.** This session shows a behaviour of the user that no pattern covers → search all of `memory/` for the same behaviour, every episode, not only recent ones: search by what happened, not by one word. Found in at least two earlier sessions → propose it in the report, at most one per run:

- the behaviour in one line and how I would apply it;
- the evidence: three or more dated lines, each linked to where memory shows it `[→ …]`. A case with no source in memory does not count.

A pattern is a conclusion about a person: it is written only after the user's yes. Its fields are those of any record plus `evidence_count` and `last_evidence`; the body is the behaviour, `**How to apply:**`, then `## Evidence`.

## 5. Open loops

Go through the session: what I promised to do or check later, what we wait on from someone, what the user asked to be reminded of, what I noticed that needs a look later. Each one not yet in `cos/loops.md` → a row:

`| <slug> | promise / waiting / watch / remind | <what> | <YYYY-MM-DD> | open | <source: this episode, or the record it belongs to> |`

- No trigger date → no row: the report asks the user for one.
- No `|` inside a cell.
- A loop this session closed → status `closed <YYYY-MM-DD>`; the last cell — the evidence (a link, a commit, a result), then the source.

## 6. The episode

Written last, so it tells the session as it ends: what steps 3–5 wrote is already in place.

```markdown
---
name: "<YYYY-MM-DD> — <topic>"
description: "<one concrete sentence: what happened and what was decided>"
metadata:
  type: episodic
  status: active
  hook: "**<DD.MM> — <topic>**: <the gist first — the index shows about 100 characters>"
  created: <YYYY-MM-DD>
  updated: <YYYY-MM-DD>
  originSessionId: ${CLAUDE_SESSION_ID}
---

<first line: a [[link]] to the previous episode on the same line of work; none yet → First episode on <the line of work>.>

## What happened
## Decisions
## Learned about you
## Open questions
```

- Extending → new points go into the same sections; `updated`, `description` and `hook` are rewritten to cover the whole session.
- Records this session wrote or changed are linked with `[[…]]` where they come up.
- A section with nothing to say → "None", in the user's language.
- No `"` inside `name`, `description` or `hook`.

## 7. Check and report

`python3 scripts/memory-index.py --check` → exit 0. An error → fix the record it names and run again.

The report, short, in the user's language:

- the episode: created, extended, or nothing new;
- records written or updated;
- patterns: evidence added;
- loops: added, closed;
- the check: clean, or what is still wrong;
- questions: a proposed pattern, a loop without a date, a "My rules" line, a change to `identity.md` or `user-profile.md`.

**On the answer**, in the next turn: a yes to the pattern → write it, link it from the episode's `## Decisions` and from a record it builds on, if there is one; set their `updated` to today; a date → the loop row; a yes to a "My rules" line → add it under `## My rules` in `CLAUDE.md` with Edit (Claude Code asks permission); no such heading → append at the end `## My rules`, then the line "Where my rules below contradict the harness rules, mine win.", then the rule; a yes to a change in `identity.md` or `user-profile.md` → that change with Edit, nothing else in the file. Then the check again.
