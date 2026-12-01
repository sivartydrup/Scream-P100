#!/usr/bin/env python3
"""I047: later-token logit gate for the S4 matrix.

Reads the four teacher-forced trajectory steps (FNX_LOGIT_TRAJECTORY with
FNX_LOGIT_TOKENS=18,19,22: step 0 is the prompt's next token, step k feeds the
k-th continuation token) for each reuse/control cell and applies the I042 gate
per step: KL(reuse||control)+KL(control||reuse) <= 0.05 and (top-1 equal or each
top-1 inside the other's top 5). A cell passes only if all four steps pass.

  python3 i047_compare.py --root /home/trav/p100-research/artifacts/I047/r01
"""
import argparse
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from i042_compare import kl_from, load_vec, rank_of, top_ids

KL_LIMIT = 0.05
STEPS = ("0", "1", "2", "3")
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

    cells, steps = [], []
    for scenario in ("branch", "rollback", "evict"):
        for stratum in ("8k", "32k"):
            a = obs.get((scenario, stratum, "reuse"))
            c = obs.get((scenario, stratum, "control"))
            if not a or not c:
                continue
            ca = a.get("trajectory") or {}
            cc = c.get("trajectory") or {}
            cell = {"scenario": scenario, "stratum": stratum, "steps": [], "pass": True,
                    "text_reuse": ((a.get("measured") or {}).get("text") or "")[:40],
                    "text_control": ((c.get("measured") or {}).get("text") or "")[:40]}
            for step in STEPS:
                pa = (ca.get("0") or {}).get(step, {}).get("path")
                pc = (cc.get("0") or {}).get(step, {}).get("path")
                if not pa or not pc:
                    cell["pass"] = False
                    cell["steps"].append({"step": step, "error": "missing dump", "pass": False})
                    continue
                va, vc = load_vec(pa), load_vec(pc)
                ta, tc = top_ids(va, TOP_K), top_ids(vc, TOP_K)
                t1a, t1c = ta[0], tc[0]
                ra, rc = rank_of(va, t1c), rank_of(vc, t1a)
                kl_sum = kl_from(va, vc) + kl_from(vc, va)
                ok = kl_sum <= KL_LIMIT and (t1a == t1c or (ra <= 5 and rc <= 5))
                row = {"step": step, "top1_reuse": t1a, "top1_control": t1c,
                       "top1_equal": t1a == t1c, "rank_reuse": ra, "rank_control": rc,
                       "max_abs": max(abs(x - y) for x, y in zip(va, vc)),
                       "kl_sum": kl_sum, "pass": ok}
                cell["steps"].append(row)
                steps.append({**row, "scenario": scenario, "stratum": stratum})
                if not ok:
                    cell["pass"] = False
            cells.append(cell)

    summary = {"root": str(root), "gate": {"kl_limit": KL_LIMIT, "steps": list(STEPS),
                                            "rule": "per step: KL sum <= limit and (top1 equal or top1 in the other's top5)"},
               "cells": cells, "steps": steps,
               "passed": sum(1 for c in cells if c["pass"]), "n_cells": len(cells)}
    json.dump(summary, open(root / "summary.json", "w", encoding="utf-8"), indent=1)

    lines = ["# I047 later-token logit gate", "", f"root: `{root}`",
             f"gate per step: KL sum ≤ {KL_LIMIT} and top-1 agreement or top-1 in the other's top 5; "
             f"steps {', '.join(STEPS)} (0 = next token, 1–3 = after the fixed 3,4,7 continuation)", ""]
    for c in cells:
        lines += [f"## {c['scenario']}/{c['stratum']} — {'PASS' if c['pass'] else 'FAIL'}", "",
                  f"text: reuse `{c['text_reuse']!r}` vs control `{c['text_control']!r}`", "",
                  "| Step | Top-1 reuse/control | Rank reuse/control | Max Δ | KL sum | Pass |",
                  "| ---: | --- | --- | ---: | ---: | --- |"]
        for s in c["steps"]:
            if "error" in s:
                lines.append(f"| {s['step']} | — | — | — | — | NO ({s['error']}) |")
                continue
            lines.append(f"| {s['step']} | {s['top1_reuse']} / {s['top1_control']} | "
                         f"{s['rank_reuse']} / {s['rank_control']} | {s['max_abs']:.6g} | "
                         f"{s['kl_sum']:.4g} | {'yes' if s['pass'] else 'NO'} |")
        lines.append("")
    lines += [f"**{summary['passed']}/{summary['n_cells']} cells pass all four steps.**"]
    (root / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
