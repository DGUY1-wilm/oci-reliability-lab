# Failure experiments

## Method

- **Inject time (T0):** UTC time printed by the chaos script or Terraform.
- **User-visible down/up:** from `scripts/watch.py` (runs on a laptop, polls every 2 s).
- **Alarm fired:** first time alarm status showed FIRING (polled every 15 s via the
  OCI API; the same transition is in Console → Alarm → history).
- **TTD (time to detect)** = alarm fired − T0 (or "self-healed" / "not detected").
- **Outage** = first UP in watch.py − first DOWN.
- Before each run: all alarms OK, `watch.py` running, a second SSH session open.

```powershell
python scripts\watch.py http://<IP>:8080/health --out results\watch.csv
```

## Hypotheses (written before running)

| # | Failure | Hypothesis |
|---|---|---|
| 1a | `sudo bash kill_service.sh crash` | systemd restarts in ~2–3 s. watch.py shows a blip or nothing. No alarm (2-min pending). |
| 1b | `sudo bash kill_service.sh stop` | Stays down. app-unhealthy fires ~3–4 min after T0 (≤1 min probe + 2 min pending + delivery). Recovery is manual. |
| 2a | `sudo bash fill_disk.sh 92` | disk-high fires in ~1–2 min. App stays healthy. |
| 2b | `sudo bash fill_disk.sh 100` | `/` and `/health` fail. app-unhealthy fires. Cleanup restores service without restarting the app. |
| 3 | `terraform apply -var app_port_open=false` | Users see a total outage. **No alarm fires** (probe uses 127.0.0.1). |

## Results

Run on 2026-12-08 against `VM.Standard.E2.1.Micro` (1 GB + 2 GB swap), Ashburn AD-2.
"Alarm fired" = first time a poller (`list_alarms_status` every 15 s) saw FIRING.
Raw data: [`watch-all.csv`](../results/run1-2026-12-08/watch-all.csv),
[`watch-all.log`](../results/run1-2026-12-08/watch-all.log),
[`alarm-transitions.log`](../results/run1-2026-12-08/alarm-transitions.log).

| # | T0 (UTC) | First DOWN (external) | Alarm fired | First UP | TTD | Outage | Matched hypothesis? |
|---|---|---|---|---|---|---|---|
| 1a | 22:57:41 | not seen | none | n/a | self-healed | ~3 s (on-box curl) | Yes |
| 1b | 22:57:57 | 22:58:01 | 23:02:15 app-unhealthy | 23:02:22 | 4 m 18 s | 261 s | Yes, at the slow end |
| 2a | 23:07:24 | none | 23:12:45 disk-high | n/a | 5 m 21 s | 0 | Yes |
| 2b | 23:12:57 | 23:13:00 (`/health` 503) | 23:18:07 app-unhealthy | 23:18:14 | 5 m 10 s | 314 s of failing health check; `GET /` stayed 200 | Partly |
| 3  | 23:24:01 | 23:24:03 | **none in 10 min** | 23:34:16 | not detected | 613 s | Yes |

## Observations

- **1a: too fast to see.** systemd restarted gunicorn about 3 s after SIGKILL
  (`NRestarts` = 1). The 2 s external poller never recorded a failure. Users would
  barely notice, and no alarm fired, as designed.
- **1b: detection took about 4 minutes.** The 60 s probe interval, the 2 min pending
  duration, and alarm evaluation lag add up. Recovery took 6 s once a human acted
  (`systemctl start`). The alarm took about 5 more minutes to return to OK.
- **2a: the cause-based alert did its job.** disk-high fired at 92% with zero user impact.
  That's the early warning that buys time before an outage.
- **2b: the health check is stricter than the user path.** At 100% the health check
  (create a new file) failed with `ENOSPC`, but `GET /` (append to an existing file)
  kept returning 200, both on the box and from outside. The health check reported a
  5-minute outage that users didn't actually see yet. SSH still worked at 100%. Cleanup
  restored health in about 4 s with no app restart.
