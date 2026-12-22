# Runbook

What to do when an alarm fires. Every alarm email links to its section here.

**Always in this order:** check if users are affected → get it working → find the cause → write it down.

**Log in to the server:** `ssh -i ~/.ssh/oci_lab opc@<public_ip>`

**Check the app:** `curl http://<public_ip>:8080/health` from your laptop. It should say `"status":"ok"`.

| Alarm | What it means | Users affected? |
|---|---|---|
| [AppUnhealthy](#appunhealthy) | The app is down or failing its health check | Probably |
| [HeartbeatMissing](#heartbeatmissing) | No health data is arriving | Maybe |
| [LatencyHigh](#latencyhigh) | The app is slow | Slightly |
| [DiskHigh](#diskhigh) | The disk is almost full | Not yet |
| [CpuHigh](#cpuhigh) | The processor is overloaded | Maybe |
| [No alarm, but the site is down](#site-down-but-every-alarm-is-green) | Probably the network | Yes |

## AppUnhealthy

*The health check has failed for 2 minutes.*

1. See what state the app is in: `systemctl status reliability-app`

   | State | What to do |
   |---|---|
   | `inactive` | Someone stopped it. Start it: `sudo systemctl start reliability-app` |
   | `failed` | It keeps crashing. Read the error with `journalctl -u reliability-app -n 50`, fix it, run `sudo systemctl reset-failed reliability-app`, then start it |
   | `active` | It's running but broken. If `/health` shows a disk error, go to [DiskHigh](#diskhigh) |

2. Confirm `/health` says ok from your laptop. The alarm can take about 5 minutes to clear.

## HeartbeatMissing

*No health data for 5 minutes. The app may be fine, but nobody can tell.*

1. Try to log in to the server.
   - **Can't log in:** open the OCI console and check the server. Start it if it's stopped, or reboot it if it's stuck.
   - **Can log in:** check the health reporter with `systemctl status health-reporter.timer` and `journalctl -u health-reporter -n 20`.
2. Look for the error in that log:
   - `NotAuthorizedOrNotFound`: the server lost its permission to send data. Run `terraform plan` to see what changed.
   - A timeout: the server can't reach Oracle. Check the network's outbound rules.

## LatencyHigh

*The app has been slower than 300 ms for 5 minutes.*

1. Run `top` to see if something is using the processor. If so, go to [CpuHigh](#cpuhigh).
2. Run `vmstat 1 5`. A high `wa` number means the disk is the bottleneck.
3. Check the app's log for errors: `journalctl -u reliability-app -n 50`
4. Restart the app only if the app itself is clearly the cause: `sudo systemctl restart reliability-app`

## DiskHigh

*The disk is over 90% full. Users are fine for now, but the app can fail at 100%.*

1. See how full it is: `df -h /`
2. Find what's using the space: `sudo du -xh / --max-depth=2 2>/dev/null | sort -h | tail -15`
3. Free up space:
   - Left over from a disk test: `sudo rm -f /var/tmp/chaos-fill.bin /var/tmp/chaos-fill.bin.tail`
   - System logs: `sudo journalctl --vacuum-size=200M`
   - The app's visit log (demo data only): `sudo truncate -s 0 /var/lib/reliability-app/visits.log`
4. Confirm the disk is under 85% and `/health` says ok.

## CpuHigh

*The processor has been over 80% for 5 minutes.*

1. Find the program using it: `top -o %CPU`
2. **If it's the app (gunicorn):** see if it's getting a lot of requests with `journalctl -u reliability-app --since "10 min ago" | wc -l`
3. **If you don't recognize it:** treat it as a security incident. Don't just stop it. Back up the disk, save the list of running programs and connections, then cut off the server's network access.

## Site down, but every alarm is green

*The health check runs on the server, so it can't see network problems.*

1. Confirm the site is down from your laptop or phone.
2. On the server, run `curl http://127.0.0.1:8080/health`. If that works, the app is fine and the network is the problem.
3. Run `terraform plan` to see if a firewall or network setting changed.
4. If it did, run `terraform apply` to put it back.
5. If nothing changed, check the server's own firewall with `sudo firewall-cmd --list-ports`. It should list `8080/tcp`.
