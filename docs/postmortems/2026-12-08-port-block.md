# Postmortem: app unreachable for 10 minutes, no alarm fired

This outage was caused on purpose (test 3). All times were measured.

| | |
|---|---|
| **Date** | 2026-12-08 |
| **Outage** | 613 seconds (about 10 minutes) |
| **Impact** | Nobody could reach the app. Used about 4.7% of the monthly downtime budget |
| **Caught by** | The outside check on a laptop (`scripts/watch.py`). **No alarm fired** |
| **Status** | Access restored. The monitoring gap is still open |

## What happened

Port 8080 was closed in Oracle's firewall (the security list). The app and server stayed
healthy, but no user could reach them. All five alarms stayed OK the whole time.

## Timeline (UTC)

| Time | Event |
|---|---|
| 23:24:01 | Port 8080 closed with Terraform |
| 23:24:03 | The outside check sees the app go down |
| 23:24 to 23:34 | All five alarms stay OK, and the server still reports the app as healthy |
| 23:34:13 | Port opened again with Terraform |
| 23:34:16 | The app is reachable again |

## Why no alarm fired

The health check runs on the server and calls the app directly, so it never crosses the
firewall that users go through. It answers "is the app running?", not "can users reach it?"

## What went well

- One Terraform command fixed it, and the app was back in about 3 seconds.
- The [runbook](../runbook.md#site-down-but-every-alarm-is-green) already pointed to the network for this situation.

## What went badly

- The outage was only noticed because someone was watching the outside check.
- Nothing sends an alert when a firewall rule changes.

## Action items

| # | Action | Status |
|---|---|---|
| 1 | Add a health check that runs outside the server | Open |
| 2 | Send an alert when that check fails for 2 minutes | Open |
| 3 | Send an alert when a firewall rule changes | Open |
| 4 | Review firewall changes before they go live | Open |
| 5 | Measure availability from the [outside check's data](../../results/run1-2026-12-08/watch-all.csv) | Done |

## Lesson

Check the app from where users are. A check on the server only shows that the app is running.
