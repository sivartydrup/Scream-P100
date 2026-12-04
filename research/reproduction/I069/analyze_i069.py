#!/usr/bin/env python3
"""I069-r01: A2 dual-shape base-read checkpoint. Growing, S1, switch and S0 gates."""
import argparse
import json
import math
import re
import statistics as st
import struct
from pathlib import Path

ARMS = ("control", "dual")
S1_METRICS = ("fresh", "edit_mean", "long_read", "long_write", "medium_36000")
SMALL_TAILS = (1, 2, 4, 6, 7, 8)          # turns with a small new tool result (I065-r01)
LONG_TAILS = (3, 5)                        # the two ~400-token tool results
PARK = re.compile(r"conversation cache: parked (\d+) tokens in ([\d.]+) ms, parked=\d+ bytes=(\d+)")
EVICT = re.compile(r"conversation cache: evicted (\d+) tokens")


def read_logits(p):
    b = Path(p).read_bytes()
    return struct.unpack(f"<{len(b) // 4}f", b)


def compare_logits(a, b):
    if len(a) != len(b):
        return {"error": f"length {len(a)} vs {len(b)}"}
    top_a = max(range(len(a)), key=a.__getitem__)
    top_b = max(range(len(b)), key=b.__getitem__)
    max_d = max(abs(x - y) for x, y in zip(a, b))
    m = max(a)
    ea = [math.exp(x - m) for x in a]
    la = m + math.log(sum(ea))
    mb = max(b)
    eb = [math.exp(x - mb) for x in b]
    lb = mb + math.log(sum(eb))
    sa = sum(ea)
    kl = sum((ea[i] / sa) * ((a[i] - la) - (b[i] - lb)) for i in range(len(a)) if ea[i])
    return {"max_abs_delta": max_d, "top1_a": top_a, "top1_b": top_b,
            "top1_agree": top_a == top_b, "kl": kl}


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


def load_bench(p):
    b = json.load(open(p, encoding="utf-8"))
    return {"fresh": b["fresh"]["tok_s"], "edit_mean": (b["edit"]["py"] + b["edit"]["md"]) / 2,
            "long_read": b["long"]["read_tok_s"], "long_write": b["long"]["write_tok_s"],
            "medium_36000": b["medium"]["36000"]["tok_s"],
            "medium_36000_ms": b["medium"]["36000"]["ms"]}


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
    return {"mem_available_min_kb": min(mem) if mem else None,
            "engine_rss_max_kb": max(rss) if rss else None}


def load_s(commands):
    for ln in Path(commands).read_text(encoding="utf-8", errors="replace").splitlines():
        if ln.startswith("load_s="):
            return int(ln.split("=", 1)[1])
    return None


def text(p):
    x = json.load(open(p, encoding="utf-8"))
    if p.name == "stream.json":
        return x.get("text")
    return (x["choices"][0]["message"].get("content") or "")


