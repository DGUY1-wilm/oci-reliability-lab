#!/usr/bin/env bash
# Frees the disk space after the disk test.

# Recovery for experiment 2. Run ON the VM:  sudo bash cleanup_disk.sh
set -euo pipefail
rm -f /var/tmp/chaos-fill.bin /var/tmp/chaos-fill.bin.tail
sync
echo "[$(date -u +%FT%TZ)] recovered: $(df -h --output=pcent /var/lib/reliability-app | tail -1 | tr -d ' ') used"
curl -s --max-time 2 http://127.0.0.1:8080/health; echo
