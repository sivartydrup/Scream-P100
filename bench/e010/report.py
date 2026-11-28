#!/usr/bin/env python3
"""E010 report: learned vs stock placement, probe counters, residency logs, parity."""
import json, re, statistics, struct, sys
from pathlib import Path

A = Path(sys.argv[1] if len(sys.argv) > 1 else "/home/trav/p100-research/artifacts/E010")
PAIRS = [("pair-01/stock", "pair-02/learned"), ("pair-04/stock", "pair-03/learned"), ("pair-05/stock", "pair-06/learned")]
if (A / "pair-10/stock").exists() or (A / "pair-010/stock").exists():
    p10 = "pair-10/stock" if (A / "pair-10/stock").exists() else "pair-010/stock"
    PAIRS += [("pair-07/stock", "pair-08/learned"), (p10, "pair-09/learned")]
METRICS = [("fresh", "fresh.tok_s"), ("edit_py", "edit.py"), ("edit_md", "edit.md"),
           ("long_read", "long.read_tok_s"), ("long_write", "long.write_tok_s"),
           ("medium_36k", "medium.36000.tok_s")]

def get(d, path):
    for k in path.split("."):
        d = d[k]
    return d

print("== learned vs stock placement (same pool, alternating pairs)")
print(f"{'metric':<12}{'stock med':>10}{'learned med':>12}{'delta%':>9}{'pairs':>7}")
for name, path in METRICS:
    off, on, ds = [], [], []
    for a, b in PAIRS:
        pa, pb = A / a / "bench.json", A / b / "bench.json"
        if not (pa.exists() and pb.exists()):
            continue
        va, vb = get(json.loads(pa.read_text()), path), get(json.loads(pb.read_text()), path)
        off.append(va); on.append(vb); ds.append((vb / va - 1) * 100)
    if ds:
        print(f"{name:<12}{statistics.median(off):>10.2f}{statistics.median(on):>12.2f}"
              f"{statistics.median(ds):>+9.2f}{len(ds):>7}  ({', '.join(f'{x:+.2f}' for x in ds)})")

ds = []
for a, b in PAIRS:
    pa, pb = A / a / "bench.json", A / b / "bench.json"
    if pa.exists() and pb.exists():
        da, db = json.loads(pa.read_text()), json.loads(pb.read_text())
        va = (get(da, "edit.py") + get(da, "edit.md")) / 2
        vb = (get(db, "edit.py") + get(db, "edit.md")) / 2
        ds.append((vb / va - 1) * 100)
if ds:
    print(f"{'mean_edit':<12}{'':>10}{'':>12}{statistics.median(ds):>+9.2f}{len(ds):>7}  ({', '.join(f'{x:+.2f}' for x in ds)})")

BP = [("blend-pair-01/stock", "blend-pair-02/blend"), ("blend-pair-04/stock", "blend-pair-03/blend")]
if (A / "blend-pair-01/stock").exists():
    print("\n== blend 0.5 vs stock (2 screening pairs)")
    for name, path in METRICS:
        off, on, ds = [], [], []
        for a, b in BP:
            pa, pb = A / a / "bench.json", A / b / "bench.json"
            if pa.exists() and pb.exists():
                va, vb = get(json.loads(pa.read_text()), path), get(json.loads(pb.read_text()), path)
                off.append(va); on.append(vb); ds.append((vb / va - 1) * 100)
        if ds:
            print(f"  {name:<12}{statistics.median(off):>10.2f}{statistics.median(on):>12.2f}{statistics.median(ds):>+9.2f}  ({', '.join(f'{x:+.2f}' for x in ds)})")

print("\n== prefetch probe counters (edit test, instrumented binary)")
for name in ("probe-stock", "probe-learned"):
    p = A / name / "probe.bin"
    if not p.exists():
        print(f"  {name}: missing"); continue
    v = struct.unpack("<7Q", p.read_bytes()[:56])
    picked, guessed, both, wins, miss, miss_guessed, wasted = v
    print(f"  {name:<14} windows {wins:,} | picked {picked/max(1,wins):.2f} guessed {guessed/max(1,wins):.2f} "
          f"both {both/max(1,wins):.2f} ({100*both/max(1,picked):.1f}% of picked) | demand misses {miss/max(1,wins):.2f} "
          f"({100*miss_guessed/max(1,miss):.1f}% guessed) | wasted copies {wasted/max(1,wins):.2f}")

print("\n== residency log lines")
for d in sorted(A.glob("*/*/engine.log")):
    for line in d.read_text(errors="replace").splitlines():
        if "of 24576 routed experts" in line or "permanent in VRAM" in line:
            print(f"  {d.parent.relative_to(A)}: {line.strip()}")

print("\n== correctness")
texts = {}
for d in sorted(A.glob("pair-0*/*/greedy.json")):
    j = json.loads(d.read_text())
    texts[str(d.parent.relative_to(A))] = (j["choices"][0]["message"].get("content") or "").strip()
print("  greedy identical:", len(set(texts.values())) == 1, "|", next(iter(texts.values()), ""))
