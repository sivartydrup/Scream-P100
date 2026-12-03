#!/usr/bin/env python3
"""I043-r01 analyzer: per-turn TTFT/reuse, evictions/parks, session wall time and parity."""
import argparse
import json
import math
import re
import statistics as st
import struct
from pathlib import Path

CELLS = ("growing", "rollback", "switch")
EVENT_RESTORED = re.compile(r"conversation cache: restored (\d+) tokens in ([\d.]+) ms")
EVENT_PARKED = re.compile(r"conversation cache: parked (\d+) tokens in ([\d.]+) ms, parked=\d+ bytes=(\d+)")
EVENT_EVICTED = re.compile(r"conversation cache: evicted (\d+) tokens")


def log_events(path):
    ev = {"restored": [], "parked": [], "evicted": []}
    p = Path(path)
    if not p.is_file():
        return ev
    for ln in p.read_text(encoding="utf-8", errors="replace").splitlines():
        m = EVENT_RESTORED.search(ln)
        if m:
            ev["restored"].append({"tokens": int(m.group(1)), "ms": float(m.group(2))})
        m = EVENT_PARKED.search(ln)
        if m:
            ev["parked"].append({"tokens": int(m.group(1)), "ms": float(m.group(2)), "bytes": int(m.group(3))})
        m = EVENT_EVICTED.search(ln)
        if m:
            ev["evicted"].append({"tokens": int(m.group(1))})
    return ev


def load_results(root):
    out = {}
    for cell in CELLS:
        out[cell] = {}
        for arm in ("full", "park"):
            reps = []
            for d in sorted((root / cell / arm).glob("rep-*")):
                p = d / "result.json"
                if p.is_file():
                    r = json.load(open(p, encoding="utf-8"))
                    if r.get("valid"):
                        r["log_events"] = log_events(d / "engine.log")
                        reps.append(r)
            if reps:
                out[cell][arm] = reps
    return out


def turn_row(r):
    t = r.get("timings") or {}
    d = r.get("done") or {}
    return {"turn": r.get("turn"), "ttft_s": r.get("ttft_s"), "wall_s": r.get("wall_s"),
            "prompt_n": t.get("prompt_n"), "cache_n": t.get("cache_n"), "prompt_ms": t.get("prompt_ms"),
            "predicted_n": t.get("predicted_n"), "predicted_per_second": t.get("predicted_per_second"),
            "engine_reused": d.get("reused"), "engine_read": d.get("evaluated"),
            "generated": d.get("generated")}


