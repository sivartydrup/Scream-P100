#!/usr/bin/env python3
"""I064-r01: two-conversation 32K cache budget (2,000 vs 3,200/3,500 MiB, last-only)."""
import argparse
import json
import math
import re
import statistics as st
import struct
from pathlib import Path

BUDGETS = (3500, 4500, 5000)
EVENT_PARKED = re.compile(r"conversation cache: parked (\d+) tokens in ([\d.]+) ms, parked=\d+ bytes=(\d+)")
EVENT_EVICTED = re.compile(r"conversation cache: evicted (\d+) tokens")
EVENT_RESTORED = re.compile(r"conversation cache: restored (\d+) tokens in ([\d.]+) ms")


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


def load_reps(root):
    out = {}
    for budget in BUDGETS:
        reps = []
        for d in sorted((root / f"cache-{budget}" / "switch" / "park").glob("rep-*")):
            p = d / "result.json"
            if p.is_file():
                r = json.load(open(p, encoding="utf-8"))
                if r.get("valid"):
                    r["log_events"] = log_events(d / "engine.log")
                    r["dir"] = str(d)
                    reps.append(r)
        out[budget] = reps
    return out


def row(r):
    reqs = r["requests"]
    last = reqs[-1]
    conv2 = reqs[3]
    lt = last.get("timings") or {}
    c2t = conv2.get("timings") or {}
    ram = [q.get("host_ram") or {} for q in reqs if q.get("host_ram")]
    return {
        "return_ttft": last.get("ttft_s"), "return_cache_n": lt.get("cache_n"),
        "return_prompt_n": lt.get("prompt_n"),
        "return_read": ((last.get("done") or {}).get("evaluated")),
        "conv2_ttft": conv2.get("ttft_s"), "conv2_cache_n": c2t.get("cache_n"),
        "conv2_read": ((conv2.get("done") or {}).get("evaluated")),
        "wall_s": r.get("session_wall_s"),
        "parks": r["log_events"]["parked"], "evictions": r["log_events"]["evicted"],
        "restores": r["log_events"]["restored"],
        "text": last.get("text"),
        "mem_available_min_kb": min((x.get("MemAvailable", 0) for x in ram), default=None),
        "engine_rss_max_kb": max((x.get("engine_kb", 0) for x in ram), default=None),
        "host_ram_after_load": (r.get("host_ram_after_load") or {}),
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    args = ap.parse_args()
    root = Path(args.root).resolve()
    reps = load_reps(root)
    summary = {"root": str(root), "budgets": {}}
    for budget in BUDGETS:
        rows = [row(r) for r in reps[budget]]
        if not rows:
            summary["budgets"][budget] = {"reps": 0}
            continue
        summary["budgets"][budget] = {
            "reps": len(rows), "per_rep": rows,
            "evictions": sum(len(x["evictions"]) for x in rows),
            "eviction_tokens": [e["tokens"] for x in rows for e in x["evictions"]],
            "parks": [p for x in rows for p in x["parks"]],
            "return_ttft_median": st.median(x["return_ttft"] for x in rows),
            "return_cache_n": [x["return_cache_n"] for x in rows],
            "return_read": [x["return_read"] for x in rows],
            "conv2_ttft_median": st.median(x["conv2_ttft"] for x in rows),
            "wall_median": st.median(x["wall_s"] for x in rows),
            "texts": [x["text"] for x in rows],
            "mem_available_min_kb": min(x["mem_available_min_kb"] for x in rows if x["mem_available_min_kb"]),
            "engine_rss_max_kb": max(x["engine_rss_max_kb"] for x in rows if x["engine_rss_max_kb"]),
            "host_ram_after_load": rows[0]["host_ram_after_load"],
        }
        # return parity is computed against the 3,500 MiB control after the loop
    ctrl_text = summary["budgets"][3500]["per_rep"][0]["text"]
    for budget in BUDGETS:
        if summary["budgets"][budget].get("reps"):
            summary["budgets"][budget]["return_text_matches_3500"] = [
                x["text"] == ctrl_text for x in summary["budgets"][budget]["per_rep"]]
    # logit compare 4,500/5,000 vs 3,500 per rep
    logit = []
    for budget in (4500, 5000):
        for i, r in enumerate(reps[budget]):
            ctrl = reps[3500][i] if i < len(reps[3500]) else None
            if not ctrl:
                continue
            fi = len(r["requests"]) - 1
            ci = len(ctrl["requests"]) - 1
            fd = Path(r["dir"]) / f"logits.{fi}"
            cd = Path(ctrl["dir"]) / f"logits.{ci}"
            if fd.is_file() and cd.is_file():
                logit.append({"budget": budget, "rep": i + 1, "result": compare_logits(read_logits(cd), read_logits(fd))})
    summary["return_logit"] = logit
    json.dump(summary, open(root / "summary.json", "w", encoding="utf-8"), indent=1)

    lines = ["# I066-r01 two-conversation 32K cache at 3,500/4,500/5,000 MiB", "",
             "| Budget MiB | Reps | Evictions | Return TTFT s | Return cache_n | Return read tok | Conv2 TTFT s | Switch wall s |",
             "| ---: | ---: | ---: | ---: | --- | ---: | ---: | ---: |"]
    for budget in BUDGETS:
        b = summary["budgets"][budget]
        if not b.get("reps"):
            lines.append(f"| {budget} | 0 | - | - | - | - | - | - |")
            continue
        lines.append(f"| {budget} | {b['reps']} | {b['evictions']} | {b['return_ttft_median']:.3f} | "
                     f"{','.join(str(x) for x in b['return_cache_n'])} | {','.join(str(x) for x in b['return_read'])} | "
                     f"{b['conv2_ttft_median']:.3f} | {b['wall_median']:.1f} |")
    lines += ["", "| Budget | Parks (bytes) | Restores | Return text matches 3,500 | MemAvailable min MiB | Engine RSS max MiB |",
              "| ---: | --- | --- | --- | ---: | ---: |"]
    for budget in BUDGETS:
        b = summary["budgets"][budget]
        if not b.get("reps"):
            continue
        parks = ", ".join(str(p["bytes"]) for p in b["parks"])
        restores = sum(len(x["restores"]) for x in b["per_rep"])
        mem = b["mem_available_min_kb"] / 1024 if b["mem_available_min_kb"] else 0
        rss = b["engine_rss_max_kb"] / 1024 if b["engine_rss_max_kb"] else 0
        lines.append(f"| {budget} | {parks} | {restores} | {b['return_text_matches_3500']} | {mem:.0f} | {rss:.0f} |")
    for x in logit:
        r = x["result"]
        lines.append(f"- logit {x['budget']} vs 3,500 rep {x['rep']}: top-1 agree {r['top1_agree']}, "
                     f"max |Δ| {r['max_abs_delta']:.3f}, KL {r['kl']:.6f}")
    (root / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
