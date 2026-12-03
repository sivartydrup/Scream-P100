#!/usr/bin/env python3
"""I067-r01: S1 on the matched 2,000 vs 5,000 MiB agent arm, plus the cited I066 switch cell."""
import argparse
import json
import re
import statistics as st
from pathlib import Path

ARMS = (2000, 5000)
METRICS = ("fresh", "edit_mean", "long_read", "long_write", "medium_36000")
B002 = {  # historical I040 S1 on c0edbf9b, 5 loads (median, min, max)
    "fresh": (65.68, 65.53, 65.82),
    "edit_mean": (106.85, 106.70, 107.375),
    "long_read": (1042.80, 1042.70, 1043.30),
    "long_write": (58.50, 58.30, 58.60),
    "medium_36000": (1023.0, 1022.0, 1023.0),
}
PARK = re.compile(r"conversation cache: parked (\d+) tokens in ([\d.]+) ms, parked=\d+ bytes=(\d+)")
EVICT = re.compile(r"conversation cache: evicted (\d+) tokens")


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
        "long_wall_s": b["long"].get("wall_s"),
    }


def text(p):
    p = Path(p)
    x = json.load(open(p, encoding="utf-8"))
    if p.name == "stream.json":
        return x.get("text")
    return (x["choices"][0]["message"].get("content") or "")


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


def host_ram(p):
    mem, rss = [], []
    for ln in Path(p).read_text(encoding="utf-8", errors="replace").splitlines():
        parts = ln.strip().rstrip(",").split(",")
        if len(parts) < 3:
            continue
        try:
            mem.append(int(parts[1]))
            rss.append(int(parts[2]))
        except ValueError:
            continue
    return {"mem_available_min_kb": min(mem) if mem else None, "engine_rss_max_kb": max(rss) if rss else None}