- **Alarm flapped after 2b recovery.** app-unhealthy went OK (23:21:27) → FIRING (23:22:30)
  → OK (23:23:16), well after recovery. That's late or averaged datapoints in the
  evaluation window. It cost two extra emails.
- **3: the monitoring blind spot was confirmed.** Removing the 8080 ingress rule took
  effect within about 2 s. Users had a 10-minute total outage. `app_health` stayed at 1 and
  no alarm fired. See the [postmortem](postmortems/2026-12-08-port-block.md).
- **Two alerts fired outside the experiments.** cpu-high fired at 22:53 UTC while
  cloud-init was installing Python packages on the 1 GB micro shape (cleared at
  22:54). latency-high fired at 23:43 UTC, nine minutes after the last experiment
  ended, and cleared at 23:44. Its cause wasn't investigated; on a 1 GB instance,
  background OS jobs or swapping are likely candidates.
- **External latency** (laptop → Ashburn, successful samples, 860 samples overall):
  p50 63 ms, p95 93 ms, 99.4% under 300 ms. The on-box probe measured about 9 ms. The gap is the network path, which the latency SLI doesn't currently see.
- **Error budget spent by experiments:** 1b + 3 = 874 s (~14.6 min) of real user-facing
  downtime, about **6.7% of the 216-minute monthly budget**. Counting 2b's failing health
  check too gives about 19.8 min (9.2%).

## Second session: Ansible-configured server

Run on 2026-12-22 (UTC) on a freshly built `VM.Standard.E2.1.Micro` configured by
`ansible/playbook.yml`. No hypotheses were written down beforehand for this session.
Raw data: [`ansible-runs.log`](../results/run2-2026-12-22/ansible-runs.log),
[`reboot-test.log`](../results/run2-2026-12-22/reboot-test.log),
[`recovery-tests.log`](../results/run2-2026-12-22/recovery-tests.log),
[`watch-all.csv`](../results/run2-2026-12-22/watch-all.csv).

| Test | Result | External outage |
|---|---|---|
| First complete playbook run | ok=15, changed=12, failed=0 in 10 m 05 s | n/a |
| Second run, nothing changed | **changed=0** in 1 m 23 s | none |
| Version bump 1.0.0 → 1.1.0 in place | changed=2 (unit file, app restart) | ~7 s |
| `sudo reboot` | App and reporter came back with no manual step | 181 s |
| SIGKILL | systemd restarted it in ~3 s, no alarm | not seen |
| `systemctl stop` | app-unhealthy FIRING after ~5 m 45 s; healthy 2 s after `systemctl start` | 349 s |

- **In-place updates still cost a restart.** With one instance, shipping a change means
  a few seconds of downtime. Avoiding it would take a second instance behind a load balancer.
- **The reboot raised no alarm** in the 5 minutes after the VM came back, even though users
  were down for 3 minutes. The reporter was down too, so the metric was missing instead
  of 0, and `heartbeat-missing` waits 5 minutes.
- **Detection was slower than the first session** (~5 m 45 s against 4 m 18 s). The
  reporter had sent `app_health=0` every minute since the stop, so the extra delay was in
  alarm evaluation, not in the probe.
- **Clock skew:** the laptop ran ~6 s ahead of the VM. Outages use one clock. Detection
  time compares both, so it's accurate to within several seconds.

## Alert emails

| Experiment | Alert | Screenshot |
|---|---|---|
| 1b: app stopped | app-unhealthy FIRING (CRITICAL) | ![app-unhealthy](img/alarm-app-unhealthy.png) |
| 2a: disk 92% | disk-high FIRING (WARNING) | ![disk-high](img/alarm-disk-high.png) |
| All | Every FIRING/OK email from the session | ![inbox](img/alarm-inbox.png) |
