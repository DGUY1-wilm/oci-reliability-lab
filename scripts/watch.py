#!/usr/bin/env python3
# Checks the app from outside and records when it goes down.
"""External, user's-eye-view watcher. Run on your laptop during experiments.

Polls a URL every --interval seconds, prints UP/DOWN transitions with UTC
timestamps, and writes every sample to a CSV. Stdlib only (works on Windows).

  python scripts/watch.py http://<IP>:8080/health --interval 2 --out results/exp1.csv

Outage duration = time between the DOWN transition and the next UP transition.
Press Ctrl+C to stop; a summary is printed.
"""

import argparse
import csv
import datetime
import os
import time
import urllib.error
import urllib.request


def check(url, timeout):
    start = time.monotonic()
    try:
        with urllib.request.urlopen(url, timeout=timeout) as resp:
            code = resp.status
    except urllib.error.HTTPError as exc:
        code = exc.code
    except (urllib.error.URLError, OSError):
        code = 0  # refused / timed out / unreachable
    return code, (time.monotonic() - start) * 1000.0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("url")
    ap.add_argument("--interval", type=float, default=2.0)
    ap.add_argument("--timeout", type=float, default=2.0)
    ap.add_argument("--out", default="results/watch.csv")
    args = ap.parse_args()

    os.makedirs(os.path.dirname(args.out) or ".", exist_ok=True)
    state, down_since, outages, samples, fails = None, None, [], 0, 0

    with open(args.out, "w", newline="") as fh:
        writer = csv.writer(fh)
        writer.writerow(["utc", "http_code", "latency_ms", "up"])
        print(f"watching {args.url} every {args.interval}s -> {args.out}")
        try:
            while True:
                now = datetime.datetime.now(datetime.timezone.utc)
                code, ms = check(args.url, args.timeout)
                up = code == 200
                samples += 1
                fails += 0 if up else 1
                writer.writerow([now.isoformat(timespec="seconds"), code, round(ms, 1), int(up)])
                fh.flush()

                if up != state:
                    stamp = now.strftime("%H:%M:%S")
                    if up and down_since is not None:
                        dur = (now - down_since).total_seconds()
                        outages.append(dur)
                        print(f"{stamp}Z  UP    (http {code}, {ms:.0f} ms)  outage lasted ~{dur:.0f}s")
                    elif up:
                        print(f"{stamp}Z  UP    (http {code}, {ms:.0f} ms)")
                    else:
                        down_since = now
                        print("{}Z  DOWN  (http {})".format(stamp, code or "no response"))
                    state = up
                time.sleep(args.interval)
        except KeyboardInterrupt:
            pass

    avail = 100.0 * (samples - fails) / samples if samples else 0.0
    print("\nsamples={} failed={} availability={:.2f}% outages={}".format(
        samples, fails, avail, [f"{o:.0f}s" for o in outages]))


if __name__ == "__main__":
    main()
