#!/usr/bin/env python3
"""B001 repeatability summary: read repeat-*/control/bench.json and print medians/ranges plus reference deltas."""
import json, statistics, sys
from pathlib import Path

ART = Path(sys.argv[1] if len(sys.argv) > 1 else "/home/trav/p100-research/artifacts/B001")
REF = {  # docs/GUIDE.md, "IQ3_S, 64 GB mode, 256k" column
    "fresh.tok_s": 63.8, "edit.py": 93.6, "edit.md": 99.2, "long.read_tok_s": 807,
    "long.write_tok_s": 57.4, "medium.6000": 628, "medium.12000": 741, "medium.18000": 795,
    "medium.24000": 736, "medium.36000": 898, "medium.48000": 825, "medium.72000": 862,
}

def flatten(d):
    out = {"fresh.tok_s": d["fresh"]["tok_s"], "edit.py": d["edit"]["py"], "edit.md": d["edit"]["md"],
           "long.read_tok_s": d["long"]["read_tok_s"], "long.write_tok_s": d["long"]["write_tok_s"],
           "long.prompt_n": d["long"]["prompt_n"]}
    for k, v in d.get("medium", {}).items():
        out["medium." + k] = v["tok_s"]
    if d.get("image"):
        out["image.first_s"] = d["image"]["first_s"]
        out["image.write_tok_s"] = d["image"]["write_tok_s"]
    return out

runs = []
for run in sorted(ART.glob("repeat-*")):
    p = run / "control" / "bench.json"
    if not p.exists():
        continue
    d = json.loads(p.read_text())
    f = flatten(d)
    prow = {"run": run.name, **f}
    cmd = run / "control" / "commands.txt"
    if cmd.exists():
        for line in cmd.read_text().splitlines():
            if line.startswith("load_s="):
                prow["load_s"] = int(line.split("=")[1])
    g = run / "control" / "greedy.json"
    if g.exists():
        j = json.loads(g.read_text())
        prow["greedy_text"] = (j["choices"][0]["message"].get("content") or "").strip()
    s = run / "control" / "stream.json"
    if s.exists():
        prow["ttft_s"] = json.loads(s.read_text()).get("ttft_s")
    runs.append(prow)

keys = [k for k in runs[0] if k not in ("run", "greedy_text")] if runs else []
print(f"runs: {len(runs)} ({', '.join(r['run'] for r in runs)})")
print(f"{'metric':<22}{'median':>10}{'min':>10}{'max':>10}{'cv%':>8}{'ref':>9}{'d%':>8}  n")
for k in keys:
    vals = [r[k] for r in runs if r.get(k) is not None]
    if not vals:
        continue
    med = statistics.median(vals)
    cv = (statistics.pstdev(vals) / med * 100) if len(vals) > 1 and med else 0
    ref = REF.get(k)
    d = (med / ref - 1) * 100 if ref else None
    print(f"{k:<22}{med:>10.2f}{min(vals):>10.2f}{max(vals):>10.2f}{cv:>8.2f}"
          f"{(f'{ref:g}' if ref else '-'):>9}{(f'{d:+.1f}' if d is not None else '-'):>8}  {len(vals)}")
texts = {r.get("greedy_text") for r in runs}
print("greedy outputs identical across runs:", len(texts) == 1 and None not in texts)
for r in runs:
    print(" ", r["run"], "greedy:", repr((r.get("greedy_text") or "")[:60]))
