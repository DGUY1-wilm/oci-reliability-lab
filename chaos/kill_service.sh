#!/usr/bin/env bash
# Crashes or stops the app on purpose.

# Experiment 1: kill the app process. Run ON the VM:  sudo bash kill_service.sh [crash|stop]
#   crash (default): SIGKILL every process in the unit. systemd should restart it
#                    within ~2 s (Restart=always, RestartSec=2).
#   stop:            clean 'systemctl stop'. systemd will NOT restart it, so the
#                    alarm + runbook path is exercised. Recover with:
#                    sudo systemctl start reliability-app
set -euo pipefail
MODE="${1:-crash}"
UNIT=reliability-app.service

echo "[$(date -u +%FT%TZ)] injecting failure: mode=$MODE"
case "$MODE" in
  crash) systemctl kill --signal=SIGKILL "$UNIT" ;;
  stop)  systemctl stop "$UNIT" ;;
  *) echo "usage: $0 [crash|stop]"; exit 2 ;;
esac

for _ in $(seq 1 10); do
  sleep 1
  printf '[%s] %s  ' "$(date -u +%T)" "$(systemctl is-active "$UNIT" || true)"
  curl -s -o /dev/null -w 'http=%{http_code}\n' --max-time 1 http://127.0.0.1:8080/health || echo "http=down"
done
echo "Restart count: $(systemctl show -p NRestarts --value "$UNIT")"
