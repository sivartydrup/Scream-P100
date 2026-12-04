#!/usr/bin/env python3
"""I070-r01: install check, S0, and the growing/switch smokes for the B-enabled agent profile."""
import argparse
import hashlib
import json
import math
import re
import struct
from pathlib import Path

INSTALL = Path("/home/trav/inference/scream-flash-next/profile-agent.json")
I068 = Path("/home/trav/p100-research/artifacts/I068/r01")
I068_PROFILE = I068 / "agent-profile-5000-turn.json"
I068_PROFILE_SHA = "0a27757e5c5ff55f872e923454168e5c80f21b27d8e1a0423be26d5385c76b51"
BIN_SHA = "90bda05fe9d47c6c9d127e60a9b42cf01865bd18635d67c03b8272535bce6140"
PARK = re.compile(r"conversation cache: parked (\d+) tokens in ([\d.]+) ms, parked=\d+ bytes=(\d+)")
EVICT = re.compile(r"conversation cache: evicted (\d+) tokens")


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def norm(p):
    p = json.loads(json.dumps(p))
    for k in ("exe", "cwd", "log", "port"):
        p.pop(k, None)
    return p


def read_logits(p):
    b = Path(p).read_bytes()
    return struct.unpack(f"<{len(b) // 4}f", b)


def compare(a, b):
    if len(a) != len(b):
        return {"error": f"length {len(a)} vs {len(b)}"}
    top_a = max(range(len(a)), key=a.__getitem__)
    top_b = max(range(len(b)), key=b.__getitem__)
    max_d = max(abs(x - y) for x, y in zip(a, b))
    m = max(a); ea = [math.exp(x - m) for x in a]; la = m + math.log(sum(ea))
    mb = max(b); eb = [math.exp(x - mb) for x in b]; lb = mb + math.log(sum(eb))
    sa = sum(ea)
    kl = sum((ea[i] / sa) * ((a[i] - la) - (b[i] - lb)) for i in range(len(a)) if ea[i])
    return {"max_abs_delta": max_d, "top1_agree": top_a == top_b, "kl": kl}


def events(log):
    parks, evicts = [], []
    for ln in Path(log).read_text(encoding="utf-8", errors="replace").splitlines():
        m = PARK.search(ln)
        if m:
            parks.append({"tokens": int(m.group(1)), "bytes": int(m.group(3))})
        m = EVICT.search(ln)
        if m:
            evicts.append(int(m.group(1)))
    return {"parks": parks, "evicts": evicts}


def load_s(p):
    for ln in Path(p).read_text(encoding="utf-8", errors="replace").splitlines():
        if ln.startswith("load_s="):
            return int(ln.split("=", 1)[1])
    return None


