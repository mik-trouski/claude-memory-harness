---
name: 2026-12-01 — dual writes live
description: Dual writes for billing switched on; nightly diff job reports zero mismatches on day one
metadata:
  type: episodic
  status: active
  hook: "**01.12 — dual writes live**: diff job clean on day one; cut-over earliest 15.12"
  created: 2026-12-01
  updated: 2026-12-01
---

First episode on the billing migration.

## What happened
Dual writes switched on for billing. Nightly diff job: 0 mismatches on 41,200 invoices.

## Decisions
Cut-over no earlier than 15.12 — two clean weeks, per [[project_billing-migration]].

## Learned about you
Without new observations.

## Open questions
None.
