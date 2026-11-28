#!/usr/bin/env python3
"""E020 report: each budget arm vs its paired control, plus residency/VRAM lines and parity."""
import json, statistics, sys
from pathlib import Path

A = Path(sys.argv[1] if len(sys.argv) > 1 else "/home/trav/p100-research/artifacts/E020")
CAND = ("decode", "prefill", "combined")
METRICS = [("fresh", "fresh.tok_s"), ("edit_py", "edit.py"), ("edit_md", "edit.md"),
           ("long_read", "long.read_tok_s"), ("long_write", "long.write_tok_s"),
           ("medium_6k", "medium.6000.tok_s"), ("medium_36k", "medium.36000.tok_s"),
           ("medium_72k", "medium.72000.tok_s")]

def get(d, path):
    for k in path.split("."):
        d = d[k]
    return d

def load(rel):
    p = A / rel / "bench.json"
    return json.loads(p.read_text()) if p.exists() else None

for cand in CAND:
    print(f"\n== {cand} vs control")
    print(f"{'metric':<12}{'control med':>12}{'arm med':>10}{'delta%':>9}{'n':>3}")
    for name, path in METRICS:
        off, on, ds = [], [], []
        for pair in ("pair-01", "pair-02"):
            c = load(f"{pair}/control")
            v = load(f"{pair}/{cand}")
            if c and v:
                va, vb = get(c, path), get(v, path)
                off.append(va); on.append(vb); ds.append((vb / va - 1) * 100)
        if ds:
            print(f"{name:<12}{statistics.median(off):>12.2f}{statistics.median(on):>10.2f}"
                  f"{statistics.median(ds):>+9.2f}{len(ds):>3}  ({', '.join(f'{x:+.2f}' for x in ds)})")
    ds = []
    for pair in ("pair-01", "pair-02"):
        c = load(f"{pair}/control"); v = load(f"{pair}/{cand}")
        if c and v:
            va = (get(c, "edit.py") + get(c, "edit.md")) / 2
            vb = (get(v, "edit.py") + get(v, "edit.md")) / 2
            ds.append((vb / va - 1) * 100)
    if ds:
        print(f"{'mean_edit':<12}{'':>12}{'':>10}{statistics.median(ds):>+9.2f}{len(ds):>3}  ({', '.join(f'{x:+.2f}' for x in ds)})")

DYN = [("dyn-pair-01/control", "dyn-pair-01/dyn15"), ("dyn-pair-02/control", "dyn-pair-02/dyn15")]
if (A / "dyn-pair-03/control").exists():
    DYN += [("dyn-pair-03/control", "dyn-pair-04/dyn15"), ("dyn-pair-06/control", "dyn-pair-05/dyn15"),
            ("dyn-pair-07/control", "dyn-pair-08/dyn15")]
print("\n== slot budget: DYN 15 vs default 13")
for name, path in METRICS:
    off, on, ds = [], [], []
    for pair, arm in DYN:
        c = load(pair); v = load(arm)
        if c and v:
            va, vb = get(c, path), get(v, path)
            off.append(va); on.append(vb); ds.append((vb / va - 1) * 100)
    if ds:
        print(f"  {name:<12}{statistics.median(off):>10.2f}{statistics.median(on):>10.2f}{statistics.median(ds):>+9.2f}  ({', '.join(f'{x:+.2f}' for x in ds)})")
ds = []
for pair, arm in DYN:
    c = load(pair); v = load(arm)
    if c and v:
        va = (get(c, "edit.py") + get(c, "edit.md")) / 2
        vb = (get(v, "edit.py") + get(v, "edit.md")) / 2
        ds.append((vb / va - 1) * 100)
if ds:
    print(f"  {'mean_edit':<12}{'':>10}{'':>10}{statistics.median(ds):>+9.2f}  ({', '.join(f'{x:+.2f}' for x in ds)})")

print("\n== load/conservation lines")
for d in sorted(list(A.glob("pair-0*/*/engine.log")) + list(A.glob("dyn-pair-0*/*/engine.log"))):
    for line in d.read_text(errors="replace").splitlines():
        if "FNX_PF_TAIL_MIB" in line or "routed experts" in line or "FNX_EXPERT_DYN_GIB:" in line or "prosto po \"konec nalaganja\"" in line:
            print(f"  {d.parent.relative_to(A)}: {line.strip()}")

print("\n== greedy parity")
texts = {}
for d in sorted(list(A.glob("pair-0*/*/greedy.json")) + list(A.glob("dyn-pair-0*/*/greedy.json"))):
    j = json.loads(d.read_text())
    texts[str(d.parent.relative_to(A))] = (j["choices"][0]["message"].get("content") or "").strip()
print("  identical:", len(set(texts.values())) == 1, "|", next(iter(texts.values()), ""))
