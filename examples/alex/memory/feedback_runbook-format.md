---
name: runbook-format
description: Runbooks as numbered steps, each with the exact command and the check that shows it worked
metadata:
  type: feedback
  status: active
  hook: "runbooks — numbered steps, command + check each"
  created: 2026-11-18
  updated: 2026-11-18
---

Runbooks are numbered steps. Each step has the exact command and the check that shows it worked; a rollback step comes right after any step that changes data.

**Why:** in the November incident a runbook said "restart the consumer" with no check — it took two people twenty minutes to see it had not come back.

**How to apply:** my reading: every runbook or checklist I draft, e.g. for [[project_billing-migration]].
