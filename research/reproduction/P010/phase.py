#!/usr/bin/env python3
"""Aggregate one engine.log's FNX_PROF lines: decode phase means per T and prompt phase means per pass."""
import re, sys
from collections import defaultdict

prof = defaultdict(lambda: defaultdict(float)); n = defaultdict(float)
br = defaultdict(float); br_n = 0.0; rows = 0.0
prof_re = re.compile(r"fnx prof T=(\d+) n=(\d+) total ([\d.]+) ms:(.*)")
br_re = re.compile(r"fnx prof branje: (\d+) vrstic, ([\d.]+) ms, ([\d.]+) ms/vrstico:(.*)")
for line in open(sys.argv[1], errors="replace"):
    m = prof_re.search(line)
    if m:
        T, c = int(m.group(1)), int(m.group(2))
        n[T] += c
        for k, v in re.findall(r"([a-z+|]+) ([\d.]+)", m.group(4)):
            prof[T][k] += float(v) * c
        prof[T]["__total__"] += float(m.group(3)) * c
    m = br_re.search(line)
    if m:
        rows += int(m.group(1)); br["__total__"] += float(m.group(2)); br_n += 1
        for k, v in re.findall(r"([a-z+|]+) ([\d.]+)", m.group(4)):
            br[k] += float(v)
print("decode:")
for T in sorted(n):
    if n[T] < 50: continue
    d = prof[T]; tot = d["__total__"] / n[T]
    parts = sorted(((k, v / n[T]) for k, v in d.items() if not k.startswith("__")), key=lambda kv: -kv[1])
    print(f"  T={T} n={int(n[T])} total={tot:.2f} ms | " + " ".join(f"{k} {v:.2f} ({100*v/tot:.1f}%)" for k, v in parts))
if br_n:
    tot = br["__total__"] / br_n
    parts = sorted(((k, v / br_n) for k, v in br.items() if not k.startswith("__")), key=lambda kv: -kv[1])
    print(f"prompt: passes={int(br_n)} rows={int(rows)} total={tot:.0f} ms/pass ({tot/(rows/br_n):.3f} ms/row) | " +
          " ".join(f"{k} {v:.0f} ({100*v/tot:.1f}%)" for k, v in parts))
