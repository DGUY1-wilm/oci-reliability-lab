# OCI Reliability Lab

A small Python web service on Oracle Cloud Infrastructure's **Always Free** tier,
built to practice the SRE loop end to end: **define reliability → measure it →
alert on it → break it on purpose → recover → write it up.**

Terraform builds the infrastructure and Ansible configures the server. There are no API keys on the VM, and the lab is designed to cost $0.

**AI assistance:** built with help from Claude Code (code, scripts and documentation).
Every result here was measured on a real deployment.

> **Scope:** this is one VM in one availability domain with synthetic
> traffic. It shows IaC, Linux service management, SLO thinking, OCI
> Monitoring/Notifications, and failure testing. It does **not** show high
> availability, real user traffic, scale, or on-call experience. See
> [Limitations](#limitations).

## Architecture

Interactive version: [docs/architecture.html](docs/architecture.html) steps through each flow and
failure. GitHub shows it as code, so download it and open it in a browser.

```
 Laptop ── terraform ──► OCI API (network, VM, IAM, alarms)
        └─ ansible ────► SSH to the VM (packages, app, firewalld, systemd)

            Internet
               │
        ┌──────┴───────┐   Security list: 22 from admin /32 only, 8080 from anywhere
        │ Internet GW  │
        └──────┬───────┘
  VCN 10.0.0.0/16 │ public subnet 10.0.1.0/24
        ┌──────┴────────────────────────────────────────┐
        │ VM.Standard.E2.1.Micro (1 GB + 2 GB swap) · OL9│
        │  firewalld: 8080/tcp                          │
        │  reliability-app.service (gunicorn+Flask)     │──── Oracle Cloud Agent ──► oci_computeagent (CPU)
        │     Restart=always, hardened, runs as appsvc  │
        │  health-reporter.timer (every 60 s)           │──── instance principal ──► reliability_lab
        │     probes 127.0.0.1:8080/health              │      (app_health, app_latency_ms, disk_used_pct)
        └───────────────────────────────────────────────┘
                                   OCI Monitoring alarms ──► Notifications topic ──► email
```

| Path | What |
|---|---|
| `terraform/` | VCN, IGW, route table, security list, subnet, instance, dynamic group + least-privilege policy, alarms, topic, budget |
| `terraform/cloud-init.yaml` | First boot only: adds swap on the 1 GB shape |
| `ansible/` | Playbook that installs the app, venv, service account, firewalld rule and systemd units, then checks health |
| `app/` | Flask app, health reporter, gunicorn config, systemd units |
| `chaos/` | Failure injection scripts |
| `scripts/watch.py` | Laptop-side watcher that measures user-visible outages |
| `docs/` | [Setup](docs/setup.md) · [Runbook](docs/runbook.md) · [Experiments](docs/experiments.md) · [Postmortem](docs/postmortems/) · [Issues and fixes](docs/issues-and-fixes.md) |

### Why Terraform and Ansible

The first version did all server setup in cloud-init, which runs once at first boot,
so any app or config change meant replacing the instance. That setup now lives in an
Ansible playbook:

- **Changes apply in place.** Edit a file, re-run the playbook, and the app restarts only if something changed.
- **Re-runs are safe.** With nothing to change, a run reports `changed=0`.
- **Failures are visible.** A run stops at the failing task, and it ends by checking `/health`.

The cost is a second tool, a Linux control node, and SSH access from it to the VM.

### Capacity note

The design targets an Ampere `VM.Standard.A1.Flex` (1 OCPU / 6 GB). On 2026-12-08
every Ashburn AD returned `Out of host capacity` for A1, and the Always Free
`E2.1.Micro` limit in this tenancy is 0 in AD-1/AD-3 (`LimitExceeded`) and 2 in
AD-2. [`scripts/try_capacity.ps1`](scripts/try_capacity.ps1) cycles through the
valid shape/AD combinations; it landed on **E2.1.Micro in AD-2**. Cloud-init adds
2 GB of swap on low-memory shapes so dnf/pip don't get OOM-killed. Switching back to
A1 is one variable once capacity frees up. Every setup problem and its fix is in
[docs/issues-and-fixes.md](docs/issues-and-fixes.md).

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

Each alarm body links to its section in the [runbook](docs/runbook.md). Alarms
notify once on firing and once on clear (no repeats).

**Tradeoff:** pending durations trade detection speed for fewer false pages.
`app-unhealthy` waits 2 minutes, so a 3-second systemd restart never pages
anyone. That's on purpose: if users wouldn't notice, nobody should get woken up.

## Failure experiments

Full method and raw numbers: [docs/experiments.md](docs/experiments.md).

Run 2026-12-08 on the E2.1.Micro. TTD = injection → alarm FIRING; outage measured externally every 2 s.

| # | Failure | Detected by | TTD | Outage | Result |
|---|---|---|---|---|---|
| 1a | SIGKILL app | systemd (self-heal) | n/a | ~3 s, not seen externally | Restarted automatically, no page (intended) |
| 1b | `systemctl stop` | app-unhealthy alarm | 4 m 18 s | 261 s | Paged; manual `systemctl start` fixed it in 6 s |
| 2a | Disk to 92% | disk-high alarm | 5 m 21 s | none | Early warning with zero user impact |
| 2b | Disk to 100% | app-unhealthy alarm | 5 m 10 s | 314 s failing health check | Health check failed (ENOSPC) while `GET /` still returned 200; alarm flapped after recovery |
| 3 | Remove 8080 ingress rule | **nothing** | not detected | 613 s | **Blind spot:** on-box probe stayed healthy during a full outage |

### After moving to Ansible

Re-tested 2026-12-22 (UTC) on a new VM. Details:
[docs/experiments.md](docs/experiments.md#second-session-ansible-configured-server).

| Test | Result | Outage |
|---|---|---|
| Re-run the playbook with no changes | `changed=0` in 1 m 23 s | none |
| Ship version 1.1.0 in place | Only the unit file changed and the app restarted | ~7 s |
| Reboot the VM | App and monitoring came back on their own | 181 s |
| SIGKILL app | Restarted in ~3 s, no page | not seen externally |
| `systemctl stop` | app-unhealthy fired after ~5 m 45 s; healthy 2 s after start | 349 s |

### Alert evidence

**Experiment 1b:** the app was stopped at 22:57:57 UTC. The critical alert
email arrived about 4 minutes later, linking straight to the runbook section.

![app-unhealthy FIRING email](docs/img/alarm-app-unhealthy.png)

**Experiment 2a:** the disk-high warning fired at 92% full, before users were affected.

![disk-high FIRING email](docs/img/alarm-disk-high.png)

**Every alert from the test session:** each FIRING email is followed by its OK (recovered) email.

![All alarm emails from the test session](docs/img/alarm-inbox.png)

Experiments spent ~14.6 min of real user downtime (~6.7% of the 216-min monthly budget).
External latency: p50 63 ms, p95 93 ms (99.4% < 300 ms) vs. ~9 ms measured on the box.

Postmortem: [2026-12-08 port block, no alert fired](docs/postmortems/2026-12-08-port-block.md)

## Security notes

- SSH only from one admin /32. The app runs as an unprivileged, hardened systemd service.
- The VM publishes metrics through an **instance principal**. The policy allows only
  `use metrics` in one compartment and one namespace.
- IMDSv1 is disabled (`are_legacy_imds_endpoints_disabled = true`).
- No credentials in the repo. CI runs gitleaks, checkov, tflint, and `terraform validate`.

## Limitations

- Single instance, single AD: no HA. Any host failure is an outage.
- The probe is inside the blast radius (see experiment 3).
- Synthetic traffic only. Results come from a short test session, not 30 days of users.
- Terraform state is local (fine for one operator, wrong for a team).
- Ansible is run by hand from one laptop, so nothing corrects drift between runs.

## Verify

```bash
curl http://<public_ip>:8080/         # 200, JSON with service, version, host, time
curl http://<public_ip>:8080/health   # 200, "status": "ok"
ansible-playbook -i ansible/inventory.ini ansible/playbook.yml   # re-run: changed=0
```

On the VM: `systemctl status reliability-app health-reporter.timer`, and
`journalctl -u health-reporter -n 5` should show `failed_metrics=0`.

## Clean up

```bash
cd terraform
terraform destroy
```

Then check in the console that Compute → Instances and Block Storage → Boot Volumes are empty.

## Run it yourself

- New to this? Start with [GETTING_STARTED.md](GETTING_STARTED.md), a plain-language overview.
- Ready to build: [docs/setup.md](docs/setup.md) has every command.

Cost: $0 if you stay on Always Free shapes and don't upgrade the account.
