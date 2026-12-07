"""Generate the published tables, or summarize the output of replay.py."""
import argparse
import csv
from collections import defaultdict
from math import ceil
from pathlib import Path
from statistics import median

DATA = Path(__file__).with_name("data")


def read_rows(path):
    with path.open(newline="") as file:
        return list(csv.DictReader(file))


def historical():
    costs = {r["provider"]: float(r["approx_monthly_database_usd"])
             for r in read_rows(DATA / "reported-costs.csv")}
    before, after = costs["neon"], costs["floo"]
    print(f"Reported monthly database bill: about ${before:g} → ${after:g} "
          f"(about ${before-after:g} less per month, {100*(1-after/before):.0f}%).\n")
    print("| Probe | Provider | n | Median connect + first query (ms) | All observations (ms) |")
    print("| --- | --- | ---: | ---: | --- |")
    groups = defaultdict(list)
    for row in read_rows(DATA / "connection-probes.csv"):
        groups[(row["case"], row["provider"])].append(float(row["total_ms"]))
    for (case, provider), values in groups.items():
        samples = ", ".join(f"{v:.1f}" for v in values)
        print(f"| {case} | {provider} | {len(values)} | {median(values):.1f} | {samples} |")


def replay(path):
    groups = defaultdict(list)
    for row in read_rows(path):
        groups[row["provider"]].append(row)
    if not groups:
        raise ValueError("no replay observations")
    print("| Provider | Recorded ticks | OK | Errors / unexpected / missed | Median (ms) | p95 (ms) |")
    print("| --- | ---: | ---: | --- | ---: | ---: |")
    for provider, rows in groups.items():
        oks = sorted(float(r["total_ms"]) for r in rows if r["status"] == "ok")
        counts = " / ".join(str(sum(r["status"] == s for r in rows))
                            for s in ("error", "unexpected_rows", "missed"))
        p50 = f"{median(oks):.1f}" if oks else "n/a"
        p95 = f"{oks[ceil(.95*len(oks))-1]:.1f}" if len(oks) >= 20 else "n/a"
        print(f"| {provider} | {len(rows)} | {len(oks)} | {counts} | {p50} | {p95} |")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("replay_csv", type=Path, nargs="?")
    args = parser.parse_args()
    if args.replay_csv:
        replay(args.replay_csv)
    else:
        historical()
