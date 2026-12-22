# Postmortem: App unreachable for ~10 minutes, no alert fired

> This incident was injected deliberately (experiment 3). The timings are measured, not estimated.

| | |
|---|---|
| **Date** | 2026-12-08 |
| **Duration (user-visible)** | 613 s (~10 min 13 s), 23:24:03 → 23:34:16 UTC |
| **Impact** | 100% of external requests to :8080 timed out. Error budget spent: ~10.2 min of 216 min/30 d (**~4.7%**) |
| **Detection** | **None by alerting.** Seen only by the external watcher (`scripts/watch.py`) |
| **Severity** | SEV2 (full outage of a non-critical service) |
| **Status** | Resolved |

## Summary

A Terraform change (`app_port_open=false`) removed the ingress rule for TCP 8080
from the VCN security list. External clients couldn't reach the service for about 10
minutes. The application and host were healthy the whole time. **None of the five
alarms fired**, because the availability probe runs on the instance and calls
`127.0.0.1`, which never crosses the security list.

## Timeline (UTC)

| Time | Event |
|---|---|
| 23:24:01 | `terraform apply -var app_port_open=false` completes (security list updated in 0 s) |
| 23:24:03 | watch.py: first DOWN (no response). The change took effect within ~2 s |
| 23:24:02 | On the VM, `curl 127.0.0.1:8080/health` = 200. The app is healthy, so the network path is the suspect |
| 23:24 → 23:34 | Alarm states polled every 15 s. All five stayed **OK**. `app_health` stayed 1 |
| 23:34:06 | Observation window ends. No alarm, no email |
| 23:34:13 | `terraform apply` (default `app_port_open=true`) restores the rule (mitigation) |
| 23:34:16 | watch.py: first UP (47 ms). Recovery took ~3 s after the apply |

## Root cause

The 8080 ingress rule was removed from the security list. In a real environment
this could come from a bad merge, a manual console edit, or a variable mistake. Here
it was deliberate.

## Why we didn't detect it

- The availability SLI is measured **from inside the failure domain**. It answers
  "is the process healthy?", not "can a user reach it?"
- A probe that shares fate with the thing it watches can't see failures in the
  layers between it and the user: security list, route table, internet gateway,
  public IP, DNS.
- So the SLI read 100% during a real 100% outage. The SLO report would have overstated
  availability for this period.
- The same gap shows up in latency. The on-box probe measured ~9 ms, while users
  (laptop → Ashburn) saw a p95 of 93 ms.

## What went well

- Infrastructure as code made mitigation one command (~3 s to recover), and `terraform plan`
  showed exactly what had changed.
- The runbook's "Site down, but every alarm is green" section pointed straight
  at the network path.
- `terraform plan` before injecting confirmed the change touched only the security
  list, not the instance.

## What went poorly

- Detection depended on a human happening to watch an external tool.
- No signal fires when a security list changes.

## Action items

| # | Action | Type | Status |
|---|---|---|---|
| 1 | Add an external probe (outside the VCN) that publishes `external_health`. Make it the availability SLI source. | Detect | Open |
| 2 | Alarm on `external_health` with the same 2-min pending duration | Detect | Open |
| 3 | OCI Events rule on `UpdateSecurityList` → Notifications topic | Detect | Open |
| 4 | Post `terraform plan` to PRs in CI; flag any ingress rule removal for review | Prevent | Open |
| 5 | Recompute lab-week availability from `results/run1-2026-12-08/watch-all.csv` instead of `app_health` | Measure | Done (see experiments.md) |

## Lessons

Measure availability from where users are. An internal health check tells you
whether the process works, not whether the service is up.
