---
name: Diff job dashboard
description: Where the nightly Mongo-versus-Postgres diff job reports its results, and what a clean night looks like
metadata:
  type: reference
  status: active
  hook: "nightly diff job: dashboard, alert channel"
  created: 2026-11-20
  updated: 2026-11-20
---

The nightly diff job posts to the billing team's dashboard, panel "Store diff"; alerts go to the team's on-call channel.

A clean night: 0 mismatches and the job's own heartbeat present — no heartbeat is not a clean night. Used by [[project_billing-migration]].