def read_logits(p):
    b = Path(p).read_bytes()
    if len(b) % 4:
        raise ValueError(f"{p}: not float32")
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
    return {"max_abs_delta": max_d, "top1_a": top_a, "top1_b": top_b, "top1_agree": top_a == top_b,
            "kl": kl}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    args = ap.parse_args()
    root = Path(args.root).resolve()
    res = load_results(root)
    summary = {"root": str(root), "cells": {}}

    if res["growing"]:
        cell = {"arms": {}}
        for arm, reps in res["growing"].items():
            turns = [[turn_row(q) for q in r["requests"]] for r in reps]
            n = min(len(t) for t in turns)
            rows = []
            for i in range(n):
                rows.append({
                    "turn": turns[0][i]["turn"],
                    "ttft_median": st.median(t[i]["ttft_s"] for t in turns),
                    "ttft_values": [t[i]["ttft_s"] for t in turns],
                    "cache_n": [t[i]["cache_n"] for t in turns],
                    "engine_read": [t[i]["engine_read"] for t in turns],
                    "engine_reused": [t[i]["engine_reused"] for t in turns],
                })
            cell["arms"][arm] = {
                "reps": len(reps), "turns": rows,
                "session_wall_median_s": st.median(r["session_wall_s"] for r in reps),
                "session_wall_values": [r["session_wall_s"] for r in reps],
                "final_texts": [r.get("final_text") for r in reps],
                "log_events": [r["log_events"] for r in reps],
                "requests_sha_by_turn": [[q.get("messages_sha256") for q in r["requests"]] for r in reps],
            }
        full, park = res["growing"].get("full", []), res["growing"].get("park", [])
        parity = {"text_equal_per_rep": None, "text_equal_all": None, "logit": []}
        if full and park:
            n = min(len(full), len(park))
            parity["text_equal_per_rep"] = [full[i].get("final_text") == park[i].get("final_text") for i in range(n)]
            parity["text_equal_all"] = len({r.get("final_text") for r in full + park}) == 1
            for i in range(n):
                fi = len(full[i]["requests"]) - 1
                pi = len(park[i]["requests"]) - 1
                fd = root / "growing" / "full" / f"rep-{i + 1:02d}" / f"logits.{fi}"
                pk = root / "growing" / "park" / f"rep-{i + 1:02d}" / f"logits.{pi}"
                if fd.is_file() and pk.is_file():
                    parity["logit"].append({"rep": i + 1, "result": compare_logits(read_logits(fd), read_logits(pk))})
                else:
                    parity["logit"].append({"rep": i + 1, "error": "missing dump"})
        cell["parity"] = parity
        summary["cells"]["growing"] = cell

    if res["rollback"]:
        cell = {"arms": {}}
        for arm, reps in res["rollback"].items():
            cell["arms"][arm] = {
                "reps": len(reps),
                "branch": [turn_row(r["requests"][-1]) for r in reps],
                "final_texts": [r.get("final_text") for r in reps],
                "log_events": [r["log_events"] for r in reps],
            }
        f, p = res["rollback"].get("full", []), res["rollback"].get("park", [])
        if f and p:
            cell["text_equal_per_rep"] = [f[i].get("final_text") == p[i].get("final_text")
                                          for i in range(min(len(f), len(p)))]
        summary["cells"]["rollback"] = cell

    if res["switch"]:
        cell = {"arms": {}}
        for arm, reps in res["switch"].items():
            cell["arms"][arm] = {
                "reps": len(reps),
                "requests": [[turn_row(q) for q in r["requests"]] for r in reps],
                "final_texts": [r.get("final_text") for r in reps],
                "log_events": [r["log_events"] for r in reps],
            }
        f, p = res["switch"].get("full", []), res["switch"].get("park", [])
        if f and p:
            cell["text_equal_per_rep"] = [f[i].get("final_text") == p[i].get("final_text")
                                          for i in range(min(len(f), len(p)))]
        summary["cells"]["switch"] = cell

    json.dump(summary, open(root / "summary.json", "w", encoding="utf-8"), indent=1)

    lines = ["# I043-r01 multi-turn session replay", ""]
    g = summary["cells"].get("growing")
    if g:
        lines += ["## Cell 1 — growing session", "",
                  "| Turn | Full TTFT s (med) | Park TTFT s (med) | Park cache_n | Park read tok |",
                  "| ---: | ---: | ---: | --- | --- |"]
        for i in range(len(g["arms"]["full"]["turns"])):
            ft = g["arms"]["full"]["turns"][i]
            pt = g["arms"]["park"]["turns"][i]
            lines.append(f"| {pt['turn']} | {ft['ttft_median']:.3f} | {pt['ttft_median']:.3f} | "
                         f"{','.join(str(x) for x in pt['cache_n'])} | {','.join(str(x) for x in pt['engine_read'])} |")
        lines += ["", f"Session wall median (turn 1 send to final token): full "
                      f"{g['arms']['full']['session_wall_median_s']:.1f} s, park "
                      f"{g['arms']['park']['session_wall_median_s']:.1f} s."]
        for arm in ("full", "park"):
            ev = g["arms"][arm]["log_events"]
            parks = [p["bytes"] for r in ev for p in r["parked"]]
            evicts = [e["tokens"] for r in ev for e in r["evicted"]]
            lines.append(f"- {arm} log: parks {len(parks)} {parks}, evictions {len(evicts)} {evicts}, "
                         f"restore events {sum(len(r['restored']) for r in ev)}")
        lines += [f"- Final text equal per rep: {g['parity']['text_equal_per_rep']}; all equal: {g['parity']['text_equal_all']}."]
        for x in g["parity"].get("logit", []):
            if "result" in x:
                r = x["result"]
                lines.append(f"- logit rep {x['rep']}: top-1 agree {r['top1_agree']}, max |Δ| {r['max_abs_delta']:.3f}, KL {r['kl']:.5f}")
            else:
                lines.append(f"- logit rep {x['rep']}: {x.get('error')}")
    r = summary["cells"].get("rollback")
    if r:
        lines += ["", "## Cell 2 — rollback/branch", ""]
        for arm, v in r["arms"].items():
            b = v["branch"][0]
            ev = v["log_events"][0]
            lines.append(f"- {arm}: branch TTFT {b['ttft_s']} s, cache_n {b['cache_n']}, prompt_n {b['prompt_n']}, "
                         f"engine reused/read {b['engine_reused']}/{b['engine_read']}, parks {len(ev['parked'])}, "
                         f"evictions {[e['tokens'] for e in ev['evicted']]}")
        if "text_equal_per_rep" in r:
            lines.append(f"- final text equal per rep: {r['text_equal_per_rep']}")
    s = summary["cells"].get("switch")
    if s:
        lines += ["", "## Cell 3 — project switch", ""]
        for arm, v in s["arms"].items():
            rows = v["requests"][0]
            ev = v["log_events"][0]
            lines.append(f"- {arm}: " + "; ".join(
                f"{x['turn']} TTFT {x['ttft_s']} cache_n {x['cache_n']} read {x['engine_read']}" for x in rows)
                + f"; log evictions {[e['tokens'] for e in ev['evicted']]}; parks {[p['bytes'] for p in ev['parked']]}")
        if "text_equal_per_rep" in s:
            lines.append(f"- final text equal per rep: {s['text_equal_per_rep']}")
    (root / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
