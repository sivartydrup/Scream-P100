#!/usr/bin/env python3
"""I060-r01: gate the S1 metrics against B002-r01 and extract conversation-cache park/evict counts."""
import argparse
import json
import re
import statistics as st
from pathlib import Path

# B002-r01 S1 on the I034 binary c0edbf9b, I040 stack profile (median, min, max) over 5 loads.
B002 = {
    "fresh": (65.68, 65.53, 65.82),
    "edit_mean": (106.85, 106.70, 107.375),
    "long_read": (1042.80, 1042.70, 1043.30),
    "long_write": (58.50, 58.30, 58.60),
    "medium_36000": (1023.0, 1022.0, 1023.0),
}
TOL = 0.005
PARK = re.compile(r"conversation cache: parked (\d+) tokens in (\d+) ms, parked=(\d+) bytes=(\d+)")
EVICT = re.compile(r"conversation cache: evicted (\d+) tokens")
RESTORE = re.compile(r"conversation cache: restored (\d+) tokens")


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


def cache_events(log):
    parks, evicts, restores, peak, final_parked = [], [], [], 0, None
    for line in Path(log).read_text(encoding="utf-8", errors="replace").splitlines():
        m = PARK.search(line)
        if m:
            parks.append({"tokens": int(m.group(1)), "ms": int(m.group(2)),
                          "parked": int(m.group(3)), "bytes": int(m.group(4))})
            peak = max(peak, int(m.group(4)))
            final_parked = int(m.group(3))
        m = EVICT.search(line)
        if m:
            evicts.append(int(m.group(1)))
        m = RESTORE.search(line)
        if m:
            restores.append(int(m.group(1)))
    return {"park_events": len(parks), "evict_events": len(evicts),
            "restore_events": len(restores), "parks": parks,
            "evicted_tokens": evicts, "peak_held_bytes": peak,
            "peak_held_mib": round(peak / (1 << 20), 1),
            "parked_after_last_event": final_parked}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True, help="artifact root holding s1/repeat-*")
    ap.add_argument("--b002", default="/home/trav/p100-research/artifacts/B002/s1")
    args = ap.parse_args()
    root = Path(args.root).resolve()
    ref = Path(args.b002)

    reps = []
    for d in sorted(root.glob("s1/repeat-*")):
        if not (d / "bench.json").is_file():
            continue
        reps.append((d.name, load_bench(d / "bench.json")))
    if not reps:
        raise SystemExit(f"no repeat-*/bench.json under {root}/s1")

    metrics = {}
    for m in B002:
        vals = [x[m] for _, x in reps]
        med = st.median(vals)
        bm, bmin, bmax = B002[m]
        inside = bmin <= med <= bmax
        pct = 100 * (med / bm - 1)
        metrics[m] = {"median": med, "min": min(vals), "max": max(vals),
                      "values": vals, "b002_median": bm, "b002_min": bmin,
                      "b002_max": bmax, "pct_vs_b002": pct,
                      "inside_b002_range": inside,
                      "within_0_5_pct": abs(pct) <= 100 * TOL,
                      "passed": inside and abs(pct) <= 100 * TOL}

    parity = {}
    for name in ("greedy.json", "stream.json", "parity.json"):
        cand = [text(d / name) for d in sorted(root.glob("s1/repeat-*")) if (d / name).is_file()]
        reftexts = [text(d / name) for d in sorted(ref.glob("repeat-*")) if (d / name).is_file()]
        parity[name] = {"n_texts": len(set(cand)),
                        "texts": cand,
                        "matches_b002": bool(cand) and len(set(cand)) == 1 and set(cand) <= set(reftexts),
                        "b002_sample": reftexts[0] if reftexts else None,
                        "sample": (cand[0] or "")[:120] if cand else None}

    cache = {}
    for d in sorted(root.glob("s1/repeat-*")):
        if (d / "engine.log").is_file():
            cache[d.name] = cache_events(d / "engine.log")
    refcache = {}
    for d in sorted(ref.glob("repeat-*")):
        if (d / "engine.log").is_file():
            refcache[d.name] = cache_events(d / "engine.log")

    gate = all(v["passed"] for v in metrics.values())
    parity_ok = all(p["matches_b002"] and p["n_texts"] == 1 for p in parity.values())
    summary = {"root": str(root), "repeats": [n for n, _ in reps],
               "metrics": metrics, "gate_metrics": gate,
               "parity": parity, "gate_parity": parity_ok,
               "cache_candidate": cache, "cache_b002": refcache,
               "passed": gate and parity_ok}
    out = root / "s1/summary-s1.json"
    json.dump(summary, open(out, "w", encoding="utf-8"), indent=1)

    lines = [f"# I060-r01 S1 summary ({root})", "",
             f"Repeats: {', '.join(n for n, _ in reps)}; gate = B002 min-max and ±0.5% of its median.", "",
             "| Metric | I060 median [min, max] | B002 median [min, max] | Delta | Inside B002 range | <=0.5% |",
             "| --- | --- | --- | ---: | --- | --- |"]
    for m, v in metrics.items():
        lines.append(f"| {m} | {v['median']:.2f} [{v['min']:.2f}, {v['max']:.2f}] | "
                     f"{v['b002_median']:.2f} [{v['b002_min']:.2f}, {v['b002_max']:.2f}] | "
                     f"{v['pct_vs_b002']:+.2f}% | {'yes' if v['inside_b002_range'] else 'NO'} | "
                     f"{'yes' if v['within_0_5_pct'] else 'NO'} |")
    lines += ["", f"Metric gate: {'PASS' if gate else 'FAIL'}; parity: {'PASS' if parity_ok else 'FAIL'}; "
                  f"overall: {'PASS' if summary['passed'] else 'FAIL'}", ""]
    for name, p in parity.items():
        lines.append(f"- {name}: {p['n_texts']} distinct text(s), matches B002: {p['matches_b002']}, "
                     f"sample {p['sample']!r}")
    lines += ["", "## Conversation cache (engine.log)", "",
              "| Repeat | Parks | Evicts | Restores | Peak held MiB | Evicted tokens | Parked last |",
              "| --- | ---: | ---: | ---: | ---: | --- | ---: |"]
    for n, c in cache.items():
        lines.append(f"| {n} | {c['park_events']} | {c['evict_events']} | {c['restore_events']} | "
                     f"{c['peak_held_mib']} | {c['evicted_tokens']} | {c['parked_after_last_event']} |")
    lines += ["", "B002 control (I034 c0edbf9b) per repeat:", ""]
    for n, c in refcache.items():
        lines.append(f"- {n}: parks {c['park_events']}, evicts {c['evict_events']}, restores {c['restore_events']}, "
                     f"peak {c['peak_held_mib']} MiB, evicted {c['evicted_tokens']}, "
                     f"parked after last event {c['parked_after_last_event']}")
    (root / "s1/summary-s1.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
