#!/usr/bin/env python3
"""I048: broader continuation set / more steps for the S4 logit gate.

Each measured request carries three teacher-forced continuations, six steps each
(step 0 = the prompt's next token; steps 1-5 = after each continuation token):
  c0 18,19,22,198,198   ("347" + newlines)
  c1 16,198,198,16,198  ("1" + newlines)
  c2 53,3475,13,198,198 ("V redu." + newlines)
For every cell and step the I042 gate applies: KL(reuse||control)+KL(control||reuse)
<= 0.05 and (top-1 equal or each top-1 in the other's top 5). A cell passes only if
all three continuations and all six steps pass.

  python3 i048_compare.py --root /home/trav/p100-research/artifacts/I048/r01
"""
import argparse
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from i042_compare import kl_from, load_vec, rank_of, top_ids

KL_LIMIT = 0.05
CONTS = ("0", "1", "2")
STEPS = ("0", "1", "2", "3", "4", "5")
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

    cells, all_steps = [], []
    for scenario in ("branch", "rollback", "evict"):
        for stratum in ("8k", "32k"):
            a = obs.get((scenario, stratum, "reuse"))
            c = obs.get((scenario, stratum, "control"))
            if not a or not c:
                continue
            ta = (a.get("trajectory") or {}).get("0") or {}
            tc = (c.get("trajectory") or {}).get("0") or {}
            cell = {"scenario": scenario, "stratum": stratum, "pass": True, "steps": [],
                    "text_reuse": ((a.get("measured") or {}).get("text") or "")[:40],
                    "text_control": ((c.get("measured") or {}).get("text") or "")[:40]}
            for cidx in CONTS:
                for step in STEPS:
                    pa = (ta.get(cidx) or {}).get(step, {}).get("path")
                    pc = (tc.get(cidx) or {}).get(step, {}).get("path")
                    if not pa or not pc:
                        cell["pass"] = False
                        cell["steps"].append({"c": cidx, "step": step, "error": "missing dump", "pass": False})
                        continue
                    va, vc = load_vec(pa), load_vec(pc)
                    k_a, k_c = top_ids(va, TOP_K), top_ids(vc, TOP_K)
                    t1a, t1c = k_a[0], k_c[0]
                    ra, rc = rank_of(va, t1c), rank_of(vc, t1a)
                    kl_sum = kl_from(va, vc) + kl_from(vc, va)
                    ok = kl_sum <= KL_LIMIT and (t1a == t1c or (ra <= 5 and rc <= 5))
                    row = {"c": cidx, "step": step, "top1_reuse": t1a, "top1_control": t1c,
                           "top1_equal": t1a == t1c, "rank_reuse": ra, "rank_control": rc,
                           "max_abs": max(abs(x - y) for x, y in zip(va, vc)), "kl_sum": kl_sum,
                           "pass": ok}
                    cell["steps"].append(row)
                    all_steps.append({**row, "scenario": scenario, "stratum": stratum})
                    if not ok:
                        cell["pass"] = False
            ok_steps = [s for s in cell["steps"] if "error" not in s]
            cell["n_steps"] = len(cell["steps"])
            cell["fails"] = sum(1 for s in cell["steps"] if not s["pass"])
            cell["max_kl"] = max((s["kl_sum"] for s in ok_steps), default=None)
            worst = max(ok_steps, key=lambda s: (s["kl_sum"] if "kl_sum" in s else -1), default=None)
            cell["worst"] = ({"c": worst["c"], "step": worst["step"], "kl_sum": worst["kl_sum"]}
                             if worst and "kl_sum" in worst else None)
            cell["by_cont"] = {c: {"steps": sum(1 for s in cell["steps"] if s["c"] == c),
                                   "fails": sum(1 for s in cell["steps"] if s["c"] == c and not s["pass"]),
                                   "max_kl": max((s["kl_sum"] for s in ok_steps if s["c"] == c), default=None)}
                               for c in CONTS}
            cells.append(cell)

    summary = {"root": str(root), "gate": {"kl_limit": KL_LIMIT, "conts": list(CONTS), "steps": list(STEPS),
                                            "rule": "per step: KL sum <= limit and (top1 equal or top1 in the other's top5)"},
               "continuations": {"0": "18,19,22,198,198", "1": "16,198,198,16,198", "2": "53,3475,13,198,198"},
               "cells": cells, "steps": all_steps,
               "passed": sum(1 for c in cells if c["pass"]), "n_cells": len(cells)}
    json.dump(summary, open(root / "summary.json", "w", encoding="utf-8"), indent=1)

    lines = ["# I048 broader continuation set / more steps", "", f"root: `{root}`",
             f"gate per step: KL sum ≤ {KL_LIMIT} and top-1 agreement or top-1 in the other's top 5; "
             "3 continuations × steps 0–5", ""]
    for c in cells:
        lines += [f"## {c['scenario']}/{c['stratum']} — {'PASS' if c['pass'] else 'FAIL'}", "",
                  f"text: reuse `{c['text_reuse']!r}` vs control `{c['text_control']!r}`", "",
                  (f"fails {c['fails']}/{c['n_steps']} steps; max KL {c['max_kl']:.4g} at "
                   f"c{c['worst']['c']} step {c['worst']['step']}" if c['worst'] else "no steps"), "",
                  "| Cont | Step | Top-1 reuse/control | Rank reuse/control | Max Δ | KL sum | Pass |",
                  "| ---: | ---: | --- | --- | ---: | ---: | --- |"]
        for s in c["steps"]:
            if "error" in s:
                lines.append(f"| {s['c']} | {s['step']} | — | — | — | — | NO ({s['error']}) |")
                continue
            lines.append(f"| {s['c']} | {s['step']} | {s['top1_reuse']} / {s['top1_control']} | "
                         f"{s['rank_reuse']} / {s['rank_control']} | {s['max_abs']:.6g} | "
                         f"{s['kl_sum']:.4g} | {'yes' if s['pass'] else 'NO'} |")
        lines.append("")
    lines += [f"**{summary['passed']}/{summary['n_cells']} cells pass all 18 steps.**"]
    if all_steps:
        lines += [f"max Δ range {min(s['max_abs'] for s in all_steps):.6g}–{max(s['max_abs'] for s in all_steps):.6g}; "
                  f"KL sum range {min(s['kl_sum'] for s in all_steps):.4g}–{max(s['kl_sum'] for s in all_steps):.4g}"]
    (root / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
