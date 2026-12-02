#!/usr/bin/env python3
"""B002 S1: per-metric medians/ranges over the fresh loads and parity against I040/B001."""
import argparse
import json
import statistics as st
from pathlib import Path

B001 = {
    "fresh": 65.70, "edit_py": 92.60, "edit_md": 98.35, "edit_mean": 95.48,
    "long_read": 1021.3, "long_write": 60.30, "medium_36000": 1003.0,
}
def load_i040(path):
    vals = {m: [] for m in ("fresh", "edit_py", "edit_md", "edit_mean",
                            "long_read", "long_write", "medium_36000")}
    root = Path(path)
    for d in sorted(root.glob("pair-*/candidate")):
        b = d / "bench.json"
        if not b.is_file():
            continue
        x = load_bench(b)
        for m in vals:
            vals[m].append(x[m])
    if not vals["fresh"]:
        raise SystemExit(f"no I040 candidate bench.json under {root}")
    return vals


METRICS = ("fresh", "edit_py", "edit_md", "edit_mean", "long_read", "long_write", "medium_36000")


def load_bench(p):
    b = json.load(open(p, encoding="utf-8"))
    return {
        "fresh": b["fresh"]["tok_s"],
        "edit_py": b["edit"]["py"],
        "edit_md": b["edit"]["md"],
        "edit_mean": (b["edit"]["py"] + b["edit"]["md"]) / 2,
        "long_read": b["long"]["read_tok_s"],
        "long_write": b["long"]["write_tok_s"],
        "medium_36000": b["medium"]["36000"]["tok_s"],
    }


def text(p):
    p = Path(p)
    x = json.load(open(p, encoding="utf-8"))
    if p.name == "stream.json":
        return x.get("text")
    return (x["choices"][0]["message"].get("content") or "")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    ap.add_argument("--i040", default="/home/trav/p100-research/artifacts/I040/r01")
    args = ap.parse_args()
    root = Path(args.root).resolve()
    i040 = load_i040(args.i040)
    reps = []
    for d in sorted(root.glob("repeat-*")):
        b = d / "bench.json"
        if b.is_file():
            reps.append((d.name, load_bench(b), d))
    if not reps:
        raise SystemExit("no bench.json under repeat-*")

    out = {"root": str(root), "repeats": [r[0] for r in reps], "metrics": {}, "parity": {}}
    for m in METRICS:
        vals = [r[1][m] for r in reps]
        out["metrics"][m] = {
            "median": st.median(vals), "min": min(vals), "max": max(vals), "values": vals,
            "i040_median": st.median(i040[m]),
            "vs_i040_pct": 100 * (st.median(vals) / st.median(i040[m]) - 1),
            "b001": B001[m],
            "vs_b001_pct": 100 * (st.median(vals) / B001[m] - 1),
        }

    # parity: every repeat must match every other and the I040 candidate arms.
    ref = {}
    for f in ("greedy.json", "stream.json", "parity.json"):
        i040_texts = set()
        for pd in sorted(Path(args.i040).glob("pair-*/candidate")):
            fp = pd / f
            if fp.is_file():
                i040_texts.add(text(fp))
        ours = {}
        for name, _, d in reps:
            fp = d / f
            ours[name] = text(fp) if fp.is_file() else None
        vals = set(v for v in ours.values() if v is not None)
        out["parity"][f] = {
            "all_repeats_equal": len(vals) == 1,
            "n_texts": len(vals),
            "matches_i040_candidate": bool(vals) and vals <= i040_texts,
            "i040_candidates": len(i040_texts),
            "sample": (next(iter(vals)) if vals else None),
        }

    out["load_s"] = []
    for name, _, d in reps:
        c = (d / "commands.txt").read_text(encoding="utf-8") if (d / "commands.txt").is_file() else ""
        for line in c.splitlines():
            if line.startswith("load_s="):
                out["load_s"].append({"repeat": name, "load_s": int(line.split("=", 1)[1])})
    out["passed"] = all(v["all_repeats_equal"] and v["matches_i040_candidate"]
                        for v in out["parity"].values())
    json.dump(out, open(root / "summary-s1.json", "w", encoding="utf-8"), indent=1)

    lines = ["# B002-r01 S1", "", f"root: `{root}`", "",
             "| Metric | B002 median [min, max] | vs I040 median | B001 | vs B001 |",
             "| --- | --- | ---: | ---: | ---: |"]
    names = {"fresh": "Fresh writing (tok/s)", "edit_py": "Edit Python (tok/s)",
             "edit_md": "Edit Markdown (tok/s)", "edit_mean": "Mean edit (tok/s)",
             "long_read": "Long read 38,862 tok (tok/s)", "long_write": "Write after read (tok/s)",
             "medium_36000": "Medium 36k read (tok/s)"}
    for m in METRICS:
        x = out["metrics"][m]
        lines.append(f"| {names[m]} | {x['median']:.2f} [{x['min']:.2f}, {x['max']:.2f}] | "
                     f"{x['vs_i040_pct']:+.2f}% | {x['b001']:.2f} | {x['vs_b001_pct']:+.2f}% |")
    lines += ["", f"Parity: {'PASS' if out['passed'] else 'FAIL'}"]
    for f, x in out["parity"].items():
        lines.append(f"- `{f}`: repeats equal {x['all_repeats_equal']}, "
                     f"I040 candidate match {x['matches_i040_candidate']} ({x['n_texts']} distinct)")
    lines += ["", "Loads: " + ", ".join(f"{x['repeat']} {x['load_s']} s" for x in out["load_s"])]
    (root / "summary-s1.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
