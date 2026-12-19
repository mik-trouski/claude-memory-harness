---
name: 2026-12-01 — dual writes live
description: Dual writes for billing switched on; nightly diff job reports zero mismatches on day one
metadata:
  type: episodic
  status: active
  hook: "**01.12 — dual writes live**: diff job clean on day one; cut-over earliest 15.12"
  created: 2026-12-01
  updated: 2026-12-01
  originSessionId: 226c7d69-41f3-4cdd-86b1-1c1e4bcd9ed2
---

First episode on the billing migration.

## What happened
Dual writes switched on for billing. Nightly diff job: 0 mismatches on 41,200 invoices. Alex wrote the go-live note to a colleague in Portuguese; one correction: "a mensagem", not "o mensagem".

## Decisions
- Cut-over no earlier than 15.12 — two clean weeks, per [[project_billing-migration]]; before it, the diff job history gets checked (loop `billing-cutover-check`).
- The diff job alert is watched on day one (loop `diff-job-alert`).
- Alex asked to be reminded to turn off the old Mongo cluster a month after cut-over (loop `mongo-shutdown`).

## Learned about you
None.

## Open questions
None.
