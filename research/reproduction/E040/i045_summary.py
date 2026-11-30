#!/usr/bin/env python3
"""I045: summarize the S4 matrix (branching, rollback, eviction).

Reads <root>/<scenario>/<stratum>/<arm>/result.json for arm=reuse and arm=control,
compares the measured answers, and reports reuse/evaluated tokens, the branch/rollback
checkpoint reuse and the eviction fallback. Writes summary.json + summary.md.

  python3 i045_summary.py --root /home/trav/p100-research/artifacts/I045/r01
"""
import argparse
import json
from pathlib import Path


def load(root):
    out = {}
    for p in sorted(root.rglob("result.json")):
        try:
            r = json.load(open(p, encoding="utf-8"))
        except (OSError, ValueError):
            continue
        out[(r["scenario"], r["stratum"], r["arm"])] = r
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    args = ap.parse_args()
    root = Path(args.root).resolve()
    obs = load(root)

    rows = []
    for scenario in ("branch", "rollback", "evict"):
        for stratum in ("8k", "32k"):
            a = obs.get((scenario, stratum, "reuse"))
            c = obs.get((scenario, stratum, "control"))
            if not a or not c:
                continue
            am, cm = a.get("measured") or {}, c.get("measured") or {}
            parity = (am.get("text") == cm.get("text")) and (am.get("finish") == cm.get("finish"))
            base_n = ((a.get("requests", {}).get("base") or {}).get("timings") or {}).get("prompt_n")
            b1 = ((a.get("requests", {}).get("branch1") or {}).get("timings") or {}).get("cache_n")
            t1 = ((a.get("requests", {}).get("turn1") or {}).get("timings") or {}).get("cache_n")
            evictions = a.get("evicted") or []
            ok = (a.get("valid") and c.get("valid") and parity)
            if scenario == "evict":
                ok = ok and (am.get("cache_n") == 0) and bool(evictions)
            rows.append({
                "scenario": scenario, "stratum": stratum,
                "arm_valid": a.get("valid"), "control_valid": c.get("valid"),
                "base_prompt_n": base_n,
                "reuse_cache_n": am.get("cache_n"), "reuse_eval_n": am.get("prompt_n"),
                "reuse_ttft_s": am.get("ttft_s"),
                "branch1_cache_n": b1, "turn1_cache_n": t1,
                "evictions": evictions, "eviction_tokens": sum(e.get("tokens", 0) for e in evictions),
                "restored": am.get("restored"),
                "control_cache_n": cm.get("cache_n"),
                "parity": parity, "pass": ok,
                "arm_text": (am.get("text") or "")[:80], "control_text": (cm.get("text") or "")[:80],
                "reasons": (a.get("invalid_reasons") or []) + (c.get("invalid_reasons") or []),
            })

    summary = {"root": str(root), "rows": rows,
               "coverage": {"tested": ["branching", "rollback", "eviction"],
                            "not_testable": ["restart persistence (checkpoints are host memory)",
                                             "corrupt/partial checkpoint (no serialized format)",
                                             "compaction (no engine-side compaction)"]}}
    json.dump(summary, open(root / "summary.json", "w", encoding="utf-8"), indent=1)

    lines = ["# I045 S4 matrix", "", f"root: `{root}`", "",
             "Tested: branching, rollback, eviction. Not testable in this build: restart persistence, "
             "corrupt/partial checkpoint fallback, compaction.", "",
             "| Scenario | Depth | Base tok | Reuse cache_n | Reuse eval tok | Branch1 / turn1 cache_n | Evictions (tokens) | Control cache_n | Text parity | Pass |",
             "| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | --- | --- |"]
    for r in rows:
        lines.append(
            f"| {r['scenario']} | {r['stratum']} | {r['base_prompt_n']} | {r['reuse_cache_n']} | "
            f"{r['reuse_eval_n']} | {r['branch1_cache_n'] if r['branch1_cache_n'] is not None else r['turn1_cache_n']} | "
            f"{len(r['evictions'])} ({r['eviction_tokens']}) | {r['control_cache_n']} | "
            f"{'yes' if r['parity'] else 'NO'} | {'yes' if r['pass'] else 'NO'} |")
    lines += ["", "## answers", ""]
    for r in rows:
        lines.append(f"- {r['scenario']}/{r['stratum']}: arm `{r['arm_text']!r}` vs control `{r['control_text']!r}`")
    (root / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
