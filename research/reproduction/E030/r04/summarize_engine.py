#!/usr/bin/env python3
"""E030-r04 engine arm: paired S1 medians/ranges, candidate vs B002 control."""
import json
import statistics as st
import sys
from pathlib import Path

MET = ("fresh", "edit_py", "edit_md", "edit_mean", "long_read", "long_write", "medium_36000")


def load(p):
    b = json.load(open(p, encoding="utf-8"))
    return {"fresh": b["fresh"]["tok_s"], "edit_py": b["edit"]["py"], "edit_md": b["edit"]["md"],
            "edit_mean": (b["edit"]["py"] + b["edit"]["md"]) / 2,
            "long_read": b["long"]["read_tok_s"], "long_write": b["long"]["write_tok_s"],
            "medium_36000": b["medium"]["36000"]["tok_s"]}


def main():
    root = Path(sys.argv[1])
    pairs = []
    for d in sorted(root.glob("pair-*")):
        c, k = d / "control/bench.json", d / "candidate/bench.json"
        if c.is_file() and k.is_file():
            pairs.append((d.name, load(c), load(k)))
    if not pairs:
        raise SystemExit("no pairs")
    lines = ["# E030-r04 engine arm", "", f"root: `{root}`", "",
             "| Metric | Control median [min, max] | Candidate median [min, max] | Paired median | Pair values |",
             "| --- | --- | --- | ---: | --- |"]
    out = {"pairs": len(pairs), "metrics": {}}
    for m in MET:
        cv = [p[1][m] for p in pairs]
        kv = [p[2][m] for p in pairs]
        deltas = [100 * (p[2][m] / p[1][m] - 1) for p in pairs]
        out["metrics"][m] = {"control": {"median": st.median(cv), "min": min(cv), "max": max(cv)},
                             "candidate": {"median": st.median(kv), "min": min(kv), "max": max(kv)},
                             "paired_median": st.median(deltas), "pairs": deltas}
        lines.append(f"| {m} | {st.median(cv):.3f} [{min(cv):.3f}, {max(cv):.3f}] | "
                     f"{st.median(kv):.3f} [{min(kv):.3f}, {max(kv):.3f}] | {st.median(deltas):+.2f}% | "
                     + ", ".join(f"{d:+.2f}" for d in deltas) + " |")
    (root / "summary.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
    (root / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
