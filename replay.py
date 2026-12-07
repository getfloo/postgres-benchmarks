"""Replay identical empty-queue polls on two dedicated Postgres endpoints."""
import argparse
import csv
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
import math
import os
from pathlib import Path
import sys
import time

import psycopg

QUERY = Path(__file__).with_name("poll.sql").read_text()
FIELDS = ("tick", "provider", "scheduled_utc", "start_lag_ms", "status",
          "connect_ms", "query_ms", "total_ms", "row_count", "error_type")


def poll(provider, dsn, tick, deadline, scheduled_utc):
    start = time.monotonic()
    row = dict(tick=tick, provider=provider, scheduled_utc=scheduled_utc,
               start_lag_ms=round((start - deadline) * 1000, 2), status="error")
    try:
        with psycopg.connect(dsn, connect_timeout=10, autocommit=True,
                             options="-c statement_timeout=10000 -c default_transaction_read_only=on") as conn:
            connected = time.monotonic()
            row["connect_ms"] = round((connected - start) * 1000, 2)
            result = conn.execute(QUERY).fetchall()
            finished = time.monotonic()
            row["query_ms"] = round((finished - connected) * 1000, 2)
            row["total_ms"] = round((finished - start) * 1000, 2)
            row["row_count"] = len(result)
            row["status"] = "ok" if not result else "unexpected_rows"
    except psycopg.Error as exc:
        row["error_type"] = type(exc).__name__  # Exception text can contain a DSN.
        row["total_ms"] = round((time.monotonic() - start) * 1000, 2)
    return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ticks", type=int, default=60)
    parser.add_argument("--interval", type=float, default=60, help="seconds between tick starts")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.ticks < 1 or not math.isfinite(args.interval) or args.interval <= 0:
        parser.error("ticks and interval must be positive and finite")
    endpoints = {name: os.getenv(name.upper() + "_DATABASE_URL") for name in ("neon", "floo")}
    if not all(endpoints.values()):
        parser.error("set NEON_DATABASE_URL and FLOO_DATABASE_URL")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    failures = 0
    with args.output.open("x", newline="") as file, ThreadPoolExecutor(max_workers=2) as pool:
        writer = csv.DictWriter(file, fieldnames=FIELDS)
        writer.writeheader()
        origin, wall = time.monotonic(), time.time()
        for tick in range(args.ticks):
            offset = tick * args.interval
            deadline = origin + offset
            stamp = datetime.fromtimestamp(wall + offset, timezone.utc).isoformat()
            time.sleep(max(0, deadline - time.monotonic()))
            if time.monotonic() >= deadline + args.interval:
                rows = [dict(tick=tick, provider=name, scheduled_utc=stamp, status="missed")
                        for name in endpoints]
            else:
                jobs = [pool.submit(poll, name, dsn, tick, deadline, stamp)
                        for name, dsn in endpoints.items()]
                rows = [job.result() for job in jobs]
            writer.writerows(rows)
            file.flush()
            failures += sum(row["status"] != "ok" for row in rows)
    print(f"{args.ticks} ticks per provider, {failures} unsuccessful observations")
    return int(failures > 0)


if __name__ == "__main__":
    sys.exit(main())
