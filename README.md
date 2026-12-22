# OCI Reliability Lab

A small Python web service on Oracle Cloud's **Always Free** tier, built to practice the
SRE loop: set a target, measure it, alert on it, break it on purpose, recover, and write it up.

**AI assistance:** built with help from Claude Code (code, scripts and documentation).
Every result here was measured on a real deployment.

## The problem

A small service on one server can crash, fill its disk or become unreachable, and nobody
knows until users complain. Building the server by hand also makes it slow and risky to
change or rebuild.

**What this project solves:**

- **Repeatable setup:** the infrastructure and server are built from code.
- **Automatic recovery:** the app restarts itself after a crash or a reboot.
- **Faster detection:** alarms email a person, with a link to the fix.
- **Proven by testing:** failures were caused on purpose and measured.

## Architecture

![Architecture: Terraform builds the infrastructure, Ansible configures the server, users reach the app through two firewalls, and a health reporter feeds alarms that email the operator](docs/img/architecture.png)

| Part | Job | Code |
|---|---|---|
| **Terraform** | Builds the network, server, permissions, alarms and budget alert | [`terraform/`](terraform/) |
| **Ansible** | Installs and configures the app on the server | [`ansible/playbook.yml`](ansible/playbook.yml) |
| **systemd** | Starts the app at boot, restarts it after a crash, runs the health check every 60 s | [`app/systemd/`](app/systemd/) |
| **Health reporter** | Checks `/health` and sends app health, latency and disk use to OCI Monitoring | [`app/health_reporter.py`](app/health_reporter.py) |

## Key decisions

- **Ansible on top of Terraform.** The first version set up the server with cloud-init,
  which only runs at first boot, so any app change meant replacing the server. Ansible
  applies changes in place and is safe to re-run.
- **Alarms wait before firing.** `app-unhealthy` waits 2 minutes, so a 3-second restart
  doesn't page anyone.
- **99.5% availability target, not 99.9%.** One server with no backup can't honestly
  promise more. See [targets and alerts](docs/slo-and-alerts.md).
- **No keys on the server.** It proves its identity to OCI with an instance principal.

## Test results

Full method and raw numbers: [docs/experiments.md](docs/experiments.md).

**First session, 2026-12-08.** *Time to detect* is from causing the failure to the alarm
firing. *Outage* is what users would see, checked from a laptop every 2 seconds. The same
number means the same test in both tables.

| # | Test | Detected by | Time to detect | Outage | Result |
|---|---|---|---|---|---|
| 1a | Crash the app (SIGKILL) | systemd | n/a | ~3 s, not seen from outside | Restarted by itself; no alert, as intended |
| 1b | Stop the app (`systemctl stop`) | app-unhealthy alarm | 4 m 18 s | 261 s | Alert email sent; healthy 6 s after a person started it |
| 2a | Fill the disk to 92% | disk-high alarm | 5 m 21 s | none | Early warning before users were affected |
| 2b | Fill the disk to 100% | app-unhealthy alarm | 5 m 10 s | none for users; health check failed for 314 s | Main page still worked; the alarm fired once more after recovery |
| 3 | Block port 8080 | **nothing** | not detected | 613 s | **Blind spot:** the check inside the server still said healthy |

### After moving to Ansible

**Second session, 2026-12-22 (UTC),** on a new server set up by Ansible. Details:
[docs/experiments.md](docs/experiments.md#second-session-ansible-configured-server).

| # | Test | Detected by | Time to detect | Outage | Result |
|---|---|---|---|---|---|
| 1a | Crash the app (SIGKILL) | systemd | n/a | ~3 s, not seen from outside | Restarted by itself; no alert, as intended |
| 1b | Stop the app (`systemctl stop`) | app-unhealthy alarm | ~5 m 45 s | 349 s | Alarm fired; healthy 2 s after it was started again |
| 4 | Reboot the server | **nothing** | not detected | 181 s | App and monitoring came back by themselves |
| 5 | Update the app to version 1.1.0 | n/a (planned) | n/a | ~7 s | Updated in place, without rebuilding the server |
| 6 | Run Ansible again with no edits | n/a (planned) | n/a | none | Nothing changed (`changed=0`); took 1 m 23 s |

### Alert evidence

**Experiment 1b:** the app was stopped at 22:57:57 UTC. The critical alert
email arrived about 4 minutes later, linking straight to the runbook section.

![app-unhealthy FIRING email](docs/img/alarm-app-unhealthy.png)

**Experiment 2a:** the disk-high warning fired at 92% full, before users were affected.

![disk-high FIRING email](docs/img/alarm-disk-high.png)

**Every alert from the test session:** each FIRING email is followed by its OK (recovered) email.

![All alarm emails from the test session](docs/img/alarm-inbox.png)

The 2026-12-08 experiments spent ~14.6 min of real user downtime (~6.7% of the 216-min monthly budget).
External latency: p50 63 ms, p95 93 ms (99.4% < 300 ms) vs. ~9 ms measured on the box.

## What monitoring missed

In experiment 3, port 8080 was blocked. Users were locked out for 613 seconds and **no
alarm fired**, because the health check runs on the server and never crosses the network
path users take. Access was restored, but the gap is still open. Closing it takes a check
from outside the server.

Full write-up: [postmortem](docs/postmortems/2026-12-08-port-block.md)

## Security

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

## Run it

**You need:** an OCI Always Free account with an API key, Terraform 1.5+, Ansible (on
Windows, run it from Ubuntu in WSL), and an SSH key. Every step is in
[docs/setup.md](docs/setup.md), including the settings files to fill in first.

```bash
# 1. Build the infrastructure (from terraform/)
terraform init
terraform apply

# 2. Configure the server (from the repo root)
ansible-playbook -i ansible/inventory.ini ansible/playbook.yml

# 3. Verify
curl http://<public_ip>:8080/health   # 200, "status": "ok"

# 4. Clean up (from terraform/)
terraform destroy
```

Running step 2 again should report `changed=0`. After cleanup, check in the console that
no instances or boot volumes are left. Cost is $0 on Always Free shapes.

## More

[Plain-language guide](GETTING_STARTED.md) ·
[Setup](docs/setup.md) ·
[Runbook](docs/runbook.md) ·
[Targets and alerts](docs/slo-and-alerts.md) ·
[Experiments](docs/experiments.md) ·
[Issues and fixes](docs/issues-and-fixes.md)
