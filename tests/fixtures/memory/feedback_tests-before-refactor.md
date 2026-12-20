---
name: tests-before-refactor
description: Before refactoring a module, run its tests and show they pass; refactor only on green
metadata:
  type: feedback
  status: active
  load: always
  hook: "tests green before any refactor"
  created: 2026-11-03
  updated: 2026-11-03
---

Before refactoring a module, run its tests and show they pass. Refactor only on green.

**Why:** Alex lost a day in October untangling a refactor that started on a red suite — nobody could tell which failures were old.

**How to apply:** my reading: Name the test command and its result before the first edit. Red suite → stop and ask. See [[project_billing-migration]].
