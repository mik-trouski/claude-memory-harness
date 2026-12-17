# Open loops

What the assistant promised, waits for, or noticed. One row — one loop.
No loop without a trigger date; a loop closes with evidence (a link, a commit, a condition) — status `closed YYYY-MM-DD`.
At session start, open loops whose trigger has come are shown.

- Type: `promise` — the assistant promised · `waiting` — waiting on someone else · `watch` — noticed, not time yet · `remind` — the user asked to be reminded.
- No `|` inside cells.

| slug | type | what | trigger | status | source |
|---|---|---|---|---|---|
| billing-cutover-check | promise | Check the diff job history before cut-over: 14 clean nights in a row | 2026-12-15 | open | episodic_2026-12-01_dual-writes-live |
| mongo-shutdown | remind | Turn off the old Mongo cluster a month after cut-over | 2027-01-20 | open | Alex 01.12 |
| diff-job-alert | watch | Diff job alert fires on day one | 2026-12-02 | closed 2026-12-02 | 0 mismatches, alert silent as expected |
