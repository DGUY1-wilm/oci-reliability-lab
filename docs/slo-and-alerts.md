# Reliability targets and alerts

The targets, why they were chosen, and the alarms that watch them.

## Service Level Objectives

**Users:** anyone calling `GET /` on port 8080. **Measurement window:** rolling 30 days
(the recorded data covers a short test session, so treat the numbers as directional).

| SLI | Definition | SLO |
|---|---|---|
| **Availability** | % of 1-minute probes where `GET /health` returns 200 within 2 s (`app_health`) | **99.5%** |
| **Latency** | % of successful probes faster than 300 ms (`app_latency_ms`) | **95% < 300 ms** |

### Error budget

- 99.5% over 30 days = **0.5% × 43,200 min = 216 min (~3.6 h)** of allowed unavailability.
- Over a 7-day window that's **~50 min**.
- Latency: up to 5% of probes may be slower than 300 ms.

**How the budget would be used:** if it's healthy, risky changes (OS updates,
dependency bumps, experiments) go ahead. If it's spent, changes freeze and the
work goes into reliability fixes. In this lab, a deliberate experiment that causes an
outage *spends* budget, and that's how experiments get scheduled.

### Why these numbers

- **99.5%, not 99.9%:** one VM, one AD, no redundancy. One rebuild (the
  first Ansible run alone took ~10 min) plus one reboot (~3 min) would use about 30%
  of a 99.9% budget (43 min/month) before anything had actually gone wrong. A target the architecture can't meet just trains you to ignore alerts.
- **300 ms:** the endpoint does almost nothing, so normal probe latency should be
  a few ms. 300 ms leaves headroom and still catches real degradation
  (CPU starvation, disk I/O stalls).

### Measurement caveats

- The probe runs **on the instance**, so it measures the app, not the network path users take.
- One probe per minute means outages shorter than ~60 s can go unseen.
- Latency is probe latency, not real user latency. Per-request timings are in
  the gunicorn access log (`%(D)s` µs) if you need them.

## Alerting

| Alarm | Query (MQL) | Pending | Severity | Kind |
|---|---|---|---|---|
| app-unhealthy | `app_health[1m].mean() < 1` | 2 min | Critical | Symptom |
| heartbeat-missing | `app_health[1m].absent()` | 5 min | Critical | Symptom (dead VM/reporter/IAM) |
| latency-high | `app_latency_ms[5m].percentile(0.95) > 300` | 5 min | Warning | Symptom |
| disk-high | `disk_used_pct[1m].max() > 90` | 1 min | Warning | Cause (early warning) |
| cpu-high | `CpuUtilization[1m].mean() > 80` | 5 min | Warning | Cause |

Each alarm body links to its section in the [runbook](runbook.md). Alarms
notify once on firing and once on clear (no repeats).

**Tradeoff:** pending durations trade detection speed for fewer false pages.
`app-unhealthy` waits 2 minutes, so a 3-second systemd restart never pages
anyone. That's on purpose: if users wouldn't notice, nobody should get woken up.
