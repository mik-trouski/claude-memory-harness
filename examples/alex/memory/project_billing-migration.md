---
name: Billing service migration to Postgres
description: Moving the billing service from MongoDB to Postgres — dual writes first, cut-over after two clean weeks
metadata:
  type: project
  status: active
  hook: "Mongo → Postgres: dual writes, cut-over after 2 clean weeks"
  created: 2026-11-10
  updated: 2026-12-12
---

Billing moves from MongoDB to Postgres. Decision (2026-11-10): dual writes first; cut-over only after two weeks with zero diffs in the nightly comparison job and the DBA's sign-off on the new invoice index. Replaces the one-shot plan: [[project_one-shot-migration]].

**Why:** a one-shot migration of 4 years of invoices had no rollback path.

**How to apply:** any billing change writes to both stores until cut-over. Rule: [[feedback_tests-before-refactor]]. Job results: [[reference_diff-job-dashboard]].
