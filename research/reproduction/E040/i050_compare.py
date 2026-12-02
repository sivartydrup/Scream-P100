#!/usr/bin/env python3
"""I050: compare the natural-continuation and chunk-aligned S4 observations.

For every cell (scenario x stratum) and every predeclared path, per step:
KL(reuse||control)+KL(control||reuse), top-1 ids, each top-1's rank in the other
arm, and max |Δlogit|. The I042 gate is per step: KL sum <= 0.05 and (top-1 equal
or each top-1 inside the other arm's top 5). A cell passes only if every step of
every path passes. A cell is bitwise only if every step has max |Δ| = 0.

Answer parity is reported against the declared path sources (the arm's own greedy
answer tokens) and across arms; text is context, not the gate.

  python3 i050_compare.py --root /home/trav/p100-research/artifacts/I050/r01 \
      --label production
"""
import argparse
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from i042_compare import kl_from, load_vec, rank_of, top_ids

KL_LIMIT = 0.05
TOP_K = 20
SCENARIOS = ("branch", "rollback", "evict", "branch_trunc")
STRATA = ("8k", "32k")


def norm(s):
    return (s or "").strip()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    ap.add_argument("--label", default="")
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
    for scenario in SCENARIOS:
        for stratum in STRATA:
            a = obs.get((scenario, stratum, "reuse"))
            c = obs.get((scenario, stratum, "control"))
            if not a or not c:
                continue
            paths = a.get("paths") or c.get("paths") or []
            ta = a.get("trajectory") or {}
            tc = c.get("trajectory") or {}
            text_a, text_c = norm((a.get("measured") or {}).get("text")), norm((c.get("measured") or {}).get("text"))
            cell = {"scenario": scenario, "stratum": stratum, "pass": True, "paths": [],
                    "steps": [], "text_reuse": text_a, "text_control": text_c,
                    "text_parity": text_a == text_c,
                    "cache_n_reuse": (a.get("measured") or {}).get("cache_n"),
                    "cache_n_control": (c.get("measured") or {}).get("cache_n"),
                    "prompt_tokens_reuse": (a.get("measured") or {}).get("prompt_tokens"),
                    "prompt_tokens_control": (c.get("measured") or {}).get("prompt_tokens"),
                    "expect_cache_n": a.get("expect_cache_n", -1),
                    "valid_reuse": a.get("valid"), "valid_control": c.get("valid"),
                    "invalid_reasons": {"reuse": a.get("invalid_reasons", []),
                                        "control": c.get("invalid_reasons", [])}}
            source_ok, source_note = True, []
            for pi, p in enumerate(paths):
                pid = p.get("id")
                own = p.get("arm")
                src = norm(p.get("source"))
                got = text_a if own == "reuse" else text_c
                if src and got != src:
                    source_ok = False
                    source_note.append(f"path {pid} source {src!r} but {own} answered {got!r}")
                ckey = str(pi)   # the probe's continuation index
                cell_path = {"id": pid, "tokens": p.get("tokens"), "source": src, "arm": own,
                             "steps": [], "pass": True}
                for step in range(0, len(p.get("tokens", [])) + 1):
                    pa = (ta.get(ckey) or {}).get(str(step), {}).get("path")
                    pc = (tc.get(ckey) or {}).get(str(step), {}).get("path")
                    if not pa or not pc:
                        cell_path["pass"] = False
                        cell["pass"] = False
                        row = {"path": pid, "step": step, "error": "missing dump", "pass": False}
                        cell_path["steps"].append(row)
                        cell["steps"].append({**row, "scenario": scenario, "stratum": stratum})
                        continue
                    va, vc = load_vec(pa), load_vec(pc)
                    k_a, k_c = top_ids(va, TOP_K), top_ids(vc, TOP_K)
                    t1a, t1c = k_a[0], k_c[0]
                    ra, rc = rank_of(va, t1c), rank_of(vc, t1a)
                    kl_sum = kl_from(va, vc) + kl_from(vc, va)
                    max_abs = max(abs(x - y) for x, y in zip(va, vc))
                    ok = kl_sum <= KL_LIMIT and (t1a == t1c or (ra <= 5 and rc <= 5))
                    row = {"path": pid, "step": step, "top1_reuse": t1a, "top1_control": t1c,
                           "top1_equal": t1a == t1c, "rank_reuse": ra, "rank_control": rc,
                           "max_abs": max_abs, "kl_sum": kl_sum, "pass": ok}
                    cell_path["steps"].append(row)
                    cell["steps"].append({**row, "scenario": scenario, "stratum": stratum})
                    all_steps.append({**row, "scenario": scenario, "stratum": stratum})
                    if not ok:
                        cell_path["pass"] = False
                        cell["pass"] = False
                cell_path["fails"] = sum(1 for s in cell_path["steps"] if not s["pass"])
                cell_path["max_kl"] = max((s["kl_sum"] for s in cell_path["steps"] if "kl_sum" in s), default=None)
                cell_path["max_abs"] = max((s["max_abs"] for s in cell_path["steps"] if "max_abs" in s), default=None)
                cell_path["bitwise"] = all(s.get("max_abs") == 0 for s in cell_path["steps"] if "max_abs" in s)
                cell["paths"].append(cell_path)
            cell["source_parity"] = source_ok
            cell["source_note"] = source_note
            if not (a.get("valid") and c.get("valid")):
                cell["pass"] = False
            cell["n_steps"] = len(cell["steps"])
            cell["fails"] = sum(1 for s in cell["steps"] if not s["pass"])
            ok_steps = [s for s in cell["steps"] if "kl_sum" in s]
            cell["max_kl"] = max((s["kl_sum"] for s in ok_steps), default=None)
            cell["max_abs"] = max((s["max_abs"] for s in ok_steps), default=None)
            cell["bitwise"] = bool(ok_steps) and all(s["max_abs"] == 0 for s in ok_steps)
            worst = max(ok_steps, key=lambda s: s["kl_sum"], default=None)
            cell["worst"] = ({"path": worst["path"], "step": worst["step"], "kl_sum": worst["kl_sum"]}
                             if worst else None)
            cells.append(cell)

    summary = {"root": str(root), "label": args.label,
               "gate": {"kl_limit": KL_LIMIT, "top_k": TOP_K,
                        "rule": "per step: KL sum <= limit and (top1 equal or top1 in the other's top5)",
                        "bitwise": "max |delta logit| == 0 at every step"},
               "cells": cells, "steps": all_steps,
               "passed": sum(1 for c in cells if c["pass"]), "bitwise_cells": sum(1 for c in cells if c["bitwise"]),
               "n_cells": len(cells)}
    json.dump(summary, open(root / "summary.json", "w", encoding="utf-8"), indent=1, ensure_ascii=False)

    lines = [f"# I050 {args.label or 'natural-continuation'} matrix", "", f"root: `{root}`",
             f"gate per step: KL sum ≤ {KL_LIMIT} and top-1 agreement or top-1 in the other's top 5; "
             "paths = each arm's own greedy answer tokens (padded with newlines)", ""]
    for c in cells:
        lines += [f"## {c['scenario']}/{c['stratum']} — {'PASS' if c['pass'] else 'FAIL'}"
                  f"{' (bitwise)' if c['bitwise'] else ''}", "",
                  f"text: reuse `{c['text_reuse']!r}` vs control `{c['text_control']!r}`; "
                  f"source parity {'yes' if c['source_parity'] else 'NO'}",
                  f"cache_n reuse {c['cache_n_reuse']} (expected {c['expect_cache_n'] if c['expect_cache_n'] >= 0 else 'any'}), "
                  f"control {c['cache_n_control']}; prompt_tokens {c['prompt_tokens_reuse']}/{c['prompt_tokens_control']}",
                  f"fails {c['fails']}/{c['n_steps']} steps; max KL {c['max_kl']:.4g}; max Δ {c['max_abs']:.6g}"
                  if c["max_kl"] is not None else "no steps", ""]
        if c["source_note"]:
            lines += [f"- source mismatch: {'; '.join(c['source_note'])}"]
        for p in c["paths"]:
            lines += [f"### path {p['id']} ({p['arm']} `{p['source']}`; tokens {p['tokens']}) — "
                      f"{'PASS' if p['pass'] else 'FAIL'}{' bitwise' if p['bitwise'] else ''}", "",
                      "| Step | Top-1 reuse/control | Rank reuse/control | Max Δ | KL sum | Pass |",
                      "| ---: | --- | --- | ---: | ---: | --- |"]
            for s in p["steps"]:
                if "error" in s:
                    lines.append(f"| {s['step']} | — | — | — | — | NO ({s['error']}) |")
                    continue
                lines.append(f"| {s['step']} | {s['top1_reuse']} / {s['top1_control']} | "
                             f"{s['rank_reuse']} / {s['rank_control']} | {s['max_abs']:.6g} | "
                             f"{s['kl_sum']:.4g} | {'yes' if s['pass'] else 'NO'} |")
            lines.append("")
    lines += [f"**{summary['passed']}/{summary['n_cells']} cells pass all steps; "
              f"{summary['bitwise_cells']}/{summary['n_cells']} cells bitwise.**"]
    if all_steps:
        lines += [f"KL sum range {min(s['kl_sum'] for s in all_steps):.4g}–{max(s['kl_sum'] for s in all_steps):.4g}; "
                  f"max Δ range {min(s['max_abs'] for s in all_steps):.6g}–{max(s['max_abs'] for s in all_steps):.6g}"]
    (root / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
