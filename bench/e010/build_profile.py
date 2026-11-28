#!/usr/bin/env python3
"""E010: turn a route-count trace into a placement profile and compare it with the stock file."""
import json, os, shutil, struct, sys
from pathlib import Path

A = Path(sys.argv[1] if len(sys.argv) > 1 else "/home/trav/p100-research/artifacts/E010")
STOCK = Path("/home/trav/p100-research/b001-control/engine/data/expert-routes.bin")
NEXP = 512
train = A / "train" / "route-counts.bin"
out = A / "placement"
out.mkdir(parents=True, exist_ok=True)
dst = out / "expert-routes-e010.bin"

data = train.read_bytes()
u = list(struct.unpack("<%dI" % (len(data) // 4), data))
if len(u) % (2 * NEXP):
    sys.exit(f"trace size {len(u)} not 2*{NEXP}*NL")
NL = len(u) // (2 * NEXP)
print(f"trace: {len(u)} counts, NL={NL}, NEXP={NEXP}")

stock = list(struct.unpack("<%dI" % (STOCK.stat().st_size // 4), STOCK.read_bytes()))
if len(stock) != len(u):
    sys.exit(f"stock has {len(stock)} counts, trace {len(u)}")
dst.write_bytes(data)

def half(counts, off):
    tot = sum(counts[off:off + NL * NEXP])
    print(f"  {'decode' if off == 0 else 'prompt'} picks: {tot:,}")
    return [counts[off + l * NEXP: off + (l + 1) * NEXP] for l in range(NL)]

sdec, spro = half(stock, 0), half(stock, NL * NEXP)
tdec, tpro = half(u, 0), half(u, NL * NEXP)
td, tp = sum(map(sum, sdec)), sum(map(sum, spro))
ud, up = sum(map(sum, tdec)), sum(map(sum, tpro))

def score(dec, pro, l):
    return [dec[l][e] / max(1, td) + pro[l][e] / max(1, tp) for e in range(NEXP)]

changed = []
for l in range(NL):
    a = score(sdec, spro, l)
    b = [tdec[l][e] / max(1, ud) + tpro[l][e] / max(1, up) for e in range(NEXP)]
    ra = sorted(range(NEXP), key=lambda e: a[e], reverse=True)
    rb = sorted(range(NEXP), key=lambda e: b[e], reverse=True)
    top = NEXP // 4
    changed.append(len(set(ra[:top]) & set(rb[:top])) / top)
print(f"top-quartile overlap with stock: mean {100*sum(changed)/NL:.1f}% (min {100*min(changed):.1f}, max {100*max(changed):.1f})")
print(f"identical counts: {u == stock}; zeros in trace: {sum(1 for x in u if x == 0)}")
print(f"wrote {dst} ({dst.stat().st_size} bytes)")
