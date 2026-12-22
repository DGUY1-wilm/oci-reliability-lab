#!/usr/bin/env python3
# Checks the app's health and sends the results to Oracle.
"""Probe the local app once and publish custom metrics to OCI Monitoring.

Run every 60 s by health-reporter.timer. Authenticates with an INSTANCE
PRINCIPAL (no API keys on the VM). Publishes to namespace 'reliability_lab':

  app_health      1 if GET /health returned 200 within 2 s, else 0
  app_latency_ms  probe round-trip time (only when healthy)
  disk_used_pct   % used on the filesystem holding the app's data dir

KNOWN LIMITATION (by design, discussed in the postmortem): this probe runs ON
the instance, so it cannot see network-path failures such as a security list
change. It also samples once a minute, so outages shorter than ~1 min can be
missed entirely.
"""

import datetime
import json
import os
import shutil
import sys
import time
import urllib.error
import urllib.request

import oci

NAMESPACE = "reliability_lab"
APP_URL = "http://127.0.0.1:8080/health"
DATA_DIR = os.environ.get("APP_DATA_DIR", "/var/lib/reliability-app")
IMDS_URL = "http://169.254.169.254/opc/v2/instance/"


def instance_metadata() -> dict:
    req = urllib.request.Request(IMDS_URL, headers={"Authorization": "Bearer Oracle"})
    with urllib.request.urlopen(req, timeout=5) as resp:
        return json.load(resp)


def probe_app():
    """Return (healthy, latency_ms)."""
    start = time.monotonic()
    try:
        with urllib.request.urlopen(APP_URL, timeout=2) as resp:
            healthy = resp.status == 200
    except (urllib.error.URLError, OSError):
        # HTTPError (503), connection refused, and timeouts all land here.
        healthy = False
    return healthy, (time.monotonic() - start) * 1000.0


def disk_used_pct() -> float:
    path = DATA_DIR if os.path.isdir(DATA_DIR) else "/"
    usage = shutil.disk_usage(path)
    return usage.used / usage.total * 100.0


def main() -> int:
    md = instance_metadata()
    region = md["canonicalRegionName"]
    compartment_id = md["compartmentId"]
    dimensions = {"resourceId": md["id"], "instance": md["displayName"]}

    healthy, latency_ms = probe_app()
    disk_pct = disk_used_pct()
    now = datetime.datetime.now(datetime.timezone.utc)

    def metric(name, value):
        return oci.monitoring.models.MetricDataDetails(
            namespace=NAMESPACE,
            compartment_id=compartment_id,
            name=name,
            dimensions=dimensions,
            datapoints=[oci.monitoring.models.Datapoint(timestamp=now, value=float(value))],
        )

    metrics = [metric("app_health", 1 if healthy else 0), metric("disk_used_pct", disk_pct)]
    if healthy:
        metrics.append(metric("app_latency_ms", latency_ms))

    signer = oci.auth.signers.InstancePrincipalsSecurityTokenSigner()
    client = oci.monitoring.MonitoringClient(
        config={},
        signer=signer,
        # Metric POSTs go to the telemetry-INGESTION endpoint, not telemetry.
        service_endpoint=f"https://telemetry-ingestion.{region}.oraclecloud.com",
    )
    resp = client.post_metric_data(
        oci.monitoring.models.PostMetricDataDetails(metric_data=metrics)
    )

    print(
        f"health={int(healthy)} latency_ms={latency_ms:.1f} disk_used_pct={disk_pct:.1f} failed_metrics={resp.data.failed_metrics_count}"
    )
    return 0 if resp.data.failed_metrics_count == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
