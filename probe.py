"""Repeat the fresh-connection timing with the same phases as the archived probe."""
import argparse
from datetime import datetime, timezone
import json
import os
import socket
import sys
import time

import psycopg
from psycopg.conninfo import conninfo_to_dict


def elapsed(start):
    return round((time.perf_counter() - start) * 1000, 1)


def measure(dsn, label):
    settings = conninfo_to_dict(dsn)
    hostname = settings.get("host", "")
    if not hostname or hostname.startswith("/") or "," in hostname:
        raise ValueError("provide one TCP hostname in the database URL")
    start = time.perf_counter()
    address = socket.getaddrinfo(hostname, settings.get("port", 5432),
                                 socket.AF_INET, socket.SOCK_STREAM)[0][4][0]
    dns = elapsed(start)
    start = time.perf_counter()
    with psycopg.connect(dsn, hostaddr=address, connect_timeout=60) as conn:
        connect = elapsed(start)
        start = time.perf_counter()
        conn.execute("SELECT 1").fetchone()
        first = elapsed(start)
        start = time.perf_counter()
        conn.execute("SELECT 1").fetchone()
        second = elapsed(start)
    return dict(provider=label, dns_ms=dns, connect_ms=connect, q1_ms=first,
                total_ms=round(dns + connect + first, 1), q2_ms=second)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("provider", choices=("neon", "floo"))
    parser.add_argument("--samples", type=int, default=3)
    args = parser.parse_args()
    dsn = os.getenv(args.provider.upper() + "_DATABASE_URL")
    if not dsn or args.samples < 1:
        parser.error("provide the selected provider's database URL and at least one sample")
    errors = 0
    for _ in range(args.samples):
        stamp = datetime.now(timezone.utc).isoformat()
        try:
            row = measure(dsn, args.provider)
        except (psycopg.Error, OSError, ValueError) as exc:
            errors += 1
            row = dict(provider=args.provider, error_type=type(exc).__name__)
        print(json.dumps(dict(start_utc=stamp, **row)), flush=True)
    return int(errors > 0)


if __name__ == "__main__":
    sys.exit(main())
