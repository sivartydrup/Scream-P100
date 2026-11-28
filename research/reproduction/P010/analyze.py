#!/usr/bin/env python3
"""P010 summary: FNX_PROF overhead (3 pairs) and phase shares from engine logs."""
import json, re, statistics, sys
from collections import defaultdict
from pathlib import Path

A = Path(sys.argv[1] if len(sys.argv) > 1 else "/home/trav/p100-research/artifacts/P010")
PAIRS = [("pair-01/off", "pair-02/on"), ("pair-04/off", "pair-03/on"), ("pair-05/off", "pair-06/on")]
METRICS = [("fresh", lambda d: d["fresh"]["tok_s"]),
           ("edit_py", lambda d: d["edit"]["py"]),
           ("edit_md", lambda d: d["edit"]["md"]),
           ("long_read", lambda d: d["long"]["read_tok_s"]),
           ("long_write", lambda d: d["long"]["write_tok_s"])]
for k in ("6000", "12000", "18000", "24000", "36000", "48000", "72000"):
    METRICS.append(("medium_" + k, lambda d, k=k: d["medium"][k]["tok_s"]))

print("== instrumentation overhead (on vs off, 3 pairs)")
print(f"{'metric':<14}{'off med':>9}{'on med':>9}{'delta%':>9}{'pairs':>7}")
for name, f in METRICS:
    off, on, deltas = [], [], []
    for a, b in PAIRS:
        try:
            da = json.loads((A / a / "bench.json").read_text())
            db = json.loads((A / b / "bench.json").read_text())
        except FileNotFoundError:
            continue
        va, vb = f(da), f(db)
        off.append(va); on.append(vb); deltas.append((vb / va - 1) * 100)
    if deltas:
        print(f"{name:<14}{statistics.median(off):>9.2f}{statistics.median(on):>9.2f}"
              f"{statistics.median(deltas):>+9.2f}{len(deltas):>7}")

prof_re = re.compile(r"fnx prof T=(\d+) n=(\d+) total ([\d.]+) ms:(.*)")
br_re = re.compile(r"fnx prof branje: (\d+) vrstic, ([\d.]+) ms, ([\d.]+) ms/vrstico:(.*)")
prof = defaultdict(lambda: defaultdict(float))
prof_n = defaultdict(float)
br = defaultdict(float)
br_n = 0.0
round_re = re.compile(r"a round: verify ([\d.]+) ms \(gpu ([\d.]+), embed ([\d.]+), launch ([\d.]+)\), draft ([\d.]+) ms.*?major faults ([\d.]+)")
rounds = defaultdict(list)
for log in A.glob("pair-0*/*/engine.log"):
    arm = "on" if log.parent.name == "on" else "off"
    for line in log.read_text(errors="replace").splitlines():
        m = prof_re.search(line)
        if m:
            T, n, total = int(m.group(1)), int(m.group(2)), float(m.group(3))
            prof_n[(arm, T)] += n
            for k, v in re.findall(r"([a-z+|]+) ([\d.]+)", m.group(4)):
                prof[(arm, T)][k] += float(v) * n
            prof[(arm, T)]["__total__"] += total * n
        m = br_re.search(line)
        if m:
            rows, ms = int(m.group(1)), float(m.group(2))
            br["__rows__"] += rows; br["__total__"] += ms; br_n += 1
            for k, v in re.findall(r"([a-z+|]+) ([\d.]+)", m.group(4)):
                br[k] += float(v)
        m = round_re.search(line)
        if m:
            rounds[arm].append([float(x) for x in m.groups()])

print("\n== decode phase shares per window, mean ms (FNX_PROF=1 arms)")
for T in sorted({t for (a, t) in prof_n if a == "on"}):
    n = prof_n[("on", T)]
    if n < 100: continue
    d = prof[("on", T)]
    tot = d["__total__"] / n
    parts = sorted(((k, v / n) for k, v in d.items() if not k.startswith("__")), key=lambda kv: -kv[1])
    print(f"T={T:<3} n={int(n):<6} total {tot:6.2f} ms | " +
          " ".join(f"{k} {v:.2f} ({100*v/tot:.0f}%)" for k, v in parts[:10]))

print("\n== prompt phase shares, mean ms per pass (FNX_PROF=1 arms)")
if br_n:
    tot = br["__total__"] / br_n
    parts = sorted(((k, v / br_n) for k, v in br.items() if not k.startswith("__")), key=lambda kv: -kv[1])
    print(f"passes={int(br_n)} rows={int(br['__rows__'])} total {tot:.0f} ms/pass | " +
          " ".join(f"{k} {v:.0f} ({100*v/tot:.0f}%)" for k, v in parts))
    print(f"rows/pass={br['__rows__']/br_n:.0f}, ms/row={tot/(br['__rows__']/br_n):.3f}")

print("\n== decode round components (engine log), mean ms")
for arm in ("off", "on"):
    if not rounds[arm]:
        continue
    cols = list(zip(*rounds[arm]))
    print(f"{arm:<4} rounds={len(rounds[arm])} " + " ".join(
        f"{name} {statistics.median(c):.2f}" for name, c in zip(
            ("verify", "gpu", "embed", "launch", "draft", "mfaults"), cols)))
