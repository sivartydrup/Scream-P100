#!/usr/bin/env python3
"""I051: compare each toggle arm's full-read dumps against the stock I050 control.

A toggle that changes the cold read's prefill segmentation must be checked for
transparency: same prompt, same binary lineage, stock profile. For every path and
step report max |Δlogit|, KL sum, top-1 agreement and whether the dump is bytewise
identical (max |Δ| 0).

  python3 i051_stock.py --stock /home/trav/p100-research/artifacts/I050/r01 \
      --root /home/trav/p100-research/artifacts/I051
"""
import argparse
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from i042_compare import kl_from, load_vec, rank_of, top_ids

TOP_K = 20
CELLS = (("a-seg", "8k"), ("a-seg", "32k"), ("b-align", "8k"), ("b-align", "32k"))
PATHS = ("0", "1")
STEPS = ("0", "1", "2", "3", "4", "5")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--stock", required=True, help="I050 production matrix root")
    ap.add_argument("--root", required=True, help="toggle artifact root")
    ap.add_argument("--cells", default=",".join(f"{m}:{s}" for m, s in CELLS),
                    help="comma-separated matrix:stratum cells")
    args = ap.parse_args()
    stock = Path(args.stock).resolve()
    root = Path(args.root).resolve()
    cells = tuple(tuple(c.split(":", 1)) for c in args.cells.split(",") if c)

    out, rows = [], []
    for matrix, stratum in cells:
        cur = root / matrix / "branch" / stratum / "control" / "result.json"
        ref = stock / "branch" / stratum / "control" / "result.json"
        if not cur.is_file() or not ref.is_file():
            out.append({"matrix": matrix, "stratum": stratum, "error": "missing result.json"})
            continue
        c, r = json.load(open(cur, encoding="utf-8")), json.load(open(ref, encoding="utf-8"))
        tc, tr = c.get("trajectory") or {}, r.get("trajectory") or {}
        cell = {"matrix": matrix, "stratum": stratum, "bitwise": True,
                "text_toggle": (c.get("measured") or {}).get("text"),
                "text_stock": (r.get("measured") or {}).get("text"),
                "steps": []}
        for pid in PATHS:
            for step in STEPS:
                pc = (tc.get(pid) or {}).get(step, {}).get("path")
                pr = (tr.get(pid) or {}).get(step, {}).get("path")
                if not pc or not pr:
                    cell["bitwise"] = False
                    cell["steps"].append({"path": pid, "step": step, "error": "missing dump"})
                    continue
                vc, vr = load_vec(pc), load_vec(pr)
                kc, kr = top_ids(vc, TOP_K), top_ids(vr, TOP_K)
                kl = kl_from(vc, vr) + kl_from(vr, vc)
                mx = max(abs(x - y) for x, y in zip(vc, vr))
                row = {"matrix": matrix, "stratum": stratum, "path": pid, "step": step,
                       "top1_toggle": kc[0], "top1_stock": kr[0],
                       "rank_toggle": rank_of(vc, kr[0]), "rank_stock": rank_of(vr, kc[0]),
                       "max_abs": mx, "kl_sum": kl, "bitwise": mx == 0}
                cell["steps"].append(row)
                rows.append(row)
                if mx != 0:
                    cell["bitwise"] = False
        ok = [s for s in cell["steps"] if "max_abs" in s]
        cell["max_abs"] = max((s["max_abs"] for s in ok), default=None)
        cell["max_kl"] = max((s["kl_sum"] for s in ok), default=None)
        cell["text_parity"] = cell["text_toggle"] == cell["text_stock"]
        out.append(cell)

    summary = {"stock": str(stock), "root": str(root), "cells": out,
               "bitwise_cells": sum(1 for c in out if c.get("bitwise"))}
    json.dump(summary, open(root / "summary-stock.json", "w", encoding="utf-8"), indent=1, ensure_ascii=False)

    lines = ["# I051 toggle full read vs stock I050 control", "",
             f"stock: `{stock}`", f"root: `{root}`", ""]
    for c in out:
        if "error" in c:
            lines += [f"## {c['matrix']}/{c['stratum']} — {c['error']}", ""]
            continue
        lines += [f"## {c['matrix']}/{c['stratum']} — {'BITWISE' if c['bitwise'] else 'DIFFERS'}", "",
                  f"text: toggle `{c['text_toggle']!r}` vs stock `{c['text_stock']!r}`; "
                  f"max Δ {c['max_abs']:.6g}; max KL {c['max_kl']:.4g}", "",
                  "| Path | Step | Top-1 toggle/stock | Max Δ | KL sum | Bitwise |",
                  "| ---: | ---: | --- | ---: | ---: | --- |"]
        for s in c["steps"]:
            if "error" in s:
                lines.append(f"| {s['path']} | {s['step']} | — | — | — | NO ({s['error']}) |")
                continue
            lines.append(f"| {s['path']} | {s['step']} | {s['top1_toggle']} / {s['top1_stock']} | "
                         f"{s['max_abs']:.6g} | {s['kl_sum']:.4g} | {'yes' if s['bitwise'] else 'NO'} |")
        lines.append("")
    lines += [f"**{summary['bitwise_cells']}/{len(out)} toggle cells are bitwise with stock.**"]
    (root / "summary-stock.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
