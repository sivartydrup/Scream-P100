#!/usr/bin/env python3
"""I065-r01: growing-cell A/B vs control, final-turn logits, and S1 vs the I067 5,000 arm."""
import argparse
import json
import math
import re
import statistics as st
import struct
from pathlib import Path

ARMS = ("control", "A", "A2", "B")
PARK = re.compile(r"conversation cache: parked (\d+) tokens in ([\d.]+) ms, parked=\d+ bytes=(\d+)")
EVICT = re.compile(r"conversation cache: evicted (\d+) tokens")
S1_METRICS = ("fresh", "edit_mean", "long_read", "long_write", "medium_36000")


def read_logits(p):
    b = Path(p).read_bytes()
    return struct.unpack(f"<{len(b) // 4}f", b)


def compare_logits(a, b):
    if len(a) != len(b):
        return {"error": f"length {len(a)} vs {len(b)}"}
    top_a = max(range(len(a)), key=a.__getitem__)
    top_b = max(range(len(b)), key=b.__getitem__)
    max_d = max(abs(x - y) for x, y in zip(a, b))

    def softmax(v):
        m = max(v)
        e = [math.exp(x - m) for x in v]
        return e, m + math.log(sum(e))

    ea, la = softmax(a)
    eb, lb = softmax(b)
    sa = sum(ea)
    kl = sum((ea[i] / sa) * ((a[i] - la) - (b[i] - lb)) for i in range(len(a)) if ea[i])
    return {"max_abs_delta": max_d, "top1_a": top_a, "top1_b": top_b, "top1_agree": top_a == top_b, "kl": kl}


def cache_events(log):
    parks, evicts = [], []
    for ln in Path(log).read_text(encoding="utf-8", errors="replace").splitlines():
        m = PARK.search(ln)
        if m:
            parks.append({"tokens": int(m.group(1)), "bytes": int(m.group(3))})
        m = EVICT.search(ln)
        if m:
            evicts.append(int(m.group(1)))
    return {"parks": parks, "evicts": evicts}


def turn_rows(r):
    rows = []
    for q in r["requests"]:
        t = q.get("timings") or {}
        d = q.get("done") or {}
        rows.append({"turn": q.get("turn"), "ttft": q.get("ttft_s"),
                     "cache_n": t.get("cache_n"), "read": d.get("evaluated"), "reused": d.get("reused")})
    return rows


