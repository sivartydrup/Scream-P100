#!/usr/bin/env python3
"""E030-r04 microbench summary: control vs hand-scheduled IQ3_S row kernel."""
import csv
import statistics as st
import sys
from collections import defaultdict
from pathlib import Path


def load(p):
    out = {}
    for row in csv.DictReader(open(p, encoding="utf-8")):
        key = (row["shape"], int(row["T"]))
        out[key] = {"median": float(row["median_ms"]), "min": float(row["min_ms"]),
                    "max": float(row["max_ms"]), "floor": float(row["floor_ms"]),
                    "jobs": int(row["jobs"]), "bytes": float(row["bytes"])}
    return out


def main():
    root = Path(sys.argv[1])
    runs = {
        "ctl": [load(root / "ctl-run1.csv"), load(root / "ctl-run2.csv")],
        "sched": [load(root / "sched-run1.csv"), load(root / "sched-run2.csv")],
    }
    keys = sorted(runs["ctl"][0])
    lines = ["# E030-r04 microbench", "",
             "| Shape | T | Control ms [run1, run2] | Scheduled ms [run1, run2] | Delta | Gate |",
             "| --- | ---: | --- | --- | ---: | --- |"]
    gate = {}
    for shape, T in keys:
        c = [r[(shape, T)]["median"] for r in runs["ctl"]]
        s = [r[(shape, T)]["median"] for r in runs["sched"]]
        delta = 100 * (st.median(s) / st.median(c) - 1)
        g = ""
        if shape == "gu" and T == 4:
            g = "PASS" if delta <= -10 else "FAIL"
            gate["gu_t4"] = delta <= -10
        if shape == "down" and T == 4:
            g = "PASS" if delta <= 3 else "FAIL"
            gate["down_t4"] = delta <= 3
        lines.append(f"| {shape} | {T} | {c[0]:.6f}, {c[1]:.6f} | {s[0]:.6f}, {s[1]:.6f} | "
                     f"{delta:+.2f}% | {g} |")
    lines += ["", f"Gate: {gate}",
              "E030-r01 run-06 GGUF reference: T=2 0.0861, T=4 0.2108, T=16 1.2916 ms."]
    text = "\n".join(lines)
    (root / "summary.md").write_text(text + "\n", encoding="utf-8")
    print(text)


if __name__ == "__main__":
    main()
