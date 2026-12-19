---
name: One-shot billing migration (cancelled)
description: The first plan, a single weekend migration of all invoices to Postgres, cancelled for dual writes
metadata:
  type: project
  status: archived
  hook: "one weekend, all invoices — cancelled 10.11"
  created: 2026-11-04
  updated: 2026-11-10
---

Plan (2026-11-04): copy all invoices to Postgres over one weekend, switch reads and writes on Monday.

Cancelled 2026-11-10: no rollback once writes move. Replaced by [[project_billing-migration]].
