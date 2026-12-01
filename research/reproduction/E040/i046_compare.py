#!/usr/bin/env python3
"""I046: logit-gated S4 matrix — first-token parity of reuse vs cold control.

Reads <root>/<scenario>/<stratum>/{reuse,control}/result.json, loads the measured
request's full-vocabulary first-token logits (recorded by i045_matrix.py
--dump-first-logits), and applies the predeclared gate:

  pass iff KL(full||park) + KL(park||full) <= 0.05
       and (top-1 ids agree or each arm's top-1 is inside the other's top 5).

Writes summary.json + summary.md under --root.

  python3 i046_compare.py --root /home/trav/p100-research/artifacts/I046/r01
"""
import argparse
import json
import statistics
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from i042_compare import kl_from, load_vec, rank_of, top_ids

KL_LIMIT = 0.05
TOP_K = 20


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    args = ap.parse_args()
    root = Path(args.root).resolve()

    obs = {}
    for p in sorted(root.rglob("result.json")):
        if p.parent.name not in ("reuse", "control"):
            continue
        try:
            r = json.load(open(p, encoding="utf-8"))
        except (OSError, ValueError):
            continue
        obs[(r["scenario"], r["stratum"], r["arm"])] = r

    rows = []
    for scenario in ("branch", "rollback", "evict"):
        for stratum in ("8k", "32k"):
            a = obs.get((scenario, stratum, "reuse"))
            c = obs.get((scenario, stratum, "control"))
            if not a or not c:
                continue
            pa, pc = a.get("measured_logits"), c.get("measured_logits")
            if not pa or not pc:
                rows.append({"scenario": scenario, "stratum": stratum, "error": "missing dump",
                             "pass": False})
                continue
            va, vc = load_vec(pa), load_vec(pc)
            ta, tc = top_ids(va, TOP_K), top_ids(vc, TOP_K)
            t1a, t1c = ta[0], tc[0]
            union = sorted(set(ta) | set(tc))
            kl_sum = kl_from(va, vc) + kl_from(vc, va)
            ra, rc = rank_of(va, t1c), rank_of(vc, t1a)
            ok = kl_sum <= KL_LIMIT and (t1a == t1c or (ra <= 5 and rc <= 5))
            rows.append({
                "scenario": scenario, "stratum": stratum,
                "top1_reuse": t1a, "top1_control": t1c, "top1_equal": t1a == t1c,
                "rank_control_top1_in_reuse": ra, "rank_reuse_top1_in_control": rc,
                "max_abs": max(abs(x - y) for x, y in zip(va, vc)),
                "top20_union_max_abs": max(abs(va[i] - vc[i]) for i in union),
                "kl_reuse_control": kl_from(va, vc), "kl_control_reuse": kl_from(vc, va),
                "kl_sum": kl_sum, "pass": ok,
                "text_reuse": ((a.get("measured") or {}).get("text") or "")[:40],
                "text_control": ((c.get("measured") or {}).get("text") or "")[:40],
                "cache_n_reuse": (a.get("measured") or {}).get("cache_n"),
                "evictions": len(a.get("evicted") or []),
            })

    ok = [r for r in rows if "error" not in r]
    summary = {"root": str(root), "gate": {"kl_limit": KL_LIMIT, "top_k": TOP_K,
                                            "rule": "KL sum <= limit and (top1 equal or each top1 in the other's top5)"},
               "rows": rows,
               "passed": sum(1 for r in ok if r["pass"]), "cells": len(ok)}
    json.dump(summary, open(root / "summary.json", "w", encoding="utf-8"), indent=1)

    lines = ["# I046 logit-gated S4 matrix", "", f"root: `{root}`",
             f"gate: KL sum ≤ {KL_LIMIT} and top-1 agreement or top-1 in the other's top 5", ""]
    lines += ["| Scenario | Depth | Top-1 reuse/control | Top-1 equal | Max Δ | Top-20 union Δ | KL sum | Text reuse/control | Pass |",
              "| --- | --- | --- | --- | ---: | ---: | ---: | --- | --- |"]
    for r in rows:
        if "error" in r:
            lines.append(f"| {r['scenario']} | {r['stratum']} | — | — | — | — | — | — | NO ({r['error']}) |")
            continue
        lines.append(
            f"| {r['scenario']} | {r['stratum']} | {r['top1_reuse']} / {r['top1_control']} | "
            f"{'yes' if r['top1_equal'] else 'no'} | {r['max_abs']:.6g} | {r['top20_union_max_abs']:.6g} | "
            f"{r['kl_sum']:.4g} | {r['text_reuse']!r} / {r['text_control']!r} | {'yes' if r['pass'] else 'NO'} |")
    lines += ["", f"**{summary['passed']}/{summary['cells']} cells pass the logit gate.**"]
    if ok:
        lines += ["", f"max Δ range {min(r['max_abs'] for r in ok):.6g}–{max(r['max_abs'] for r in ok):.6g}; "
                      f"KL sum range {min(r['kl_sum'] for r in ok):.4g}–{max(r['kl_sum'] for r in ok):.4g}"]
    (root / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
