---
name: Diff job on the old cron host
description: The nightly diff job used to run from the team's old cron host at 02:00, with its logs on that host
metadata:
  type: reference
  status: stale
  hook: "diff job on the old cron host — moved 08.12"
  created: 2026-11-12
  updated: 2026-12-08
---

The nightly diff job ran from the team's old cron host at 02:00; its logs stayed on that host.

**Stale since 2026-12-08:** the job moved to a scheduled job in the cluster, and its logs with it. Results were and are on [[reference_diff-job-dashboard]]. Kept so an old log path still makes sense.