def load_bench(p):
    b = json.load(open(p, encoding="utf-8"))
    return {"fresh": b["fresh"]["tok_s"], "edit_mean": (b["edit"]["py"] + b["edit"]["md"]) / 2,
            "long_read": b["long"]["read_tok_s"], "long_write": b["long"]["write_tok_s"],
            "medium_36000": b["medium"]["36000"]["tok_s"]}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    ap.add_argument("--i067", default="/home/trav/p100-research/artifacts/I067/r01")
    args = ap.parse_args()
    root = Path(args.root).resolve()
    summary = {"root": str(root), "growing": {}, "logits": {}, "s1": {}}

    reps = {}
    for arm in ARMS:
        ds = sorted((root / "growing" / arm).glob("rep-*"))
        reps[arm] = [json.load(open(d / "result.json", encoding="utf-8")) for d in ds if (d / "result.json").is_file()]
        reps[arm] = [r for r in reps[arm] if r.get("valid")]
    for arm in ARMS:
        if not reps[arm]:
            continue
        turns = [turn_rows(r) for r in reps[arm]]
        n = min(len(t) for t in turns)
        per_turn = []
        for i in range(n):
            per_turn.append({"turn": turns[0][i]["turn"],
                             "ttft_median": st.median(t[i]["ttft"] for t in turns),
                             "ttft_values": [t[i]["ttft"] for t in turns],
                             "cache_n": [t[i]["cache_n"] for t in turns],
                             "read": [t[i]["read"] for t in turns]})
        summary["growing"][arm] = {
            "reps": len(reps[arm]), "turns": per_turn,
            "wall_median": st.median(r["session_wall_s"] for r in reps[arm]),
            "turns_only_median": st.median(sum(t[i]["ttft"] for i in range(1, n)) for t in turns),
            "final_texts": [r.get("final_text") for r in reps[arm]],
            "events": [cache_events(root / "growing" / arm / f"rep-{i + 1:02d}" / "engine.log")
                       for i in range(len(reps[arm]))],
        }
    # logits control vs A/A2/B at the final request (turn 9)
    for arm in ("A", "A2", "B"):
        if not reps["control"] or not reps[arm]:
            continue
        pairs = []
        for i in range(min(len(reps["control"]), len(reps[arm]))):
            cd = root / "growing" / "control" / f"rep-{i+1:02d}" / f"logits.{len(reps['control'][i]['requests'])-1}"
            ad = root / "growing" / arm / f"rep-{i+1:02d}" / f"logits.{len(reps[arm][i]['requests'])-1}"
            if cd.is_file() and ad.is_file():
                pairs.append({"rep": i + 1, "result": compare_logits(read_logits(cd), read_logits(ad))})
        summary["logits"][arm] = pairs

    # S1: the candidate variant vs I067-r01's 5,000 MiB arm
    s1_arms = [p.name for p in sorted((root / "s1").glob("*")) if p.is_dir()]
    i067 = Path(args.i067) / "summary.json"
    ctrl = None
    if i067.is_file():
        ctrl = json.load(open(i067, encoding="utf-8")).get("arms", {}).get("5000", {}).get("metrics")
    for variant in s1_arms:
        reps_ = sorted((root / "s1" / variant).glob("repeat-*"))
        vals = [load_bench(d / "bench.json") for d in reps_ if (d / "bench.json").is_file()]
        if not vals:
            continue
        agg = {}
        for m in S1_METRICS:
            xs = [v[m] for v in vals]
            agg[m] = {"median": st.median(xs), "min": min(xs), "max": max(xs), "values": xs}
        deltas = {}
        if ctrl:
            for m in S1_METRICS:
                deltas[m] = 100 * (agg[m]["median"] / ctrl[m]["median"] - 1)
        summary["s1"][variant] = {"reps": len(vals), "metrics": agg, "delta_vs_i067_5000_pct": deltas}
    json.dump(summary, open(root / "summary.json", "w", encoding="utf-8"), indent=1)

    lines = ["# I065-r01 checkpoint placement", ""]
    g = summary["growing"]
    if g:
        arms = [a for a in ARMS if a in g and a != "control"]
        lines += ["| Turn | Control TTFT s | " + " | ".join(f"{a} TTFT s" for a in arms)
                  + " | " + " | ".join(f"{a} reuse/read" for a in arms) + " |",
                  "| ---: | ---: | " + " | ".join("---:" for _ in arms) + " | "
                  + " | ".join("---" for _ in arms) + " |"]
        n = len(g["control"]["turns"])
        for i in range(n):
            c = g["control"]["turns"][i]
            vals = [g[a]["turns"][i]["ttft_median"] for a in arms]
            reuse = [f"{g[a]['turns'][i]['cache_n'][0]}/{g[a]['turns'][i]['read'][0]}" for a in arms]
            lines.append(f"| {c['turn']} | {c['ttft_median']:.3f} | "
                         + " | ".join(f"{v:.3f}" for v in vals) + " | " + " | ".join(reuse) + " |")
        for arm in ARMS:
            if arm in g:
                print_arm = g[arm]
                ev = [e for r in print_arm["events"] for e in r["evicts"]]
                parks = [p for r in print_arm["events"] for p in r["parks"]]
                lines.append(f"- {arm}: wall {print_arm['wall_median']:.1f} s, turns-only "
                             f"{print_arm['turns_only_median']:.1f} s, parks {len(parks)} "
                             f"{[p['bytes'] for p in parks]}, evictions {len(ev)} {ev}")
        for arm in ("A", "A2", "B"):
            for x in summary["logits"].get(arm, []):
                r = x["result"]
                lines.append(f"- logit control vs {arm} rep {x['rep']}: top-1 agree {r['top1_agree']}, "
                             f"max |Δ| {r['max_abs_delta']:.3f}, KL {r['kl']:.6f}")
        texts = {a: set(g[a]["final_texts"]) for a in g}
        lines.append(f"- final text distinct sets: " + "; ".join(f"{a}: {len(t)}" for a, t in texts.items()))
    if summary["s1"]:
        lines += ["", "| S1 metric | I065 median | I067 5,000 median | Delta |", "| --- | ---: | ---: | ---: |"]
        for variant, v in summary["s1"].items():
            for m in S1_METRICS:
                d = v["delta_vs_i067_5000_pct"].get(m)
                base = ctrl[m]["median"] if ctrl else float("nan")
                lines.append(f"| {variant} {m} | {v['metrics'][m]['median']:.2f} | {base:.2f} | "
                             f"{d:+.2f}% |" if d is not None else f"| {variant} {m} | {v['metrics'][m]['median']:.2f} | - | - |")
    (root / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
