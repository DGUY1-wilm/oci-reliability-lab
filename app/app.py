# The web app: a main page and a health check page.
"""OCI Reliability Lab - a deliberately small web service.

GET /        appends a visit record to local disk and returns JSON.
             (The disk write is a real dependency, so "disk full" causes real errors.)
GET /health  checks that the service can write to its data directory.
             200 = healthy, 503 = unhealthy. Used by the health reporter.

Runs under gunicorn as the unprivileged 'appsvc' user (see systemd unit).
Python 3.9 compatible (Oracle Linux 9 system Python).
"""

import datetime
import json
import os
import socket
import time
import uuid

from flask import Flask, jsonify

APP_VERSION = os.environ.get("APP_VERSION", "1.0.0")
DATA_DIR = os.environ.get("APP_DATA_DIR", "/var/lib/reliability-app")
VISITS_FILE = os.path.join(DATA_DIR, "visits.log")
STARTED_AT = time.time()

app = Flask(__name__)


def _utc_now() -> str:
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def _check_disk_write() -> dict:
    """Create, fsync, and delete a small NEW file (a new file needs new blocks,
    so this fails with ENOSPC when the filesystem is truly full)."""
    probe_path = os.path.join(DATA_DIR, f".healthcheck-{uuid.uuid4().hex}")
    try:
        with open(probe_path, "wb") as fh:
            fh.write(b"ok" * 2048)  # 4 KiB
            fh.flush()
            os.fsync(fh.fileno())
        return {"ok": True}
    except OSError as exc:
        return {"ok": False, "error": f"{type(exc).__name__}: {exc.strerror}"}
    finally:
        try:
            os.remove(probe_path)
        except OSError:
            pass


@app.get("/")
def index():
    record = {"ts": _utc_now(), "host": socket.gethostname()}
    try:
        with open(VISITS_FILE, "a") as fh:
            fh.write(json.dumps(record) + "\n")
    except OSError as exc:
        app.logger.error("visit write failed: %s", exc)
        return jsonify(error="storage unavailable"), 500
    return jsonify(
        service="oci-reliability-lab",
        version=APP_VERSION,
        host=socket.gethostname(),
        time=record["ts"],
    )


@app.get("/health")
def health():
    disk = _check_disk_write()
    healthy = disk["ok"]
    body = {
        "status": "ok" if healthy else "unhealthy",
        "version": APP_VERSION,
        "uptime_s": round(time.time() - STARTED_AT, 1),
        "checks": {"disk_write": disk},
    }
    return jsonify(body), (200 if healthy else 503)


if __name__ == "__main__":
    # Local dev only: APP_DATA_DIR=. python app.py
    app.run(host="127.0.0.1", port=8080)
