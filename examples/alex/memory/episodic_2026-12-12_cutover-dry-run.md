---
name: 2026-12-12 — cut-over dry run
description: Friday evening's cut-over rehearsal on staging reviewed, reads there switched to Postgres with Mongo fallback, rollback took 4 minutes
metadata:
  type: episodic
  status: active
  hook: "**12.12 — cut-over dry run**: staging reads on Postgres with fallback; rollback 4 min; one runbook gap"
  created: 2026-12-12
  updated: 2026-12-12
  originSessionId: ccc45ff6-90d6-4b3b-9aba-2dcd186a8d70
---

Previous: [[episodic_2026-12-01_dual-writes-live]].

## What happened
Went through Friday evening's cut-over rehearsal on staging, run from the runbook — staging was free only after hours. Staging reads switched to Postgres with a Mongo fallback; rollback took 4 minutes. The rehearsal call ran till 21:30, and this morning's long run was dropped.

## Decisions
- Production keeps reading from Mongo until cut-over: two clean weeks and the DBA sign-off, per [[project_billing-migration]].
- The runbook's cache-flush step had no check; added, per [[feedback_runbook-format]].

## Learned about you
None.

## Open questions
DBA sign-off on the new invoice index — waiting (loop `dba-index-signoff`).
