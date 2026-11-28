#!/usr/bin/env python3
"""P010 report: overhead, phase shares, diagnostics, cache probe, parity."""
import json, re, statistics, sys
from collections import defaultdict
from pathlib import Path

A = Path(sys.argv[1] if len(sys.argv) > 1 else "/home/trav/p100-research/artifacts/P010")
PAIRS = [("pair-01/off", "pair-02/on"), ("pair-04/off", "pair-03/on"), ("pair-05/off", "pair-06/on")]
prof_re = re.compile(r"fnx prof T=(\d+) n=(\d+) total ([\d.]+) ms:(.*)")
br_re = re.compile(r"fnx prof branje: (\d+) vrstic, ([\d.]+) ms, ([\d.]+) ms/vrstico:(.*)")

def phases(log):
    prof = defaultdict(lambda: defaultdict(float)); n = defaultdict(float)
    br = defaultdict(float); br_n = 0.0; rows = 0.0
    for line in Path(log).read_text(errors="replace").splitlines():
        m = prof_re.search(line)
        if m:
            T, c = int(m.group(1)), int(m.group(2))
            n[T] += c; prof[T]["__total__"] += float(m.group(3)) * c
            for k, v in re.findall(r"([a-z+|]+) ([\d.]+)", m.group(4)):
                prof[T][k] += float(v) * c
        m = br_re.search(line)
        if m:
            rows += int(m.group(1)); br["__total__"] += float(m.group(2)); br_n += 1
            for k, v in re.findall(r"([a-z+|]+) ([\d.]+)", m.group(4)):
                br[k] += float(v)
    return prof, n, br, br_n, rows

def bench(rel):
    p = A / rel / "bench.json"
    return json.loads(p.read_text()) if p.exists() else None

def get(d, path):
    for k in path.split("."):
        d = d[k]
    return d

print("== overhead (on vs off), 3 pairs")
for metric in ("fresh.tok_s", "edit.py", "edit.md", "long.read_tok_s", "long.write_tok_s", "medium.36000.tok_s"):
    ds = []
    for off, on in PAIRS:
        a, b = bench(off), bench(on)
        if a and b:
            ds.append((get(b, metric) / get(a, metric) - 1) * 100)
    if ds:
        print(f"  {metric:<20} median {statistics.median(ds):+.2f}%  runs {', '.join(f'{x:+.2f}' for x in ds)}")

print("\n== phases (all FNX_PROF=1 matrix arms)")
allp = defaultdict(lambda: defaultdict(float)); alln = defaultdict(float)
allbr = defaultdict(float); brn = 0.0; allrows = 0.0
for d in sorted(A.glob("pair-0*/on")):
    p, n, br, bn, rows = phases(d / "engine.log")
    for T in n: alln[T] += n[T]
    for T in p:
        for k, v in p[T].items(): allp[T][k] += v
    for k, v in br.items(): allbr[k] += v
    brn += bn; allrows += rows
for T in sorted(alln):
    if alln[T] < 100: continue
    tot = allp[T]["__total__"] / alln[T]
    parts = sorted(((k, v / alln[T]) for k, v in allp[T].items() if not k.startswith("__")), key=lambda kv: -kv[1])
    print(f"  T={T:<2} n={int(alln[T]):<4} total {tot:6.2f} ms | " + " ".join(f"{k} {v:.2f} ({100*v/tot:.0f}%)" for k, v in parts[:8]))
if brn:
    tot = allbr["__total__"] / brn
    parts = sorted(((k, v / brn) for k, v in allbr.items() if not k.startswith("__")), key=lambda kv: -kv[1])
    print(f"  prompt passes={int(brn)} rows={int(allrows)} {tot:.0f} ms/pass ({tot/(allrows/brn):.3f} ms/row) | " +
          " ".join(f"{k} {v:.0f} ({100*v/tot:.0f}%)" for k, v in parts[:8]))

print("\n== diagnostics")
for name in ("diag-noover", "diag-noprefetch"):
    log = A / name / "engine.log"
    if not log.exists():
        print(f"  {name}: missing"); continue
    p, n, br, bn, rows = phases(log)
    for T in (2, 3, 4, 16):
        if n.get(T, 0) < 50: continue
        tot = p[T]["__total__"] / n[T]
        print(f"  {name} T={T} n={int(n[T])} total {tot:.2f} ms cache {p[T]['cache']/n[T]:.2f} gu {p[T]['gu']/n[T]:.2f} down {p[T]['down']/n[T]:.2f}")
    if bn:
        tot = br["__total__"] / bn
        print(f"  {name} prompt passes={int(bn)} {tot:.0f} ms/pass gu {br['gu']/bn:.0f} down {br['down']/bn:.0f}")

print("\n== PLE cold/warm probe")
cp = A / "cache-probe" / "cache-probe.json"
if cp.exists():
    print("  " + json.dumps(json.loads(cp.read_text()), ensure_ascii=False))
else:
    print("  missing")

print("\n== greedy parity")
texts = {}
for d in sorted(A.glob("pair-0*/*/greedy.json")):
    j = json.loads(d.read_text())
    texts[str(d.parent.relative_to(A))] = (j["choices"][0]["message"].get("content") or "").strip()
print("  identical:", len(set(texts.values())) == 1, "|", next(iter(texts.values()), ""))
