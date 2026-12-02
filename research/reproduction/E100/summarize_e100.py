#!/usr/bin/env python3
"""E100-r01 summary: aggregate/per-client latency, p95, fairness, parity, 1.2x gate."""
import csv
import json
import math
import statistics as st
import sys
from pathlib import Path


def telemetry_stats(run):
    p = Path(run) / "telemetry.csv"
    if not p.is_file():
        return None
    w, c, avail = [], [], []
    for row in csv.DictReader(open(p, encoding="utf-8")):
        try:
            w.append(float(row["gpu0_w"]))
            c.append(float(row["gpu0_c"]))
            avail.append(float(row["ram_avail_mib"]))
        except (KeyError, ValueError):
            pass
    if not w:
        return None
    return {"gpu0_w_median": st.median(w), "gpu0_w_max": max(w),
            "gpu0_c_max": max(c), "ram_avail_min_mib": min(avail)}


def p95(vals):
    if not vals:
        return None
    s = sorted(vals)
    return s[max(0, math.ceil(0.95 * len(s)) - 1)]


def jain(xs):
    xs = [x for x in xs if x is not None and x > 0]
    if not xs:
        return None
    return (sum(xs) ** 2) / (len(xs) * sum(x * x for x in xs))


def main():
    root = Path(sys.argv[1])
    cells = {}
    for p in sorted(root.glob("cell-*/rep-*/result.json")):
        r = json.load(open(p, encoding="utf-8"))
        r["_run"] = str(p.parent)
        cells.setdefault(r["clients"], []).append(r)
    summary = {"root": str(root), "cells": {}, "parity": {}, "errors": []}
    lines = ["# E100-r01 S5 concurrency baseline", "", f"root: `{root}`", ""]
    for n in (1, 2, 4):
        rs = sorted(cells.get(n, []), key=lambda x: x["rep"])
        if not rs:
            continue
        agg = [r["aggregate_tok_s"] for r in rs if r.get("aggregate_tok_s") is not None]
        ttfts, walls, dec = [], [], []
        per_client = {}
        per_client_ttft = {}
        for r in rs:
            for q in r.get("requests", []):
                if q.get("ttft_s") is not None:
                    ttfts.append(q["ttft_s"])
                    per_client_ttft.setdefault(q["client"], []).append(q["ttft_s"])
                if q.get("wall_s") is not None:
                    walls.append(q["wall_s"])
                    per_client.setdefault(q["client"], []).append(q["wall_s"])
                if q.get("decode_tok_s") is not None:
                    dec.append(q["decode_tok_s"])
        fairness = [jain([q.get("decode_tok_s") for q in r.get("requests", [])]) for r in rs]
        pc = {str(c): {"completion_median": st.median(v), "ttft_median": st.median(per_client_ttft.get(c, [v]))}
              for c, v in per_client.items()}
        spread = (max(st.median(v) for v in per_client.values()) /
                  min(st.median(v) for v in per_client.values())) if per_client else None
        summary["cells"][str(n)] = {
            "reps": len(rs), "aggregate": {"median": st.median(agg), "min": min(agg), "max": max(agg), "values": agg},
            "ttft": {"n": len(ttfts), "median": st.median(ttfts), "p95": p95(ttfts),
                     "min": min(ttfts), "max": max(ttfts)},
            "completion": {"n": len(walls), "median": st.median(walls), "p95": p95(walls),
                           "min": min(walls), "max": max(walls)},
            "decode_tok_s": {"n": len(dec), "median": st.median(dec), "min": min(dec), "max": max(dec)},
            "fairness_jain": {"median": st.median([x for x in fairness if x is not None]),
                              "values": fairness},
            "per_client": pc, "completion_spread_max_over_min": spread,
            "cache_n": [q.get("cache_n") for r in rs for q in r.get("requests", [])],
            "errors": [e for r in rs for e in r.get("errors", [])],
            "gpu_after_load_mib": [r.get("gpu_after_load_mib") for r in rs],
            "telemetry": [x for x in (telemetry_stats(r["_run"]) for r in rs) if x],
        }
        lines += [f"## {n} client(s)", "",
                  f"aggregate median {st.median(agg):.3f} tok/s [{min(agg):.3f}, {max(agg):.3f}], {len(agg)} reps",
                  f"TTFT median {st.median(ttfts):.3f} s, p95 {p95(ttfts):.3f} s (n={len(ttfts)}, nearest-rank); "
                  f"completion median {st.median(walls):.3f} s, p95 {p95(walls):.3f} s",
                  f"decode median {st.median(dec):.2f} tok/s; Jain fairness median {st.median([x for x in fairness if x is not None]):.3f}",
                  f"per-client completion medians {pc}; max/min {spread:.2f}x" if spread else "per-client completion n/a",
                  f"cache_n values {sorted(set(summary['cells'][str(n)]['cache_n']))}",
                  "power/thermal " + (f"median {st.median([t['gpu0_w_median'] for t in summary['cells'][str(n)]['telemetry']]):.1f} W, "
                    f"max {max(t['gpu0_w_max'] for t in summary['cells'][str(n)]['telemetry']):.1f} W, "
                    f"max {max(t['gpu0_c_max'] for t in summary['cells'][str(n)]['telemetry'])} C, "
                    f"RAM free min {min(t['ram_avail_min_mib'] for t in summary['cells'][str(n)]['telemetry']):.0f} MiB"
                    if summary['cells'][str(n)]['telemetry'] else "power/thermal n/a"),
                  f"errors {len(summary['cells'][str(n)]['errors'])}", ""]
    # parity: client 0 in 2/4 cells against every 1-client text; every client across reps
    c1 = cells.get(1, [])
    ref = {q["text"] for r in c1 for q in r.get("requests", []) if q["client"] == 0}
    summary["parity"]["client0_vs_1client"] = {
        "reference_texts": len(ref),
        "cells": {str(n): all(q.get("text") in ref for r in cells.get(n, []) for q in r.get("requests", []) if q["client"] == 0)
                  for n in (2, 4) if cells.get(n)},
    }
    per_client_reps = {}
    for n, rs in cells.items():
        for r in rs:
            for q in r.get("requests", []):
                per_client_reps.setdefault((n, q["client"]), set()).add(q.get("text"))
    summary["parity"]["per_client_across_reps"] = {
        f"{n}c/client{c}": len(v) for (n, c), v in sorted(per_client_reps.items())}
    a1 = summary["cells"].get("1", {}).get("aggregate", {}).get("median")
    a4 = summary["cells"].get("4", {}).get("aggregate", {}).get("median")
    summary["decision"] = {
        "aggregate_1": a1, "aggregate_4": a4,
        "ratio_4_over_1": (a4 / a1 if a1 else None),
        "gate_1_2x": bool(a1 and a4 and a4 / a1 >= 1.2),
    }
    lines += [f"**Decision:** 4-client / 1-client aggregate = {a4/a1:.3f}x; "
              f"gate 1.2x {'PASS' if a4/a1 >= 1.2 else 'FAIL'}.",
              f"Parity: client-0 vs 1-client {summary['parity']['client0_vs_1client']}; "
              f"per-client distinct texts across reps {summary['parity']['per_client_across_reps']}."]
    (root / "summary.json").write_text(json.dumps(summary, indent=1), encoding="utf-8")
    (root / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