def load_s(commands):
    for ln in Path(commands).read_text(encoding="utf-8", errors="replace").splitlines():
        if ln.startswith("load_s="):
            return int(ln.split("=", 1)[1])
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    ap.add_argument("--i066", default="/home/trav/p100-research/artifacts/I066/r01")
    args = ap.parse_args()
    root = Path(args.root).resolve()
    summary = {"root": str(root), "arms": {}}
    vals = {}
    parity = {}
    for arm in ARMS:
        reps = sorted((root / "s1" / f"cache-{arm}").glob("repeat-*"))
        metrics, events, rams, loads = [], [], [], []
        for d in reps:
            b = d / "bench.json"
            if not b.is_file():
                continue
            metrics.append(load_bench(b))
            events.append(cache_events(d / "engine.log"))
            rams.append(host_ram(d / "host-ram.csv"))
            loads.append(load_s(d / "commands.txt"))
        if not metrics:
            summary["arms"][arm] = {"reps": 0}
            continue
        vals[arm] = metrics
        agg = {}
        for m in METRICS:
            xs = [x[m] for x in metrics]
            agg[m] = {"median": st.median(xs), "min": min(xs), "max": max(xs), "values": xs}
        summary["arms"][arm] = {
            "reps": len(metrics), "metrics": agg,
            "parks": sum(len(e["parks"]) for e in events),
            "park_bytes": [p["bytes"] for e in events for p in e["parks"]],
            "evicted_tokens": [t for e in events for t in e["evicts"]],
            "mem_available_min_kb": min((r["mem_available_min_kb"] for r in rams if r["mem_available_min_kb"]), default=None),
            "engine_rss_max_kb": max((r["engine_rss_max_kb"] for r in rams if r["engine_rss_max_kb"]), default=None),
            "load_s": loads,
            "long_wall_s": [x.get("long_wall_s") for x in metrics],
        }
        for name in ("greedy.json", "stream.json", "parity.json"):
            parity[f"{arm}/{name}"] = [text(d / name) for d in reps if (d / name).is_file()]
    summary["parity"] = {k: {"n_texts": len(set(v)), "sample": (v[0] or "")[:80] if v else None} for k, v in parity.items()}

    # gates vs the matched 2,000 arm
    gates = {}
    if 2000 in vals and 5000 in vals:
        for m in METRICS:
            c = summary["arms"][2000]["metrics"][m]
            k = summary["arms"][5000]["metrics"][m]
            delta = 100 * (k["median"] / c["median"] - 1)
            inside = B002[m][1] <= k["median"] <= B002[m][2]
            gates[m] = {"delta_pct": delta, "within_0_5_pct": abs(delta) <= 0.5,
                        "within_3_pct": abs(delta) <= 3.0,
                        "inside_b002_range": inside,
                        "b002": B002[m]}
    summary["gates"] = gates
    summary["parity_ok"] = all(v["n_texts"] == 1 for v in summary["parity"].values())
    ram_ok = all((summary["arms"][a].get("mem_available_min_kb") or 0) / 1024 > 32 * 1024
                 for a in summary["arms"] if summary["arms"][a].get("reps"))
    summary["ram_ok"] = ram_ok

    # I066 switch citation (5,000 MiB, 3 clean reps)
    i066 = Path(args.i066) / "summary.json"
    if i066.is_file():
        s = json.load(open(i066, encoding="utf-8"))
        b = s.get("budgets", {}).get("5000", {})
        summary["i066_switch"] = {
            "evictions": b.get("evictions"), "return_ttft_median": b.get("return_ttft_median"),
            "return_cache_n": b.get("return_cache_n"), "return_read": b.get("return_read"),
            "parks": b.get("parks"), "logit": s.get("return_logit", []),
        }
    json.dump(summary, open(root / "summary.json", "w", encoding="utf-8"), indent=1)

    lines = ["# I067-r01 agent-session 5,000 MiB validation", ""]
    lines += ["| Metric | 2,000 MiB median [min, max] | 5,000 MiB median [min, max] | Delta | <=0.5% | B002 range |",
              "| --- | --- | --- | ---: | --- | --- |"]
    for m in METRICS:
        if m not in gates:
            continue
        c = summary["arms"][2000]["metrics"][m]
        k = summary["arms"][5000]["metrics"][m]
        g = gates[m]
        lines.append(f"| {m} | {c['median']:.2f} [{c['min']:.2f}, {c['max']:.2f}] | {k['median']:.2f} [{k['min']:.2f}, {k['max']:.2f}] | "
                     f"{g['delta_pct']:+.2f}% | {'yes' if g['within_0_5_pct'] else 'NO'} | "
                     f"{'in' if g['inside_b002_range'] else 'OUT'} {B002[m][1]:.2f}-{B002[m][2]:.2f} |")
    for arm in ARMS:
        a = summary["arms"][arm]
        if not a.get("reps"):
            continue
        lines.append(f"- {arm}: parks {a['parks']} {a['park_bytes']}, evicted tokens {a['evicted_tokens']}, "
                     f"MemAvailable min {(a['mem_available_min_kb'] or 0) / 1024:.0f} MiB, RSS max {(a['engine_rss_max_kb'] or 0) / 1024:.0f} MiB, "
                     f"loads {a['load_s']} s, long-read wall {a['long_wall_s']}")
    lines.append(f"- parity: {'PASS' if summary['parity_ok'] else 'FAIL'} ({summary['parity']})")
    lines.append(f"- MemAvailable >32 GiB: {ram_ok}")
    if "i066_switch" in summary:
        s = summary["i066_switch"]
        lines.append(f"- switch (cited I066-r01 at 5,000): evictions {s['evictions']}, return TTFT {s['return_ttft_median']} s, "
                     f"cache_n {s['return_cache_n']}, read {s['return_read']}; logits bitwise vs 3,500 "
                     f"{[x['result']['kl'] for x in s['logit'] if 'result' in x]}")
    (root / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
