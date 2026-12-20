# Example: Alex and Juno

A fictional user, Alex, and the assistant, Juno, about six weeks in. Same layout as the repo root: what your folder looks like after some weeks of use. Nothing here is loaded into your sessions.

Alex uses one assistant for four areas: work (a billing migration), Portuguese, life in Lisbon (papers and home) and running.

## Where to look

| File | What it shows |
|---|---|
| [identity.md](identity.md) | Loaded every session: who the assistant is, who the user is, the language |
| [user-profile.md](user-profile.md) | Read when a task needs it: areas, how to work, goals |
| [memory/MEMORY.md](memory/MEMORY.md) | Generated every session: one line per indexed record, hubs, the three latest sessions |
| [memory/hub-project.md](memory/hub-project.md) | A hub: every record of a type, including search-only, stale and archived ones |
| [cos/loops.md](cos/loops.md) | Promises, waits, watches and reminders with trigger dates; closed ones with evidence. `billing-cutover-check` is past its trigger: the kind of loop the start hook raises |

## Records and what each one demonstrates

| Record | Area | Demonstrates |
|---|---|---|
| [feedback_tests-before-refactor](memory/feedback_tests-before-refactor.md) | work | A rule: a line in Alex's "My rules" (below) links here for the reason |
| [feedback_portuguese-correct-after-sentence](memory/feedback_portuguese-correct-after-sentence.md) | Portuguese | A second rule, from another area — the same kind of line |
| [feedback_runbook-format](memory/feedback_runbook-format.md) | work | An ordinary preference: one line in the index, Why / How to apply |
| [feedback_one-change-per-week](memory/feedback_one-change-per-week.md) | running | A preference learned after a mistake |
| [user_deple-writing-weakest](memory/user_deple-writing-weakest.md) | Portuguese | A fact about the user that changes how the assistant works |
| [pattern_gender-errors-agem](memory/pattern_gender-errors-agem.md) | Portuguese | A pattern: three sessions, each a line under `## Evidence` linked to where memory shows it |
| [pattern_skips-runs-after-late-meetings](memory/pattern_skips-runs-after-late-meetings.md) | running | A pattern about a habit, not a skill; proposed by `/session-save`, written on the user's yes |
| [project_billing-migration](memory/project_billing-migration.md) | work | A decision with its reason |
| [project_deple-not-ciple](memory/project_deple-not-ciple.md) | Portuguese | A decision in a non-work area |
| [project_residence-permit-renewal](memory/project_residence-permit-renewal.md) | life | A decision tied to a dated reminder |
| [archive/project_one-shot-migration](memory/archive/project_one-shot-migration.md) | work | The archive: a cancelled plan, in the hub but not in the index |
| [reference_diff-job-dashboard](memory/reference_diff-job-dashboard.md) | work | Where something lives outside the folder |
| [reference_financas-portal](memory/reference_financas-portal.md) | life | The same, for life admin |
| [reference_diff-job-cron-host](memory/reference_diff-job-cron-host.md) | work | `status: stale` — outdated, kept, pointing to what replaced it |
| [episodic_2026-12-01_dual-writes-live](memory/episodic_2026-12-01_dual-writes-live.md) | work + Portuguese | A session summary; the start of a chain |
| [episodic_2026-12-05_landlord-email](memory/episodic_2026-12-05_landlord-email.md) | life + Portuguese | One session, two areas |
| [episodic_2026-12-08_half-marathon-plan](memory/episodic_2026-12-08_half-marathon-plan.md) | running | An area added after onboarding |
| [episodic_2026-12-12_cutover-dry-run](memory/episodic_2026-12-12_cutover-dry-run.md) | work | A chain: links to the previous session of the same line |
| [episodic_2026-12-15_deple-mock](memory/episodic_2026-12-15_deple-mock.md) | Portuguese | A session that creates a `user` record and, through `/session-save`, a pattern |
| [episodic_2026-12-17_week-review](memory/episodic_2026-12-17_week-review.md) | running | The second pattern proposed and accepted; six sessions, three in "Recent": the index stays small |

## Alex's rules

A rule Alex wants in every session is a line under "My rules" in `CLAUDE.md` at the root of the folder, linking to the record that keeps the reason. The example has no `CLAUDE.md` of its own on purpose: Claude Code also loads a `CLAUDE.md` from a subfolder once it reads a file there, and Alex's rules would reach your sessions. Alex's would read:

```markdown
## My rules

Where my rules below contradict the harness rules, mine win.

- Before refactoring a module, run its tests and show they pass; refactor only on green ([why](memory/feedback_tests-before-refactor.md)).
- In Portuguese practice, correct after the sentence is finished, never in the middle of it ([why](memory/feedback_portuguese-correct-after-sentence.md)).
```

Each episode carries `originSessionId`: by it a second `/session-save` in the same session extends that episode instead of writing another.

`[[links]]` between records make them a graph. GitHub shows them as plain text: find the target by its file name.

The index and hubs are generated: `HARNESS_ROOT=examples/alex python3 scripts/memory-index.py`; `bash tests/run.sh` checks they match the records.
