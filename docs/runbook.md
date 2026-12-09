# Runbook

Every alarm email links to a section here. The general order is:
**acknowledge → check user impact → mitigate → find cause → verify → write it down.**

Mitigate first and investigate later. Restoring service comes before understanding it.

Quick access:
```bash
ssh -i ~/.ssh/oci_lab opc@<public_ip>
```
Common commands used below:
```bash
systemctl status reliability-app health-reporter.timer
journalctl -u reliability-app --since "15 min ago" --no-pager
journalctl -u health-reporter -n 20 --no-pager
curl -s -w ' http=%{http_code} t=%{time_total}s\n' http://127.0.0.1:8080/health
```

---

## AppUnhealthy
*`app_health` < 1 for 2 minutes. Users are likely seeing errors.*

1. **Impact:** from your laptop, run `curl http://<ip>:8080/health`. Failing from outside too means users are affected.
2. **Is the process up?** `systemctl status reliability-app`
   - `inactive (dead)`: someone stopped it. `sudo systemctl start reliability-app`.
   - `failed` with "start request repeated too quickly": crash loop (StartLimitBurst hit).
     Check `journalctl -u reliability-app -n 50` for the traceback. Fix the cause, then
     `sudo systemctl reset-failed reliability-app && sudo systemctl start reliability-app`.
   - `active` but `/health` returns 503: read the JSON. `disk_write.ok=false` means go to [DiskHigh](#diskhigh).
3. **Port listening?** `sudo ss -ltnp | grep 8080`
4. **Resources:** `df -h /`, `free -m`, `uptime`, `top -o %CPU`.
5. **Verify:** `/health` returns 200 locally and externally, and the alarm returns to OK (allow 2–3 min).

## HeartbeatMissing
*No `app_health` datapoints for 5 minutes. Could be a dead VM or a broken monitoring pipeline.*

1. Can you SSH in? If not: Console → Compute → instance state. If it's stopped, start it.
   If it's hung, reboot from the console. Check for any OCI service notices.
2. If you can: `systemctl status health-reporter.timer` and `journalctl -u health-reporter -n 20`.
   - `NotAuthorizedOrNotFound`: the dynamic group or policy changed. Check `terraform plan`.
   - Timeout reaching `telemetry-ingestion`: outbound path problem (route table, egress rule).
3. Keep in mind the app may be fine. This alarm means **we're not getting monitoring data**, which needs fixing either way.

## LatencyHigh
*p95 probe latency over 300 ms for 5 minutes.*

1. `uptime` and `top`: CPU saturation? See [CpuHigh](#cpuhigh).
2. `iostat -x 1 5` (sysstat) or `vmstat 1 5`: high `wa` means disk I/O pressure.
3. `journalctl -u reliability-app | tail`: worker timeouts or restarts?
4. Mitigate: `sudo systemctl restart reliability-app` only if a single process is clearly the problem. Note it in the timeline.

## DiskHigh
*Root filesystem over 90%. Early warning: users aren't affected yet, but will be when it hits 100%.*

1. `df -h /` and `sudo du -xh / --max-depth=2 2>/dev/null | sort -h | tail -15`
2. Usual suspects: `/var/tmp` (chaos fill file), `/var/log/journal`, `/var/lib/reliability-app/visits.log`.
3. Mitigate:
   - Chaos test leftovers: `sudo bash cleanup_disk.sh`
   - Journal: `sudo journalctl --vacuum-size=200M`
   - App data: rotate or truncate `visits.log` (it's demo data)
4. Verify `df -h /` is under 85% and the alarm clears. If the app went unhealthy, confirm `/health` is back to 200.
5. Follow-up: work out why it grew, and whether it needs log rotation or a size cap.

## CpuHigh
*CPU over 80% for 5 minutes.*

1. `top -o %CPU` / `ps aux --sort=-%cpu | head`: which process?
2. If it's gunicorn: check request rate in the access log (`journalctl -u reliability-app --since "10 min ago" | wc -l`).
3. If it's unexpected (crypto miner, unknown binary): **treat it as a security incident**. Don't just kill it.
   Snapshot the boot volume, capture `ps`/`ss -tnp`/`last`, then isolate (security list).
4. A1 Always Free has a hard cap (4 OCPU total). Scaling up is limited, so look at efficiency first.

## Site down, but every alarm is green
*Known blind spot: the probe runs on the instance, so network-path failures don't show up.*

1. Run `curl` from outside (laptop, phone hotspot) to confirm.
2. From the VM, `curl 127.0.0.1:8080/health`. If that works, the app is fine and the path is broken.
3. Walk the path from the outside in: security list ingress for 8080 → route table → internet gateway enabled →
   `sudo firewall-cmd --list-ports` → public IP unchanged?
4. Check recent changes: `terraform plan` (drift?), OCI Audit log for `UpdateSecurityList`.
5. Mitigate: `terraform apply` the known-good config.
