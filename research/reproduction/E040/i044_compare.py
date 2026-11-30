#!/usr/bin/env python3
"""I044: in-process save/reload isolation of the first-token logits.

The probe binary (codex/p100-exp/i044-reload-probe, FNX_RELOAD_PROBE=PATH) dumps the
first-token logits of the state the last read left three times per request:
  PATH.<n>.live1     live state, before the save/load
  PATH.<n>.restored  after save -> reset -> load of the same state
  PATH.<n>.live2     live again, after another save/load
The measured follow-up is index 2. live1 vs live2 is the step-to-step control (same
state, same process); restored vs live2 is the save/load copy comparison with the
expert cache already warm.

  python3 i044_compare.py --root /home/trav/p100-research/artifacts/I044/r01

Writes summary.json + summary.md under --root.
"""
import argparse
import heapq
import json
import math
import statistics
import struct
from pathlib import Path

WITHIN = 0.05


def load_vec(path):
    b = Path(path).read_bytes()
    if len(b) % 4:
        raise ValueError(f"{path}: not float32")
    return struct.unpack(f"<{len(b) // 4}f", b)


def top1(v):
    return max(range(len(v)), key=v.__getitem__)


def softmax_log_z(v):
    m = max(v)
    return m + math.log(sum(math.exp(x - m) for x in v))


def kl(a, b):
    lz1, lz2 = softmax_log_z(a), softmax_log_z(b)
    return sum(math.exp(x - lz1) * ((x - lz1) - (y - lz2)) for x, y in zip(a, b))


def cmp(a, b):
    t1a, t1b = top1(a), top1(b)
    return {"top1_a": t1a, "top1_b": t1b, "top1_equal": t1a == t1b,
            "max_abs": max(abs(x - y) for x, y in zip(a, b)),
            "kl_sum": kl(a, b) + kl(b, a)}


def classify(m):
    if m["max_abs"] == 0.0:
        return "exact"
    if m["top1_equal"]:
        return "within" if m["max_abs"] <= WITHIN else "shifted"
    return "divergent"


def med(xs):
    xs = [x for x in xs if x is not None]
    return round(statistics.median(xs), 6) if xs else None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    args = ap.parse_args()
    root = Path(args.root).resolve()

    obs = []
    for p in sorted(root.rglob("result.json")):
        if p.parent.name not in ("full", "park"):
            continue
        r = json.load(open(p, encoding="utf-8"))
        if not r.get("reload_probe"):
            continue
        r["_path"] = str(p)
        obs.append(r)

    rows = []
    for r in obs:
        idx = r["reload_probe"].get("measured_index", 2)
        base = Path(r["_path"]).parent / f"reload.{idx}"
        paths = {part: base.with_name(base.name + "." + part) for part in ("live1", "restored", "live2")}
        if not all(p.exists() for p in paths.values()):
            rows.append({"stratum": r["stratum"], "mode": r["mode"], "error": "missing dump"})
            continue
        v = {k: load_vec(p) for k, p in paths.items()}
        l1, rs, l2 = v["live1"], v["restored"], v["live2"]
        row = {"stratum": r["stratum"], "mode": r["mode"],
               "prompt_tokens": (r.get("measured_summary") or {}).get("prompt_tokens"),
               "text": ((r.get("measured") or {}).get("text") or "")[:80],
               "live1_vs_live2": cmp(l1, l2),
               "restored_vs_live2": cmp(rs, l2),
               "restored_vs_live1": cmp(rs, l1)}
        for k in ("live1_vs_live2", "restored_vs_live2", "restored_vs_live1"):
            row[k]["class"] = classify(row[k])
        rows.append(row)

    summary = {"root": str(root), "within": WITHIN, "rows": rows, "groups": {}}
    for stratum in ("8k", "32k"):
        for mode in ("full", "park"):
            g = [r for r in rows if r.get("stratum") == stratum and r.get("mode") == mode and "error" not in r]
            if not g:
                continue
            summary["groups"][f"{stratum}/{mode}"] = {
                "samples": len(g),
                "live1_live2_max_abs": med([r["live1_vs_live2"]["max_abs"] for r in g]),
                "live1_live2_exact": sum(1 for r in g if r["live1_vs_live2"]["class"] == "exact"),
                "restored_live2_max_abs": med([r["restored_vs_live2"]["max_abs"] for r in g]),
                "restored_live2_kl": med([r["restored_vs_live2"]["kl_sum"] for r in g]),
                "restored_live2_exact": sum(1 for r in g if r["restored_vs_live2"]["class"] == "exact"),
                "restored_live2_top1_equal": sum(1 for r in g if r["restored_vs_live2"]["top1_equal"]),
                "restored_live2_classes": {c: sum(1 for r in g if r["restored_vs_live2"]["class"] == c)
                                           for c in ("exact", "within", "shifted", "divergent")},
            }
    json.dump(summary, open(root / "summary.json", "w", encoding="utf-8"), indent=1)

    lines = ["# I044 in-process save/reload isolation", "", f"root: `{root}`", ""]
    for gname, g in summary["groups"].items():
        lines += [f"## {gname}", "",
                  f"samples {g['samples']}; live1-vs-live2 exact {g['live1_live2_exact']}/{g['samples']} "
                  f"(max Δ {g['live1_live2_max_abs']}); restored-vs-live2 exact {g['restored_live2_exact']}/{g['samples']}, "
                  f"top-1 equal {g['restored_live2_top1_equal']}/{g['samples']}, max Δ {g['restored_live2_max_abs']}, "
                  f"KL sum {g['restored_live2_kl']}, classes {g['restored_live2_classes']}", ""]
    lines += ["## observations", "",
              "| stratum | arm | prompt tok | live1-live2 max Δ | restored-live2 max Δ | restored-live2 KL | restored-live2 class | text |",
              "| --- | --- | ---: | ---: | ---: | ---: | --- | --- |"]
    for r in rows:
        if "error" in r:
            lines.append(f"| {r.get('stratum')} | {r.get('mode')} | — | — | — | — | {r['error']} | — |")
            continue
        a, b = r["live1_vs_live2"], r["restored_vs_live2"]
        lines.append(f"| {r['stratum']} | {r['mode']} | {r['prompt_tokens']} | {a['max_abs']:.6g} | "
                     f"{b['max_abs']:.6g} | {b['kl_sum']:.3g} | {b['class']} | {r['text'][:40]!r} |")
    (root / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
