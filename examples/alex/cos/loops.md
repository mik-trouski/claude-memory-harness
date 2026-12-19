# Open loops

What the assistant promised, waits for, or noticed. One row — one loop.
No loop without a trigger date; a loop closes with evidence (a link, a commit, a result) — status `closed YYYY-MM-DD`, the last cell: the evidence; the source.
At session start, open loops whose trigger has come are shown.

- Type: `promise` — the assistant promised · `waiting` — waiting on someone else · `watch` — noticed, not time yet · `remind` — the user asked to be reminded.
- No `|` inside cells.

| slug | type | what | trigger | status | source |
|---|---|---|---|---|---|
| billing-cutover-check | promise | Check the diff job history before cut-over: 14 clean nights in a row | 2026-12-15 | open | episodic_2026-12-01_dual-writes-live |
| dba-index-signoff | waiting | DBA sign-off on the new invoice index before cut-over | 2026-12-22 | open | episodic_2026-12-12_cutover-dry-run |
| mongo-shutdown | remind | Turn off the old Mongo cluster a month after cut-over | 2027-02-01 | open | episodic_2026-12-01_dual-writes-live |
| permit-booking | remind | Book the residence permit renewal appointment, documents scanned | 2027-01-05 | open | project_residence-permit-renewal |
| deple-registration | remind | Register for the DEPLE July session: registration opens in January, places run out | 2027-01-06 | open | project_deple-not-ciple |
| tax-return-check | promise | Check the tax return when filing opens on the Finanças portal | 2027-04-01 | open | reference_financas-portal |
| knee-long-runs | watch | Knee after runs past 16 km — note if it aches twice | 2027-01-10 | open | episodic_2026-12-08_half-marathon-plan |
| diff-job-alert | watch | Diff job alert fires on day one | 2026-12-02 | closed 2026-12-02 | 0 mismatches, alert silent as expected; episodic_2026-12-01_dual-writes-live |
| landlord-reply | remind | Remind Alex to send the reply to the landlord about the lease renewal | 2026-12-06 | closed 2026-12-06 | reply sent by Alex 06.12; episodic_2026-12-05_landlord-email |
