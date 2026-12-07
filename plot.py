"""Render measured client latency for every archived connection probe."""
import csv
from collections import defaultdict
from pathlib import Path
from statistics import median

import matplotlib
matplotlib.use("Agg")
from matplotlib import pyplot as plt

root = Path(__file__).parent
groups = defaultdict(list)
with (root / "data/connection-probes.csv").open() as file:
    for row in csv.DictReader(file):
        groups[(row["case"], row["provider"])].append(float(row["total_ms"]))

fig, ax = plt.subplots(figsize=(8.2, 3.9), layout="constrained")
labels = []
for i, ((case, provider), values) in enumerate(groups.items()):
    label = {"hyb-idle-30s": "30 s idle", "hyb-hold-60s": "60 s held",
             "neon-idle-7min": "7 min idle", "hyb-idle-13min": "13 min idle",
             "warm": "warm"}[case]
    labels.append(f"{provider} · {label}")
    for j, value in enumerate(values):
        ax.scatter(value, i + (j - 1) * 0.12, color="#136462", s=33, zorder=3)
    ax.plot([median(values)] * 2, [i - 0.23, i + 0.23], color="#292827", lw=2)
ax.set_yticks(range(len(labels)), labels)
ax.invert_yaxis()
ax.set_xlim(left=0)
ax.set_xlabel("DNS + connect + first SELECT 1 (ms)")
ax.set_title("Three connections per condition", loc="left")
ax.grid(axis="x", alpha=0.2)
ax.spines[["top", "right", "left"]].set_visible(False)
fig.savefig(root / "data/connection-latency.png", dpi=170)