def pct(b, c):
    return 100 * (b / c - 1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    ap.add_argument("--i066", default="/home/trav/p100-research/artifacts/I066/r01")
    args = ap.parse_args()
    root = Path(args.root).resolve()
    out = {"root": str(root), "growing": {}, "s1": {}, "switch": {}, "s0": {}, "gates": {}}

    # ---------------- growing ----------------
    reps = {}
    for arm in ARMS:
        ds = sorted((root / "growing" / arm).glob("rep-*"))
        reps[arm] = [(d, json.load(open(d / "result.json", encoding="utf-8")))
                     for d in ds if (d / "result.json").is_file()]
        reps[arm] = [(d, r) for d, r in reps[arm] if r.get("valid")]
    g = out["growing"]
    for arm in ARMS:
        if not reps[arm]:
            continue
        per_turn = []
        n = min(len(r["requests"]) for _, r in reps[arm])
        for i in range(n):
            xs = [r["requests"][i]["ttft_s"] for _, r in reps[arm]]
            q0 = reps[arm][0][1]["requests"][i]
            per_turn.append({"turn": q0.get("turn"), "ttft_median": st.median(xs), "ttft_values": xs,
                             "cache_n": [(r["requests"][i].get("timings") or {}).get("cache_n")
                                         for _, r in reps[arm]],
                             "read": [(r["requests"][i].get("timings") or {}).get("prompt_n")
                                      for _, r in reps[arm]]})
        walls = [r["session_wall_s"] for _, r in reps[arm]]
        turns_only = [sum(r["requests"][i]["ttft_s"] for i in range(1, n)) for _, r in reps[arm]]
        g[arm] = {"reps": len(reps[arm]), "turns": per_turn,
                  "wall_median": st.median(walls), "wall_values": walls,
                  "turns_only_median": st.median(turns_only), "turns_only_values": turns_only,
                  "final_texts": [r.get("final_text") for _, r in reps[arm]],
                  "mem_available_min_kb": min((x["MemAvailable"] for _, r in reps[arm]
                                               for x in (q["host_ram"] for q in r["requests"]
                                                         if q.get("host_ram"))), default=None),
                  "engine_rss_max_kb": max((x["engine_kb"] for _, r in reps[arm]
                                            for x in (q["host_ram"] for q in r["requests"]
                                                      if q.get("host_ram"))), default=None),
                  "events": [cache_events(d / "engine.log") for d, _ in reps[arm]]}
    if all(a in g for a in ARMS):
        n = min(len(g["control"]["turns"]), len(g["dual"]["turns"]))
        base0 = pct(g["dual"]["turns"][0]["ttft_median"], g["control"]["turns"][0]["ttft_median"])
        base_texts = {a: [r["requests"][0]["text"] for _, r in reps[a]] for a in ARMS}
        base_text_ok = len({t for v in base_texts.values() for t in v}) == 1
        t1c, t1d = g["control"]["turns"][1], g["dual"]["turns"][1]
        pairs = []
        for i in range(min(len(reps["control"]), len(reps["dual"]))):
            c = reps["control"][i][0] / f"logits.{len(reps['control'][i][1]['requests']) - 1}"
            b = reps["dual"][i][0] / f"logits.{len(reps['dual'][i][1]['requests']) - 1}"
            if c.is_file() and b.is_file():
                pairs.append({"rep": i + 1, "result": compare_logits(read_logits(c), read_logits(b))})
        max_delta = max((p["result"].get("max_abs_delta", 1) for p in pairs), default=None)
        kl_max = max((p["result"].get("kl", 0) for p in pairs), default=None)
        texts = {a: set(g[a]["final_texts"]) for a in ARMS}
        text_ok = len(set().union(*texts.values())) == 1
        cold = []
        for arm in ARMS:
            for d, _ in reps[arm]:
                for m in re.finditer(r"I069 dual\d* cold (\d+) from (\d+) \((\d+) rows, (\d+) bytes\) in ([\d.]+) ms",
                                     (d / "engine.log").read_text(encoding="utf-8", errors="replace")):
                    cold.append({"arm": arm, "body": int(m.group(1)), "from": int(m.group(2)),
                                 "rows": int(m.group(3)), "bytes": int(m.group(4)), "ms": float(m.group(5))})
        out["growing"]["delta"] = {
            "base_pct": base0, "base_text_identical": base_text_ok,
            "base_texts": {a: v[0][:80] for a, v in base_texts.items()},
            "turn1_control": t1c, "turn1_dual": t1d,
            "logits": pairs, "max_abs_delta": max_delta, "kl_max": kl_max,
            "final_text_identical": text_ok, "cold_builds": cold,
        }
        out["gates"]["growing"] = {
            "base_text_identical": base_text_ok,
            "base_read_within_3pct": abs(base0) <= 3.0,
            "turn1_reuses_32768": all(v == 32768 for v in t1d["cache_n"]),
            "turn1_read_le_200": all(v is not None and v <= 200 for v in t1d["read"]),
            "turn1_ttft_le_2.5s": t1d["ttft_median"] <= 2.5,
            "final_logits_bitwise": max_delta == 0,
            "final_text_identical": text_ok,
        }

    # ---------------- S1 ----------------
    s1 = out["s1"]
    for arm in ARMS:
        ds = sorted((root / "s1" / arm).glob("repeat-*"))
        vals = [load_bench(d / "bench.json") for d in ds if (d / "bench.json").is_file()]
        if not vals:
            continue
        agg = {}
        for m in S1_METRICS + ("medium_36000_ms",):
            xs = [v[m] for v in vals]
            agg[m] = {"median": st.median(xs), "min": min(xs), "max": max(xs), "values": xs}
        rams = [host_ram(d / "host-ram.csv") for d in ds if (d / "host-ram.csv").is_file()]
        ev = [cache_events(d / "engine.log") for d in ds if (d / "engine.log").is_file()]
        s1[arm] = {"reps": len(vals), "metrics": agg,
                   "parks": sum(len(e["parks"]) for e in ev),
                   "park_bytes": [p["bytes"] for e in ev for p in e["parks"]],
                   "evicted_tokens": [t for e in ev for t in e["evicts"]],
                   "mem_available_min_kb": min((r["mem_available_min_kb"] for r in rams
                                                if r["mem_available_min_kb"]), default=None),
                   "engine_rss_max_kb": max((r["engine_rss_max_kb"] for r in rams
                                             if r["engine_rss_max_kb"]), default=None),
                   "load_s": [load_s(d / "commands.txt") for d in ds if (d / "commands.txt").is_file()],
                   "probes": {name: [text(d / name) for d in ds if (d / name).is_file()]
                              for name in ("greedy.json", "stream.json", "parity.json")}}
    if all(a in s1 for a in ARMS):
        deltas = {m: pct(s1["dual"]["metrics"][m]["median"], s1["control"]["metrics"][m]["median"])
                  for m in S1_METRICS + ("medium_36000_ms",)}
        probe = {}
        for name in ("greedy.json", "stream.json", "parity.json"):
            c, b = s1["control"]["probes"][name], s1["dual"]["probes"][name]
            probe[name] = {"control_distinct": len(set(c)), "B_distinct": len(set(b)),
                           "cross_arm_equal": sorted(set(c)) == sorted(set(b))}
        out["s1"]["delta_pct_dual_vs_control"] = deltas
        out["s1"]["probes"] = probe
        four = [m for m in S1_METRICS if m != "medium_36000"]
        out["gates"]["s1"] = {
            "four_metrics_within_0.5pct": all(abs(deltas[m]) <= 0.5 for m in four),
            "medium_wall_not_slower_0.5pct": deltas["medium_36000_ms"] <= 0.5,
            "no_guardrail_over_3pct": all(deltas[m] <= 3.0 for m in four + ["medium_36000_ms"]),
            "probe_texts_equal": all(p["cross_arm_equal"] for p in probe.values()),
        }

    # ---------------- switch ----------------
    sw = out["switch"]
    for arm in ARMS:
        ds = sorted((root / "switch" / arm).glob("rep-*"))
        rs = [(d, json.load(open(d / "result.json", encoding="utf-8")))
              for d in ds if (d / "result.json").is_file()]
        rs = [(d, r) for d, r in rs if r.get("valid")]
        if not rs:
            continue
        rows = []
        for d, r in rs:
            q = {x["turn"]: x for x in r["requests"]}
            ret = q.get("conv1-return") or {}
            ev = cache_events(d / "engine.log")
            ramps = [x["host_ram"] for x in r["requests"] if x.get("host_ram")]
            ramp = {"mem_available_min_kb": min((x["MemAvailable"] for x in ramps), default=None),
                    "engine_rss_max_kb": max((x["engine_kb"] for x in ramps), default=None)}
            lg = d / f"logits.{len(r['requests']) - 1}"
            rows.append({"rep": r["rep"], "return_ttft_s": ret.get("ttft_s"),
                         "return_cache_n": (ret.get("timings") or {}).get("cache_n"),
                         "return_read": ((ret.get("done") or {}).get("evaluated")
                                          if ret.get("done") else None),
                         "return_restored": [x["tokens"] for x in (ret.get("events") or {}).get("restored", [])],
                         "evictions": len(ev["evicts"]), "evicted_tokens": ev["evicts"],
                         "parks": len(ev["parks"]), "park_bytes_max": max((p["bytes"] for p in ev["parks"]), default=None),
                         "mem_available_min_kb": ramp["mem_available_min_kb"],
                         "engine_rss_max_kb": ramp["engine_rss_max_kb"],
                         "conv2_base_ttft_s": (q.get("conv2-base") or {}).get("ttft_s"),
                         "session_wall_s": r.get("session_wall_s"),
                         "final_text": r.get("final_text"), "logits": str(lg)})
        sw[arm] = rows
    i066 = Path(args.i066) / "cache-5000" / "switch" / "park"
    if all(a in sw for a in ARMS):
        bit = []
        for row in sw["control"]:
            ref = i066 / f"rep-{row['rep']:02d}" / "logits.4"
            if Path(row["logits"]).is_file() and ref.is_file():
                bit.append({"rep": row["rep"],
                            "result": compare_logits(read_logits(ref), read_logits(row["logits"]))})
        cross = []
        for rc in sw["control"]:
            for rb in sw["dual"]:
                if rc["rep"] == rb["rep"] and Path(rc["logits"]).is_file() and Path(rb["logits"]).is_file():
                    cross.append({"rep": rc["rep"],
                                  "result": compare_logits(read_logits(rc["logits"]), read_logits(rb["logits"]))})
        out["switch"]["control_vs_i066"] = bit
        out["switch"]["dual_vs_control"] = cross
        zero_ev = all(r["evictions"] == 0 for a in ARMS for r in sw[a])
        ctrl_ret = all(r["return_cache_n"] == 32768 and r["return_read"] == 145 for r in sw["control"])
        dual_ret = all(r["return_cache_n"] == 32768 and r["return_read"] == 145 for r in sw["dual"])
        dual_max = max((x["result"].get("max_abs_delta", 1) for x in cross), default=None)
        dual_text = len({r["final_text"] for a in ARMS for r in sw[a]}) == 1
        bitwise = all(x["result"].get("max_abs_delta") == 0 for x in bit) and bool(bit)
        out["gates"]["switch"] = {
            "zero_evictions": zero_ev,
            "control_return_32768_plus_145": ctrl_ret,
            "control_bitwise_vs_i066": bitwise,
            "dual_return_32768_plus_145": dual_ret,
            "dual_bitwise_vs_control": dual_max == 0,
            "final_text_identical": dual_text,
            "mem_available_above_32gib": all((r["mem_available_min_kb"] or 0) > 32 * 1024 * 1024
                                             for a in ARMS for r in sw[a]),
        }

    # ---------------- S0 ----------------
    d = root / "s0"
    if (d / "health.json").is_file():
        health = json.load(open(d / "health.json", encoding="utf-8"))
        greedy = json.load(open(d / "greedy.json", encoding="utf-8"))
        gtext = (greedy["choices"][0]["message"].get("content") or "").strip()
        cmds = (d / "commands.txt").read_text(encoding="utf-8", errors="replace") if (d / "commands.txt").is_file() else ""
        tail = cmds.split("leftovers:")[-1] if "leftovers:" in cmds else ""
        leftovers = []
        for ln in tail.splitlines():
            parts = ln.split(None, 2)
            if len(parts) >= 2 and (parts[1].startswith("strata-split-2") or
                                    (len(parts) == 3 and "serve/server.py" in parts[2])):
                leftovers.append(ln)
        out["s0"] = {"load_s": load_s(d / "commands.txt"),
                     "health_loaded": health.get("loaded"),
                     "greedy_text": gtext[:120], "greedy_wall_s": greedy.get("wall_s"),
                     "clean_shutdown": "leftovers:" in cmds and not leftovers,
                     "ctest": (root / "s0" / "ctest" / "ctest.log").is_file()}
        out["gates"]["s0"] = {"loaded": health.get("loaded") is True, "greedy_text": bool(gtext),
                              "clean_shutdown": out["s0"]["clean_shutdown"]}

    gate = out["gates"]
    passed = all(all(v.values()) if isinstance(v, dict) else bool(v)
                 for v in gate.values()) if gate else False
    out["decision"] = {"all_gates_pass": passed,
                       "pending": [k for k in ("growing", "s1", "switch", "s0") if k not in gate]}
    json.dump(out, open(root / "summary.json", "w", encoding="utf-8"), indent=1)

    # ---------------- markdown ----------------
    lines = ["# I069-r01 A2 dual-shape base-read checkpoint", ""]
    if "control" in g and "dual" in g:
        lines += ["| Turn | Control TTFT s | Dual TTFT s | Dual reuses/reads |",
                  "| ---: | ---: | ---: | --- |"]
        for i, c in enumerate(g["control"]["turns"]):
            b = g["dual"]["turns"][i] if i < len(g["dual"]["turns"]) else {"ttft_median": float("nan"), "cache_n": [None], "read": [None]}
            lines.append(f"| {c['turn']} | {c['ttft_median']:.3f} | {b['ttft_median']:.3f} | "
                         f"{b['cache_n'][0]}/{b['read'][0]} |")
        for arm in ARMS:
            x = g[arm]
            ev = [e for r in x["events"] for e in r["evicts"]]
            lines.append(f"- {arm}: wall {x['wall_median']:.1f} s, turns-only {x['turns_only_median']:.1f} s, "
                         f"evictions {len(ev)}")
        dd = g.get("delta", {})
        lines.append("")
        lines.append(f"- base read: {dd.get('base_pct', float('nan')):+.2f}%; base text identical: "
                     f"{dd.get('base_text_identical')}")
        lines.append(f"- base text control: {dd.get('base_texts', {}).get('control')!r}")
        lines.append(f"- base text dual:    {dd.get('base_texts', {}).get('dual')!r}")
        lines.append(f"- turn 1 control {((dd.get('turn1_control') or {}).get('ttft_median'))} s "
                     f"{((dd.get('turn1_control') or {}).get('cache_n'))}/{(dd.get('turn1_control') or {}).get('read')}; "
                     f"dual {((dd.get('turn1_dual') or {}).get('ttft_median'))} s "
                     f"{((dd.get('turn1_dual') or {}).get('cache_n'))}/{(dd.get('turn1_dual') or {}).get('read')}")
        for c in dd.get("cold_builds", []):
            lines.append(f"- cold build {c['arm']} rep: {c['body']} from {c['from']} ({c['rows']} rows, "
                         f"{c['bytes']} B) in {c['ms']:.0f} ms")
        for p in dd.get("logits", []):
            r = p["result"]
            lines.append(f"- final logits control vs dual rep {p['rep']}: top-1 agree {r.get('top1_agree')}, "
                         f"max |Δ| {r.get('max_abs_delta'):.3f}, KL {r.get('kl'):.6f}")
        lines.append(f"- final text identical across arms: {dd.get('final_text_identical')}")
    if s1:
        lines += ["", "| S1 metric | Control | Dual | Delta |", "| --- | ---: | ---: | ---: |"]
        for m in S1_METRICS + ("medium_36000_ms",):
            if "control" in s1 and "dual" in s1:
                c = s1["control"]["metrics"][m]["median"]
                b = s1["dual"]["metrics"][m]["median"]
                lines.append(f"| {m} | {c:.2f} | {b:.2f} | {pct(b, c):+.2f}% |")
    if sw:
        lines += ["", "| Arm | Rep | Return TTFT s | cache_n | read | Evictions | Parked max B | MemAvailable min MiB |",
                  "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |"]
        for arm in ARMS:
            for r in sw[arm]:
                lines.append(f"| {arm} | {r['rep']} | {r['return_ttft_s']:.3f} | {r['return_cache_n']} | "
                             f"{r['return_read']} | {r['evictions']} | {r['park_bytes_max']} | "
                             f"{(r['mem_available_min_kb'] or 0) / 1024:.0f} |")
        for x in out["switch"].get("control_vs_i066", []):
            r = x["result"]
            lines.append(f"- switch control vs I066 rep {x['rep']}: max |Δ| {r.get('max_abs_delta')}, KL {r.get('kl'):.6f}")
        for x in out["switch"].get("dual_vs_control", []):
            r = x["result"]
            lines.append(f"- switch dual vs control rep {x['rep']}: top-1 agree {r.get('top1_agree')}, "
                         f"max |Δ| {r.get('max_abs_delta'):.3f}, KL {r.get('kl'):.6f}")
    if out["s0"]:
        s = out["s0"]
        lines += ["", f"- S0: load {s['load_s']} s, health loaded {s['health_loaded']}, "
                      f"greedy {s['greedy_text']!r} ({s['greedy_wall_s']} s), clean shutdown {s['clean_shutdown']}, "
                      f"CTest log present {s['ctest']}"]
    lines += ["", "## Gates", ""]
    for cell, gs in gate.items():
        lines.append(f"- {cell}: " + ", ".join(f"{k}={v}" for k, v in gs.items()))
    lines.append("")
    lines.append(f"- decision: all gates pass = {passed}; pending {out['decision']['pending']}")
    (root / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
