#!/usr/bin/env python3
"""E090-r01: screening and paired analysis of the speculation arms on the B002 S1 stack."""
import argparse
import json
import re
import statistics as st
from pathlib import Path

METRICS = ("fresh", "edit_py", "edit_md", "edit_mean", "long_read", "long_write", "medium_36000")
REQ = re.compile(
    r"slot \d+: prompt (\d+) tokens = (\d+) reused \+ (\d+) read in ([\d.]+) ms, "
    r"(\d+) generated in ([\d.]+) ms \(([\d.]+) tok/s\), drafts (\d+) of (\d+), "
    r"(\d+) rounds \((\d+) with lookup drafts, ([\d.]+) ms a round\)")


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


def draft_stats(log):
    acc = off = rounds = lk_rounds = gen = 0
    reqs = 0
    for line in Path(log).read_text(encoding="utf-8", errors="replace").splitlines():
        m = REQ.search(line)
        if not m:
            continue
        reqs += 1
        gen += int(m.group(5))
        acc += int(m.group(8))
        off += int(m.group(9))
        rounds += int(m.group(10))
        lk_rounds += int(m.group(11))
    return {"requests": reqs, "generated": gen, "drafts_accepted": acc, "drafts_offered": off,
            "rounds": rounds, "lookup_rounds": lk_rounds,
            "acceptance": (acc / off) if off else None,
            "tokens_per_round": (gen / rounds) if rounds else None}


def arm_dirs(root):
    return {p.name: p for p in sorted((root / "screen").glob("*")) if (p / "bench.json").is_file()}


def parity_of(dirs):
    out = {}
    for name in ("greedy.json", "stream.json", "parity.json"):
        texts = {a: text(d / name) for a, d in dirs.items() if (d / name).is_file()}
        ctrl = texts.get("A")
        out[name] = {"n_texts": len(set(texts.values())),
                     "per_arm": {a: (t == ctrl) for a, t in texts.items()} if ctrl else {},
                     "sample": (ctrl or "")[:80] if ctrl else None}
    return out


def pct(a, b):
    return 100 * (a / b - 1) if b else float("nan")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    args = ap.parse_args()
    root = Path(args.root).resolve()
    dirs = arm_dirs(root)
    if "A" not in dirs:
        raise SystemExit(f"no control arm A under {root}/screen")
    vals = {a: load_bench(d / "bench.json") for a, d in dirs.items()}
    ctrl = vals["A"]

    screen = {}
    for a in sorted(vals):
        screen[a] = {
            "metrics": vals[a],
            "delta_vs_A_pct": {m: pct(vals[a][m], ctrl[m]) for m in METRICS},
        }
        log = dirs[a] / "engine.log"
        if log.is_file():
            screen[a]["drafts"] = draft_stats(log)

    pairs = []
    for p in sorted((root / "pairs").glob("pair-*")):
        c, k = p / "control" / "bench.json", p / "candidate" / "bench.json"
        if c.is_file() and k.is_file():
            cv, kv = load_bench(c), load_bench(k)
            pairs.append({"pair": p.name,
                          "delta_pct": {m: pct(kv[m], cv[m]) for m in METRICS},
                          "control": cv, "candidate": kv})
    paired = {}
    if pairs:
        for m in METRICS:
            ds = [x["delta_pct"][m] for x in pairs]
            paired[m] = {"median_pct": st.median(ds), "min_pct": min(ds), "max_pct": max(ds),
                         "values": ds, "n": len(ds)}

    summary = {"root": str(root), "screen": screen, "parity": parity_of(dirs),
               "pairs": pairs, "paired": paired}
    json.dump(summary, open(root / "summary-screen.json", "w", encoding="utf-8"), indent=1)

    lines = ["# E090-r01 S1 screen", "", "| Arm | fresh | edit py | edit md | mean edit | long read | long write | medium 36k |",
             "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |"]
    for a in sorted(vals):
        v = vals[a]
        lines.append(f"| {a} | {v['fresh']:.2f} | {v['edit_py']:.2f} | {v['edit_md']:.2f} | "
                     f"{v['edit_mean']:.2f} | {v['long_read']:.1f} | {v['long_write']:.2f} | {v['medium_36000']:.0f} |")
    lines += ["", "| Arm | Δ fresh | Δ mean edit | Δ long read | Δ long write | Δ medium | drafts acc/off | tokens/round |",
              "| --- | ---: | ---: | ---: | ---: | ---: | --- | ---: |"]
    for a in sorted(vals):
        d = screen[a]["delta_vs_A_pct"]
        dr = screen[a].get("drafts", {})
        lines.append(f"| {a} | {d['fresh']:+.2f}% | {d['edit_mean']:+.2f}% | {d['long_read']:+.2f}% | "
                     f"{d['long_write']:+.2f}% | {d['medium_36000']:+.2f}% | "
                     f"{dr.get('drafts_accepted', 0)}/{dr.get('drafts_offered', 0)} | "
                     f"{dr.get('tokens_per_round', 0):.3f} |")
    par = summary["parity"]
    lines += ["", "Parity: " + "; ".join(f"{k}: {v['n_texts']} distinct" for k, v in par.items())]
    if pairs:
        lines += ["", "| Paired metric | median Δ | min Δ | max Δ | n |", "| --- | ---: | ---: | ---: | ---: |"]
        for m in METRICS:
            v = paired[m]
            lines.append(f"| {m} | {v['median_pct']:+.2f}% | {v['min_pct']:+.2f}% | {v['max_pct']:+.2f}% | {v['n']} |")
    (root / "summary-screen.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
