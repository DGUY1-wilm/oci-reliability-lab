#!/usr/bin/env bash
# Fills the disk on purpose.

# Experiment 2: fill the filesystem that holds the app's data dir.
# Run ON the VM:  sudo bash fill_disk.sh [TARGET_PCT]
#   92  (default) -> crosses the 90% disk alarm, app should stay healthy
#   100           -> truly full; GET / and /health should start failing
#
# KEEP A SECOND SSH SESSION OPEN while this runs so you can always clean up.
# Cleanup:  sudo bash cleanup_disk.sh
set -euo pipefail
TARGET="${1:-92}"
FS_PATH=/var/lib/reliability-app
FILL=/var/tmp/chaos-fill.bin   # same filesystem as $FS_PATH on OL9 images

read -r SIZE USED AVAIL < <(df --output=size,used,avail -B1 "$FS_PATH" | tail -1)
echo "[$(date -u +%FT%TZ)] before: $(df -h --output=pcent "$FS_PATH" | tail -1 | tr -d ' ') used"

if [[ "$TARGET" -ge 100 ]]; then
  # Reserve-free fill: fallocate almost everything, then dd the rest until ENOSPC.
  fallocate -l $(( AVAIL - 64*1024*1024 )) "$FILL"
  dd if=/dev/zero of="${FILL}.tail" bs=1M count=128 status=none 2>/dev/null || true
else
  WANT=$(( SIZE * TARGET / 100 - USED ))
  if [[ "$WANT" -le 0 ]]; then echo "already above ${TARGET}%"; exit 0; fi
  fallocate -l "$WANT" "$FILL"
fi
sync
echo "[$(date -u +%FT%TZ)] after:  $(df -h --output=pcent "$FS_PATH" | tail -1 | tr -d ' ') used  (failure injected)"
curl -s --max-time 2 http://127.0.0.1:8080/health; echo
