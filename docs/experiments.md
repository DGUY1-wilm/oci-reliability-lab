# Failure experiments

I broke the lab on purpose to see what would recover, what would alert, and what would be missed.

## How it was measured

- **Outage:** what users would see. A laptop checked `/health` every 2 seconds with [`watch.py`](../scripts/watch.py).
- **Time to detect:** from causing the failure to the alarm firing. Alarms were checked every 15 seconds.
- **Before each failure test:** the app was up and the alarms were OK. The exception is 2b, which
  started right after 2a, while the disk alarm was still on.

The same number means the same test in both sessions.

## First session: 2026-12-08

### What I expected

These predictions were written before the tests.

| # | Test | Prediction | Was it right? |
|---|---|---|---|
| 1a | Crash the app | Back in 2–3 seconds, no alarm | Yes |
| 1b | Stop the app | Stays down, alarm in 3–4 minutes | Yes, but slightly slower |
| 2a | Fill the disk to 92% | Disk alarm in 1–2 minutes, app stays healthy | Partly: the alarm took over 5 minutes |
| 2b | Fill the disk to 100% | Both pages fail and the alarm fires | Partly: the main page kept working |
| 3 | Block port 8080 | Users locked out, no alarm | Yes |

### What happened

| # | Started (UTC) | Alarm fired | Time to detect | Outage |
|---|---|---|---|---|
| 1a | 22:57:41 | none | n/a, fixed itself | ~3 s, not seen from outside |
| 1b | 22:57:57 | 23:02:15 app-unhealthy | 4 m 18 s | 261 s |
| 2a | 23:07:24 | 23:12:45 disk-high | 5 m 21 s | none |
| 2b | 23:12:57 | 23:18:07 app-unhealthy | 5 m 10 s | none for users; health check failed for 314 s |
| 3 | 23:24:01 | **none** | not detected | 613 s |

### What I learned

- **1a: small crashes fix themselves.** systemd restarted the app before the outside check noticed.
- **1b: detection takes about 4 minutes.** The check runs once a minute, the alarm waits 2 minutes,
  and OCI takes time to evaluate it. Recovery took 6 seconds once a person started the app.
- **2a: the early warning worked.** The disk alarm fired before users were affected.
- **2b: "unhealthy" doesn't always mean users are affected.** The health check needs to create a new file,
  which failed. The main page adds to an existing file, which still worked. The alarm also fired
  a second time after recovery, sending two extra emails.
- **3: monitoring has a blind spot.** The health check runs on the server, so it can't see network
  problems. See the [postmortem](postmortems/2026-12-08-port-block.md).

Two alarms also fired outside the tests. `cpu-high` fired while the server was being set up.
`latency-high` fired once after testing ended, and its cause wasn't investigated.

**Response time from the laptop:** half of requests took 63 ms or less, and 95% took 93 ms or less.
On the server itself it was about 9 ms.

**Downtime used:** tests 1b and 3 caused about 14.6 minutes of real downtime, or 6.7% of the 216 minutes
allowed per month.

## Second session: Ansible-configured server

Run on 2026-12-22 (UTC) on a new server set up by Ansible. No predictions were written for this session.

| # | Test | Result | Time to detect | Outage |
|---|---|---|---|---|
| 1a | Crash the app | Back in ~3 s, no alarm | n/a, fixed itself | not seen from outside |
| 1b | Stop the app | Alarm fired; healthy 2 s after it was started again | ~5 m 45 s | 349 s |
| 4 | Reboot the server | App and monitoring came back by themselves | **not detected** | 181 s |
| 5 | Update the app to 1.1.0 | Updated in place | n/a, planned | ~7 s |
| 6 | Run Ansible again with no edits | Nothing changed (`changed=0`) in 1 m 23 s | n/a, planned | none |

The first full Ansible run took 10 m 05 s.

### What I learned

- **4: a reboot can go unnoticed.** The health reporter was down too, so no data arrived. The missing-data
  alarm waits 5 minutes, and the server was back in 3.
- **5: updates still cause a few seconds of downtime.** Avoiding that takes a second server.
- **1b: detection was slower this time.** The server reported the failure every minute, so the extra time
  was in OCI's alarm evaluation.
- **The laptop's clock was about 6 seconds ahead of the server's.** Outage times aren't affected, but
  time to detect could be off by a few seconds.

## Raw data

- **First session:** [all outside checks](../results/run1-2026-12-08/watch-all.csv) ·
  [up/down summary](../results/run1-2026-12-08/watch-all.log) ·
  [alarm history](../results/run1-2026-12-08/alarm-transitions.log)
- **Second session:** [all outside checks](../results/run2-2026-12-22/watch-all.csv) ·
  [Ansible runs](../results/run2-2026-12-22/ansible-runs.log) ·
  [reboot](../results/run2-2026-12-22/reboot-test.log) ·
  [crash and stop](../results/run2-2026-12-22/recovery-tests.log)

## Alarm emails from the first session

**App stopped (1b):**

![app-unhealthy alarm email](img/alarm-app-unhealthy.png)

**Disk at 92% (2a):**

![disk-high alarm email](img/alarm-disk-high.png)

**Every alarm email from the session:**

![inbox showing all alarm emails](img/alarm-inbox.png)