def ram(reqs):
    mem = [q["host_ram"]["MemAvailable"] for q in reqs if q.get("host_ram")]
    rss = [q["host_ram"]["engine_kb"] for q in reqs if q.get("host_ram")]
    return {"mem_available_min_kb": min(mem) if mem else None,
            "engine_rss_max_kb": max(rss) if rss else None}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    ap.add_argument("--i068", default=str(I068))
    args = ap.parse_args()
    root = Path(args.root).resolve()
    out = {"root": str(root), "gates": {}}

    # ---------------- install ----------------
    inst = json.load(open(INSTALL, encoding="utf-8"))
    ref = json.load(open(I068_PROFILE, encoding="utf-8"))
    canonical = json.loads(json.dumps(inst))
    for k in ("exe", "cwd", "log", "port"):
        canonical[k] = ref[k]
    import io
    buf = io.StringIO(); json.dump(canonical, buf, indent=1)
    canon_sha = hashlib.sha256(buf.getvalue().encode()).hexdigest()
    exe = Path(inst["exe"])
    out["install"] = {
        "path": str(INSTALL), "raw_sha256": sha(INSTALL), "canonical_sha256": canon_sha,
        "canonical_matches_i068": canon_sha == I068_PROFILE_SHA,
        "binary": str(exe), "binary_sha256": sha(exe) if exe.is_file() else None,
        "switch": inst.get("env", {}).get("FNX_CKPT_TURN"), "cache_mib": inst["args"][inst["args"].index("--conversation-cache-mib") + 1],
        "env_diff_vs_i068": sorted(k for k in set(inst["env"]) | set(ref["env"]) if inst["env"].get(k) != ref["env"].get(k)),
        "log": inst["log"], "port": inst["port"],
    }
    out["gates"]["install"] = {
        "binary_sha_match": out["install"]["binary_sha256"] == BIN_SHA,
        "profile_canonical_0a27757e": canon_sha == I068_PROFILE_SHA,
        "only_switch_FNX_CKPT_TURN_1": out["install"]["switch"] == "1" and out["install"]["env_diff_vs_i068"] == [],
        "cache_5000": out["install"]["cache_mib"] == "5000",
    }

    # ---------------- S0 ----------------
    s0 = root / "s0"
    if (s0 / "health.json").is_file():
        health = json.load(open(s0 / "health.json", encoding="utf-8"))
        greedy = json.load(open(s0 / "greedy.json", encoding="utf-8"))
        stream = json.load(open(s0 / "stream.json", encoding="utf-8"))
        gtext = (greedy["choices"][0]["message"].get("content") or "").strip()
        cmds = (s0 / "commands.txt").read_text(encoding="utf-8", errors="replace") if (s0 / "commands.txt").is_file() else ""
        tail = cmds.split("leftovers:")[-1] if "leftovers:" in cmds else ""
        leftovers = []
        for ln in tail.splitlines():
            parts = ln.split(None, 2)
            if len(parts) >= 2 and (parts[1].startswith("strata-split-2") or
                                    (len(parts) == 3 and "serve/server.py" in parts[2])):
                leftovers.append(ln)
        out["s0"] = {"load_s": load_s(s0 / "commands.txt"), "health_loaded": health.get("loaded"),
                     "greedy_text": gtext[:160], "greedy_wall_s": greedy.get("wall_s"),
                     "greedy_has_391": "391" in gtext.replace(" ", "").replace(",", ""),
                     "stream_text": (stream.get("text") or "")[:160], "stream_ttft_s": stream.get("ttft_s"),
                     "clean_shutdown": "leftovers:" in cmds and not leftovers,
                     "ctest": (s0 / "ctest" / "ctest.log").is_file()}
        out["gates"]["s0"] = {"loaded": health.get("loaded") is True,
                              "greedy_391": out["s0"]["greedy_has_391"],
                              "streamed": bool(out["s0"]["stream_text"]),
                              "clean_shutdown": out["s0"]["clean_shutdown"] or out["s0"]["clean_shutdown"] is True}

    # ---------------- growing smoke ----------------
    g = root / "smoke" / "growing" / "rep-01"
    if (g / "result.json").is_file():
        r = json.load(open(g / "result.json", encoding="utf-8"))
        q = r["requests"]
        t = lambda x: (x.get("timings") or {})
        ctrl = I068 / "growing" / "control" / "rep-01"
        ref_logits = ctrl / f"logits.{len(json.load(open(ctrl / 'result.json'))['requests']) - 1}"
        lg = g / f"logits.{len(q) - 1}"
        cmp = compare(read_logits(ref_logits), read_logits(lg)) if ref_logits.is_file() and lg.is_file() else None
        ctrl_text = json.load(open(ctrl / "result.json"))["final_text"]
        ev = events(g / "engine.log")
        out["growing"] = {"turn1_ttft_s": q[1]["ttft_s"], "turn1_cache_n": t(q[1]).get("cache_n"),
                          "turn1_read": t(q[1]).get("prompt_n"), "wall_s": r.get("session_wall_s"),
                          "final_text": (r.get("final_text") or "")[:160],
                          "final_text_matches_i068": r.get("final_text") == ctrl_text,
                          "logits_vs_i068_control": cmp, "evictions": len(ev["evicts"]),
                          "parks": len(ev["parks"]), "ram": ram(q), "load_s": r.get("load_s")}
        out["gates"]["growing"] = {
            "turn1_le_1s": q[1]["ttft_s"] is not None and q[1]["ttft_s"] <= 1.0,
            "wall_le_60s": r.get("session_wall_s") is not None and r["session_wall_s"] <= 60.0,
            "kl_le_0.05": cmp is not None and cmp["kl"] <= 0.05,
            "text_identical": r.get("final_text") == ctrl_text,
        }

    # ---------------- switch smoke ----------------
    sw = root / "smoke" / "switch" / "rep-01"
    if (sw / "result.json").is_file():
        r = json.load(open(sw / "result.json", encoding="utf-8"))
        q = {x["turn"]: x for x in r["requests"]}
        ret = q.get("conv1-return") or {}
        ctrl = I068 / "switch" / "control" / "rep-01"
        ref = ctrl / "logits.4"
        lg = sw / f"logits.{len(r['requests']) - 1}"
        cmp = compare(read_logits(ref), read_logits(lg)) if ref.is_file() and lg.is_file() else None
        ctrl_text = json.load(open(ctrl / "result.json"))["final_text"]
        ev = events(sw / "engine.log")
        out["switch"] = {"return_ttft_s": ret.get("ttft_s"),
                         "return_cache_n": (ret.get("timings") or {}).get("cache_n"),
                         "return_read": ((ret.get("done") or {}).get("evaluated")),
                         "evictions": len(ev["evicts"]), "parks": ev["parks"],
                         "park_bytes_max": max((p["bytes"] for p in ev["parks"]), default=None),
                         "logits_vs_i068_control": cmp,
                         "final_text_matches_i068": r.get("final_text") == ctrl_text,
                         "ram": ram(r["requests"]), "load_s": r.get("load_s")}
        out["gates"]["switch"] = {
            "zero_evictions": len(ev["evicts"]) == 0,
            "return_le_1.2s": ret.get("ttft_s") is not None and ret["ttft_s"] <= 1.2,
            "cache_n_32884": (ret.get("timings") or {}).get("cache_n") == 32884,
            "read_29": ((ret.get("done") or {}).get("evaluated")) == 29,
            "kl_le_0.05": cmp is not None and cmp["kl"] <= 0.05,
            "text_identical": r.get("final_text") == ctrl_text,
        }

    out["decision"] = {"all_gates_pass": all(all(v.values()) for v in out["gates"].values()),
                       "gates": list(out["gates"])}
    (root / "summary.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
    lines = ["# I070-r01 B-enabled agent profile pin", ""]
    ins = out["install"]
    lines += [f"- installed {ins['path']} sha {ins['raw_sha256']}; canonical sha {ins['canonical_sha256']} "
              f"(matches I068 {ins['canonical_matches_i068']}); binary {ins['binary_sha256']} "
              f"(match {ins['binary_sha256'] == BIN_SHA}); switch FNX_CKPT_TURN={ins['switch']}; cache {ins['cache_mib']}"]
    if out.get("s0"):
        s = out["s0"]
        lines += [f"- S0: load {s['load_s']} s, loaded {s['health_loaded']}, greedy {s['greedy_text']!r} "
                  f"({s['greedy_wall_s']} s), stream TTFT {s['stream_ttft_s']} s, clean shutdown {s['clean_shutdown']}"]
    if out.get("growing"):
        x = out["growing"]
        r = x["logits_vs_i068_control"] or {}
        lines += [f"- growing smoke: turn 1 {x['turn1_ttft_s']} s at {x['turn1_cache_n']}/{x['turn1_read']}, "
                  f"wall {x['wall_s']} s, KL {r.get('kl')}, max |Δ| {r.get('max_abs_delta')}, "
                  f"text identical {x['final_text_matches_i068']}, evictions {x['evictions']}, "
                  f"MemAvailable min {x['ram']['mem_available_min_kb']}"]
    if out.get("switch"):
        x = out["switch"]
        r = x["logits_vs_i068_control"] or {}
        lines += [f"- switch smoke: return {x['return_ttft_s']} s at {x['return_cache_n']}/{x['return_read']}, "
                  f"evictions {x['evictions']}, parked max {x['park_bytes_max']} B, KL {r.get('kl')}, "
                  f"max |Δ| {r.get('max_abs_delta')}, text identical {x['final_text_matches_i068']}, "
                  f"MemAvailable min {x['ram']['mem_available_min_kb']}"]
    lines += ["", "## Gates", ""]
    for cell, gs in out["gates"].items():
        lines.append(f"- {cell}: " + ", ".join(f"{k}={v}" for k, v in gs.items()))
    lines.append("")
    lines.append(f"- decision: all gates pass = {out['decision']['all_gates_pass']}")
    (root / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
