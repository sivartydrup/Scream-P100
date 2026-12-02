#!/usr/bin/env python3
"""B002 S4 gate: bitwise, stock transparency, eviction, exact parked bytes and margin."""
import argparse
import json
import re
from pathlib import Path

PARKED = re.compile(r"parked (\d+) tokens in ([\d.]+) ms, parked=(\d+) bytes=(\d+)")
EVICTED = re.compile(r"conversation cache: evicted (\d+) tokens")
EXPECT_PARKED = {"normal32k": 1210740736, "branch26k": 1383673856}
# I058 exact last-only (1,210,740,736 B) and last+older (1,383,071,744 B); the lane
# charge is the I058 difference between the old transient log and the exact state.
LANE_B = 692334592
BUDGET = {"normal32k": 2000, "branch26k": 3000}


def arm(res):
    p = Path(res)
    if not p.is_file():
        return None
    r = json.load(open(p, encoding="utf-8"))
    m = r.get("measured") or {}
    return {
        "valid": r.get("valid"),
        "invalid": r.get("invalid_reasons", []),
        "cache_n": m.get("cache_n"), "prompt_n": m.get("prompt_n"),
        "prompt_tokens": m.get("prompt_tokens"), "ttft_s": m.get("ttft_s"),
        "text": m.get("text"), "restored": m.get("restored"),
        "evicted": r.get("evicted", []),
        "load_s": r.get("load_s"),
    }


def parked_bytes(log):
    p = Path(log)
    if not p.is_file():
        return []
    out = []
    for ln in p.read_text(encoding="utf-8", errors="replace").splitlines():
        m = PARKED.search(ln)
        if m:
            out.append({"tokens": int(m.group(1)), "ms": float(m.group(2)),
                        "parked": int(m.group(3)), "bytes": int(m.group(4))})
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    args = ap.parse_args()
    root = Path(args.root).resolve()
    s4 = root / "s4"
    out = {"root": str(s4), "cells": {}}
    stock = {}
    sp = s4 / "summary-stock.json"
    if sp.is_file():
        stock = json.load(open(sp, encoding="utf-8"))

    for matrix in ("normal32k", "branch26k"):
        mroot = s4 / matrix
        cmp = {}
        cp = mroot / "summary.json"
        if cp.is_file():
            cmp = json.load(open(cp, encoding="utf-8"))
        cell = {
            "reuse": arm(mroot / "branch" / "32k" / "reuse" / "result.json")
            if matrix == "normal32k" else arm(mroot / "branch_trunc" / "32k" / "reuse" / "result.json"),
            "control": arm(mroot / "branch" / "32k" / "control" / "result.json")
            if matrix == "normal32k" else arm(mroot / "branch_trunc" / "32k" / "control" / "result.json"),
            "parked": {},
            "compare": cmp,
        }
        for a in ("reuse", "control"):
            d = (mroot / ("branch" if matrix == "normal32k" else "branch_trunc") / "32k" / a)
            cell["parked"][a] = parked_bytes(d / "engine.log")
        cell["stock"] = next((c for c in stock.get("cells", []) if c.get("matrix") == matrix), None)
        cell["evicted_total"] = sum(x.get("tokens", 0) for a in ("reuse", "control")
                                    for x in (cell[a] or {}).get("evicted", []))
        cells = cmp.get("cells", [])
        cell["bitwise"] = bool(cells) and all(c.get("bitwise") for c in cells)
        cell["n_steps"] = sum(c.get("n_steps", 0) for c in cells)
        cell["max_abs"] = max((c.get("max_abs") for c in cells if c.get("max_abs") is not None), default=None)
        cell["max_kl"] = max((c.get("max_kl") for c in cells if c.get("max_kl") is not None), default=None)
        cell["stock_bitwise"] = bool(cell["stock"] and cell["stock"].get("bitwise"))
        first = next((p for p in cell["parked"]["reuse"] if p["tokens"] > 1000), None)
        cell["parked_exact_b"] = first["bytes"] if first else None
        cell["parked_expected_b"] = EXPECT_PARKED[matrix]
        cell["parked_match"] = bool(first and first["bytes"] == EXPECT_PARKED[matrix])
        if matrix == "normal32k" and first:
            budget_b = BUDGET[matrix] * 1048576
            eff = first["bytes"] + LANE_B
            cell["effective_b"] = eff
            cell["effective_mib"] = eff / 1048576
            cell["margin_pct"] = 100 * (1 - eff / budget_b)
            cell["margin_ok"] = cell["margin_pct"] >= 5.0
        cell["passed"] = bool(
            cell["reuse"] and cell["control"] and cell["reuse"]["valid"] and cell["control"]["valid"]
            and cell["bitwise"] and cell["evicted_total"] == 0 and cell["parked_match"]
            and (cell["stock_bitwise"] if matrix == "normal32k" else True)
            and (cell.get("margin_ok", True))
        )
        out["cells"][matrix] = cell

    out["passed"] = all(c["passed"] for c in out["cells"].values())
    json.dump(out, open(s4 / "summary-gate.json", "w", encoding="utf-8"), indent=1)

    lines = ["# B002-r01 S4 gate", ""]
    for name, c in out["cells"].items():
        r, k = c["reuse"] or {}, c["control"] or {}
        lines += [f"## {name} — {'PASS' if c['passed'] else 'FAIL'}", "",
                  f"text: reuse `{r.get('text')!r}` vs control `{k.get('text')!r}`; "
                  f"reuse valid {r.get('valid')}, control valid {k.get('valid')}",
                  f"cache_n reuse {r.get('cache_n')} / control {k.get('cache_n')}; "
                  f"TTFT {r.get('ttft_s')} / {k.get('ttft_s')} s; restore {r.get('restored')}",
                  f"bitwise {c['bitwise']} over {c['n_steps']} steps; max Δ {c['max_abs']}; max KL {c['max_kl']}",
                  f"stock-transparent {c['stock_bitwise']}; evicted tokens {c['evicted_total']}",
                  f"parked exact {c['parked_exact_b']} B (expected {c['parked_expected_b']}, match {c['parked_match']})"]
        if "effective_mib" in c:
            lines.append(f"effective 2,000 MiB occupancy {c['effective_mib']:.1f} MiB (+{LANE_B/1048576:.1f} MiB lane), "
                         f"margin {c['margin_pct']:.2f}%")
        lines.append("")
    lines.append(f"**{'PASS' if out['passed'] else 'FAIL'}**")
    (s4 / "summary-gate.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
